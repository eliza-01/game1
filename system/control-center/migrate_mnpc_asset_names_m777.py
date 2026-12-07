"""Offline, identity-preserving migration of managed Monster/NPC FBX and clips.

Run with the host agent stopped. Default is a read-only plan. --apply requires
all files to be present with their registered hashes; external scan folders,
archived records, Roblox IDs, gameplay slugs, clip IDs and bindings never change.
"""
from __future__ import annotations

import argparse
from dataclasses import dataclass, asdict
from datetime import datetime
import json
from pathlib import Path
import shutil
import socket
import sqlite3
import uuid

from mnpc_asset_naming import model_slug, monster_filename
import npc_species_profiles
from npc_animation_taxonomy import filename as npc_filename
from source_only_assets import sha256


@dataclass(frozen=True)
class Change:
    kind: str
    table: str
    key: str
    old: str
    new: str
    digest: str
    name: str = ''


def _databases(root):
    return (root / '.control-center/game1.db', root / '.control-center/game1_npcs.db')


def _connect(root):
    monster, npc = _databases(root)
    if not monster.is_file() or not npc.is_file():
        raise ValueError('both existing Monster and NPC databases are required')
    db = sqlite3.connect(monster)
    db.row_factory = sqlite3.Row
    try:
        db.execute('ATTACH DATABASE ? AS npc', (str(npc),))
        # Atomic multi-database commit requires on-disk rollback journaling.
        for schema in ('main', 'npc'):
            if db.execute(f'PRAGMA {schema}.journal_mode').fetchone()[0] != 'delete':
                raise ValueError('stop the agent and restore SQLite DELETE journal mode before migration')
        return db
    except Exception:
        db.close()
        raise


def _path(raw):
    p = Path(str(raw).replace('\\', '/'))
    if p.is_absolute() or '..' in p.parts or ':' in str(p):
        raise ValueError(f'not a managed relative path: {raw}')
    return p.as_posix()


def _plan(db):
    changes = []
    for kind, schema in (('monster', 'main'), ('npc', 'npc')):
        actors = list(db.execute(f'SELECT * FROM {schema}.monsters ORDER BY slug'))
        seen = set()
        for row in actors:
            slug = str(row['slug'])
            canonical = model_slug(slug)
            if canonical in seen:
                raise ValueError(f'ambiguous model name in {kind}: {canonical}')
            seen.add(canonical)
            source = row['model_source_path']
            prepared = row['model_prepared_path']
            if not source and not prepared:
                continue
            old = _path(source)
            if old != _path(prepared):
                raise ValueError(f'model source/prepared mismatch: {kind}/{slug}')
            folder = Path(f'assets/source/{kind}s/{slug}/model')
            if Path(old).parent != folder or Path(old).suffix.lower() != '.fbx':
                raise ValueError(f'unexpected managed model path: {old}')
            new = (folder / f'{canonical}.fbx').as_posix()
            if old != new:
                changes.append(Change(kind, 'monsters', slug, old, new, row['model_sha256']))
        clips = list(db.execute(f'SELECT * FROM {schema}.monster_animation_clips ORDER BY id'))
        for row in clips:
            owner = row['monster_slug']
            bindings = list(db.execute(f'''SELECT * FROM {schema}.monster_animation_bindings
                WHERE clip_id=? AND monster_slug=?''', (row['id'], owner)))
            if len(bindings) != 1:
                raise ValueError(f'expected exactly one owner binding: {row["id"]}')
            binding = bindings[0]
            old = _path(row['source_path'])
            if old != _path(row['prepared_path']):
                raise ValueError(f'clip source/prepared mismatch: {row["id"]}')
            folder = Path(f'assets/source/{kind}s/{owner}/animations')
            ext = Path(old).suffix.lower()
            if Path(old).parent != folder or ext not in ('.rbxm', '.rbxmx'):
                raise ValueError(f'unexpected managed animation path: {old}')
            variant = int(binding['variant'])
            slot = binding['slot']
            filename = (npc_filename(owner, binding['weapon_set'], slot, variant, ext)
                        if kind == 'npc' else monster_filename(owner, slot, variant, ext))
            new = (folder / filename).as_posix()
            if old != new or row['name'] != Path(filename).stem:
                if row['source_sha256'] != row['sha256']:
                    raise ValueError(f'clip hash mismatch: {row["id"]}')
                changes.append(Change(kind, 'monster_animation_clips', row['id'], old, new,
                                      row['sha256'], Path(filename).stem))
    # Detect collisions before touching any bytes, including case-insensitive Windows.
    old_paths = [c.old.casefold() for c in changes]
    new_paths = [c.new.casefold() for c in changes]
    if len(set(old_paths)) != len(old_paths) or len(set(new_paths)) != len(new_paths):
        raise ValueError('ambiguous shared source/destination paths')
    if any(c.old.casefold() != c.new.casefold() and c.new.casefold() in old_paths for c in changes):
        raise ValueError('destination is another registered source')
    return changes


def plan(root: Path):
    db = _connect(root.resolve())
    try:
        return _plan(db)
    finally:
        db.close()


def _safe_file(root, relative):
    # Windows TemporaryDirectory may use an 8.3 alias; compare both paths
    # in the same canonical coordinate system. Do not resolve the managed
    # assets boundary itself: a junction escaping that boundary must fail.
    root = root.resolve()
    p = root / relative
    if not p.resolve().is_relative_to(root / 'assets/source') or p.is_symlink():
        raise ValueError(f'path escapes managed assets: {relative}')
    return p


def preflight(root, changes):
    """No writes. Existing identical destinations permit recovery after interruption."""
    errors = []
    for change in changes:
        old = _safe_file(root, change.old)
        new = _safe_file(root, change.new)
        if not old.is_file() and not new.is_file():
            errors.append(f'missing: {change.old}')
            continue
        for path in dict.fromkeys((old, new)):
            if path.exists() and (not path.is_file() or sha256(path) != change.digest):
                errors.append(f'content mismatch / destination conflict: {path}')
    return errors


def apply(root: Path, resolution=None):
    root = root.resolve()
    db = _connect(root)
    backup = None
    copied = []
    moved = []
    try:
        changes = _plan(db)
        errors = preflight(root, changes)
        if errors:
            raise ValueError('migration blocked; no files or database rows changed:\n' + '\n'.join(errors))
        pending_species = npc_species_profiles.pending(db, "npc")
        if not changes and not pending_species and not resolution:
            return {'changes': 0, 'backup': None}
        db.execute('BEGIN IMMEDIATE')
        if _plan(db) != changes or npc_species_profiles.pending(db, 'npc') != pending_species:
            raise ValueError('database changed after preflight; stop all authoring tools and retry')
        errors = preflight(root, changes)
        if errors:
            raise ValueError('\n'.join(errors))
        backup = root / '.control-center/backups' / ('m777_mnpc_names_' + datetime.now().strftime('%Y%m%d_%H%M%S') + '_' + uuid.uuid4().hex[:8])
        backup.mkdir(parents=True)
        # Preserve consistent SQLite snapshots before any file move.
        for path in _databases(root):
            source = sqlite3.connect(path)
            target = sqlite3.connect(backup / path.name)
            try:
                source.backup(target)
            finally:
                target.close()
                source.close()
        (backup / 'plan.json').write_text(json.dumps([asdict(c) for c in changes], indent=2) + '\n', encoding='utf-8')
        for change in changes:
            old = _safe_file(root, change.old)
            new = _safe_file(root, change.new)
            if old != new and old.is_file():
                # Never overwrite an existing destination. Archive old bytes only
                # after the destination is present and hash-verified.
                if not new.exists():
                    new.parent.mkdir(parents=True, exist_ok=True)
                    with new.open('xb') as output:
                        copied.append(new)
                        with old.open('rb') as input_file:
                            shutil.copyfileobj(input_file, output)
                    shutil.copystat(old, new)
                if sha256(new) != change.digest:
                    raise ValueError(f'new file failed SHA256 verification: {new}')
                archived = backup / change.old
                archived.parent.mkdir(parents=True, exist_ok=True)
                old.replace(archived)
                moved.append((old, archived))
            schema = 'main' if change.kind == 'monster' else 'npc'
            if change.table == 'monsters':
                db.execute(f'UPDATE {schema}.monsters SET model_source_path=?,model_prepared_path=? WHERE slug=?',
                           (change.new, change.new, change.key))
            else:
                db.execute(f'''UPDATE {schema}.monster_animation_clips SET source_path=?,prepared_path=?,name=?
                               WHERE id=?''', (change.new, change.new, change.name, change.key))
        profiles = npc_species_profiles.migrate(db, 'npc')
        if resolution:
            npc_species_profiles.resolve(db, *resolution, schema='npc')
            profiles[resolution[0]] = 'shared'
        db.commit()
    except BaseException:
        db.rollback()
        for old, archived in reversed(moved):
            archived.replace(old)
        for path in reversed(copied):
            path.unlink(missing_ok=True)
        raise
    finally:
        db.close()
    # Ordinary host startup exports the updated manifests from SQLite; runtime
    # registry identity and animation coordinates are unchanged.
    return {'changes': len(changes), 'backup': str(backup), 'npcSpecies': profiles}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true', help='apply after stopping the host agent')
    parser.add_argument('--resolve-npc-species', metavar='SPECIES', help='explicitly choose one existing model as the shared NPC profile')
    parser.add_argument('--from-model', metavar='MODEL_KEY', help='source variant internal key for species reconciliation')
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[2])
    args = parser.parse_args()
    root = args.root.resolve()
    if bool(args.resolve_npc_species) != bool(args.from_model) or (args.resolve_npc_species and not args.apply):
        parser.error("species resolution requires --apply --resolve-npc-species SPECIES --from-model MODEL_KEY")
    resolution = (args.resolve_npc_species, args.from_model) if args.resolve_npc_species else None
    changes = plan(root)
    for change in changes:
        print(f'{change.kind}: {change.old} -> {change.new}')
    print(f'planned: {len(changes)}')
    errors = preflight(root, changes)
    if not args.apply:
        for error in errors:
            print('BLOCKED:', error)
        return int(bool(errors))
    with socket.socket() as sock:
        sock.settimeout(0.5)
        if sock.connect_ex(('127.0.0.1', 43821)) == 0:
            raise RuntimeError('stop the Control Center host agent before migration')
    print(json.dumps(apply(root, resolution), ensure_ascii=False))
    print('Restart the host agent to regenerate the manifests.')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
