from __future__ import annotations

from pathlib import Path
import hashlib
import shutil
import sqlite3

from animation_retirement import retire_unbound_clip, retire_legacy_orphans
from sqlite_connection import connect as open_database
from character_core.animation_rig_compatibility import may_sync_profile
from .documents import ensure_schema, is_animation_source, read_document, document_path, document_digest, save_document, get_document

from .common import (
    ANIMATION_EXTENSIONS, BASE_SLOT_CATALOG, BOW_EXTRA_SLOTS, EMOTION_SLOT_CATALOG, FISHING_SLOT_CATALOG, SOCIAL_SLOT_CATALOG, social_slots_for, MAX_SCAN_FILES, NAMING_EXAMPLES, PROJECT, filename_rule_catalog,
    SCHEMA_VERSION, WEAPON_SETS, WEAPON_SLOT_CATALOG, _binding_id, _canonical_file_stem,
    _catalog_for_weapon, _clip_id, _now, classify_animation, normalize_manual_binding,
)


class AnimationStorageMixin:
    def connect(self):
        connection = open_database(self.db)
        connection.row_factory = sqlite3.Row
        return connection

    def _init(self):
        with self.connect() as connection:
            connection.executescript(
                """
                CREATE TABLE IF NOT EXISTS animation_profiles(
                    character_id TEXT PRIMARY KEY,
                    skeleton_signature TEXT NOT NULL DEFAULT '',
                    scan_root TEXT NOT NULL DEFAULT '',
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                );
                CREATE TABLE IF NOT EXISTS animation_clips(
                    id TEXT PRIMARY KEY,
                    character_id TEXT NOT NULL,
                    name TEXT NOT NULL,
                    source_path TEXT NOT NULL,
                    prepared_path TEXT NOT NULL,
                    sha256 TEXT NOT NULL,
                    source_sha256 TEXT NOT NULL DEFAULT '',
                    asset_id TEXT,
                    published_sha256 TEXT NOT NULL DEFAULT '',
                    moderation_state TEXT NOT NULL DEFAULT '',
                    revision INTEGER NOT NULL DEFAULT 1,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    content_updated_at REAL NOT NULL DEFAULT 0,
                    published_at REAL
                );
                CREATE TABLE IF NOT EXISTS animation_bindings(
                    id TEXT PRIMARY KEY,
                    character_id TEXT NOT NULL,
                    scope TEXT NOT NULL,
                    weapon_set TEXT NOT NULL DEFAULT '',
                    slot TEXT NOT NULL,
                    variant INTEGER NOT NULL DEFAULT 0,
                    clip_id TEXT NOT NULL,
                    weight INTEGER NOT NULL DEFAULT 100,
                    playback_speed_percent INTEGER NOT NULL DEFAULT 100,
                    looped INTEGER NOT NULL DEFAULT 0,
                    priority TEXT NOT NULL DEFAULT 'Movement',
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    UNIQUE(character_id, scope, weapon_set, slot, variant)
                );
                CREATE TABLE IF NOT EXISTS animation_shared_bindings(
                    family TEXT NOT NULL, scope TEXT NOT NULL, weapon_set TEXT NOT NULL DEFAULT '',
                    slot TEXT NOT NULL, variant INTEGER NOT NULL DEFAULT 0,
                    source_binding_id TEXT NOT NULL, created_at REAL NOT NULL,
                    PRIMARY KEY(family,scope,weapon_set,slot,variant)
                );
                CREATE TABLE IF NOT EXISTS animation_publications(
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    clip_id TEXT NOT NULL,
                    clip_revision INTEGER NOT NULL,
                    asset_id TEXT NOT NULL,
                    operation_path TEXT NOT NULL,
                    sha256 TEXT NOT NULL,
                    moderation_state TEXT,
                    published_at REAL NOT NULL,
                    asset_version_id TEXT NOT NULL DEFAULT '',
                    version_create_time TEXT NOT NULL DEFAULT '',
                    manual_verified INTEGER NOT NULL DEFAULT 0
                );
                """
            )
            clip_columns = {str(row[1]) for row in connection.execute("PRAGMA table_info(animation_clips)")}
            if "source_sha256" not in clip_columns:
                connection.execute("ALTER TABLE animation_clips ADD COLUMN source_sha256 TEXT NOT NULL DEFAULT ''")
            if "content_updated_at" not in clip_columns:
                connection.execute("ALTER TABLE animation_clips ADD COLUMN content_updated_at REAL NOT NULL DEFAULT 0")
            connection.execute("UPDATE animation_clips SET source_sha256=sha256 WHERE source_sha256='' OR source_sha256 IS NULL")
            connection.execute("UPDATE animation_clips SET content_updated_at=updated_at WHERE content_updated_at<=0")
            publication_columns = {str(row[1]) for row in connection.execute("PRAGMA table_info(animation_publications)")}
            if "asset_version_id" not in publication_columns:
                connection.execute("ALTER TABLE animation_publications ADD COLUMN asset_version_id TEXT NOT NULL DEFAULT ''")
            if "version_create_time" not in publication_columns:
                connection.execute("ALTER TABLE animation_publications ADD COLUMN version_create_time TEXT NOT NULL DEFAULT ''")
            if "manual_verified" not in publication_columns:
                connection.execute("ALTER TABLE animation_publications ADD COLUMN manual_verified INTEGER NOT NULL DEFAULT 0")
            binding_columns = {str(row[1]) for row in connection.execute("PRAGMA table_info(animation_bindings)")}
            if "playback_speed_percent" not in binding_columns:
                connection.execute(
                    "ALTER TABLE animation_bindings ADD COLUMN playback_speed_percent INTEGER NOT NULL DEFAULT 100"
                )
            # equip/unequip are runtime weapon operations, not animation states.
            # death_wait is presentation-only: game1 holds the final frame of death
            # instead of requiring a second corpse animation clip.
            obsolete = connection.execute(
                "SELECT id,clip_id FROM animation_bindings WHERE (scope='weapon' AND slot IN ('equip','unequip')) OR (scope='base' AND slot='death_wait')"
            ).fetchall()
            obsolete_clip_ids = {str(row["clip_id"]) for row in obsolete}
            connection.execute(
                "DELETE FROM animation_bindings WHERE (scope='weapon' AND slot IN ('equip','unequip')) OR (scope='base' AND slot='death_wait')"
            )
            for clip_id in obsolete_clip_ids:
                still_used = connection.execute(
                    "SELECT 1 FROM animation_bindings WHERE clip_id=? LIMIT 1", (clip_id,)
                ).fetchone()
                if still_used is None:
                    retire_unbound_clip(connection, "character", clip_id)
            # Old removes may have left publication rows without a clip.
            retire_legacy_orphans(connection, "character")
        ensure_schema(self)
        self._normalize_source_only_files()

    def _normalize_source_only_files(self) -> None:
        """Keep canonical animation metadata bound to the single assets/source tree."""
        updates = []
        with self.connect() as connection:
            rows = [dict(row) for row in connection.execute(
                "SELECT id,source_path,prepared_path,sha256,source_sha256 FROM animation_clips"
            )]
            for row in rows:
                canonical = str(row.get("source_path") or row.get("prepared_path") or "").replace("\\", "/")
                canonical = canonical.replace("assets/prepared/", "assets/source/")
                source = self.root / canonical
                if not canonical or not source.is_file():
                    continue
                digest = self._sha256(source)
                if (
                    str(row.get("source_path") or "") != canonical
                    or str(row.get("prepared_path") or "") != canonical
                    or str(row.get("sha256") or "") != digest
                    or str(row.get("source_sha256") or "") != digest
                ):
                    updates.append((canonical, canonical, digest, digest, _now(), str(row["id"])))
            if updates:
                connection.executemany(
                    "UPDATE animation_clips SET source_path=?,prepared_path=?,sha256=?,source_sha256=?,updated_at=? WHERE id=?",
                    updates,
                )

    @staticmethod
    def _sha256(path: Path) -> str:
        digest = hashlib.sha256()
        with path.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
        return digest.hexdigest()

    def _sync_character_profiles(self) -> None:
        now = _now()
        with self.connect() as connection:
            characters = connection.execute(
                "SELECT * FROM characters ORDER BY id"
            ).fetchall()
            for character in characters:
                character_id = str(character["id"] or "").strip().lower()
                if not character_id:
                    continue
                skeleton = str(character["skeleton_signature"] or "")
                existing = connection.execute(
                    "SELECT character_id,skeleton_signature FROM animation_profiles WHERE character_id=?",
                    (character_id,),
                ).fetchone()
                if existing is None:
                    connection.execute(
                        "INSERT INTO animation_profiles(character_id,skeleton_signature,scan_root,created_at,updated_at) VALUES(?,?,?,?,?)",
                        (character_id, skeleton, "", now, now),
                    )
                elif str(existing["skeleton_signature"] or "") != skeleton and (
                    may_sync_profile(connection, dict(character), str(existing["skeleton_signature"] or ""))
                    or connection.execute("SELECT 1 FROM animation_clips WHERE character_id=? LIMIT 1", (character_id,)).fetchone() is None):
                    connection.execute(
                        "UPDATE animation_profiles SET skeleton_signature=?,updated_at=? WHERE character_id=?",
                        (skeleton, now, character_id),
                    )

    def _character(self, character_id: str) -> dict:
        character_id = str(character_id or "").strip().lower()
        with self.connect() as connection:
            row = connection.execute("SELECT * FROM characters WHERE id=?", (character_id,)).fetchone()
        if not row:
            # An animation family profile is not a playable character. It owns a
            # single publication, referenced by the shared-binding catalog.
            if character_id.endswith("_common"):
                family = character_id[:-len("_common")]
                with self.connect() as connection:
                    known = connection.execute(
                        "SELECT 1 FROM characters WHERE race=? LIMIT 1", (family,)
                    ).fetchone()
                if known and family:
                    return {"id": character_id, "race": family, "gender": "common",
                            "skeleton_signature": "family:" + family,
                            "display_name": family + " common animations"}
            raise ValueError(f"unknown character archetype: {character_id}")
        return dict(row)

    def _profile(self, character_id: str) -> dict:
        character = self._character(character_id)
        now = _now()
        skeleton = str(character.get("skeleton_signature") or "")
        with self.connect() as connection:
            row = connection.execute("SELECT * FROM animation_profiles WHERE character_id=?", (character_id,)).fetchone()
            if row is None:
                connection.execute(
                    "INSERT INTO animation_profiles(character_id,skeleton_signature,scan_root,created_at,updated_at) VALUES(?,?,?,?,?)",
                    (character_id, skeleton, "", now, now),
                )
        with self.connect() as connection:
            return dict(connection.execute("SELECT * FROM animation_profiles WHERE character_id=?", (character_id,)).fetchone())

    def character_usage(self, character_id: str) -> dict:
        character_id = str(character_id or "").strip().lower()
        with self.connect() as connection:
            clips = int(connection.execute("SELECT COUNT(*) FROM animation_clips WHERE character_id=?", (character_id,)).fetchone()[0])
            bindings = int(connection.execute("SELECT COUNT(*) FROM animation_bindings WHERE character_id=?", (character_id,)).fetchone()[0])
        return {"characterId": character_id, "clips": clips, "bindings": bindings}

    def delete_empty_profile(self, character_id: str) -> None:
        usage = self.character_usage(character_id)
        if usage["clips"] or usage["bindings"]:
            raise ValueError(
                f"cannot delete character {character_id}: animation profile still owns "
                f"{usage['clips']} clip(s) and {usage['bindings']} binding(s)"
            )
        with self.connect() as connection:
            connection.execute("DELETE FROM animation_profiles WHERE character_id=?", (str(character_id or "").strip().lower(),))
        self.export()

    def _is_managed_animation_path(self, path: Path) -> bool:
        for root in (self.root / "assets/source/characters",):
            try:
                path.relative_to(root.resolve())
                return True
            except ValueError:
                pass
        return False

    def _canonical_paths(self, character: dict, binding: dict, suffix: str) -> tuple[Path, Path]:
        race = str(character.get("race") or "")
        gender = str(character.get("gender") or "")
        character_id = str(character.get("id") or "")
        scope = binding["scope"]
        weapon_set = binding["weaponSet"]
        slot = binding["slot"]
        variant = int(binding["variant"])
        stem = _canonical_file_stem(scope, weapon_set, slot, variant)
        if scope == "base":
            relative = Path("characters") / race / gender / character_id / "animations" / "base" / f"{stem}{suffix}"
        elif scope == 'emotions':
            relative = Path('characters') / race / gender / character_id / 'animations' / 'emotions' / f'{stem}{suffix}'
        elif scope in {'social', 'skill', 'fishing'}:
            relative = Path('characters') / race / gender / character_id / 'animations' / scope / f'{stem}{suffix}'
        else:
            relative = Path("characters") / race / gender / character_id / "animations" / "weapons" / weapon_set / f"{stem}{suffix}"
        canonical = self.root / "assets/source" / relative
        return canonical, canonical

    def _register_source(self, connection, character: dict, source: Path, binding: dict, now: float) -> tuple[str, dict]:
        procedural=source.name.endswith('.animation.json')
        document=read_document(source,None if procedural else self._sha256(source))
        if binding['scope'] in {'skill', 'fishing'} and (procedural or (document and document['mode'] == 'procedural')):
            raise ValueError('skill cast or fishing requires a skeletal animation')
        if procedural and (not document or document['mode']!='procedural'):
            raise ValueError('standalone animation document must be procedural')
        doc_sha=document_digest(source) if document else ''
        character_id = str(character.get("id") or "")
        if binding["scope"] == "skill" and binding["slot"] == "cast" and character_id != "human_common":
            raise ValueError("shared spell casts must be registered under human_common")
        if binding["scope"] == "social":
            allowed = {row["slot"] for row in social_slots_for(gender=str(character.get("gender") or ""))}
            if binding["slot"] not in allowed:
                raise ValueError(f"social slot {binding['slot']} is not available for {character_id}")
        clip_id = _clip_id(character_id, binding["scope"], binding["weaponSet"], binding["slot"], int(binding["variant"]))
        binding_id = _binding_id(character_id, binding["scope"], binding["weaponSet"], binding["slot"], int(binding["variant"]))
        clip_name = _canonical_file_stem(binding["scope"], binding["weaponSet"], binding["slot"], int(binding["variant"]))
        if document and document.get('clip_name')!=clip_name:raise ValueError('animation document clip_name does not match semantic binding')
        suffix='.animation.json' if procedural else source.suffix.lower()
        source_path, prepared_path = self._canonical_paths(character, binding, suffix)
        source_path.parent.mkdir(parents=True, exist_ok=True)
        source_sha = self._sha256(source)
        old = connection.execute("SELECT * FROM animation_clips WHERE id=?", (clip_id,)).fetchone()
        old_dict = dict(old) if old else None
        previous_source_sha = str((old_dict or {}).get("source_sha256") or (old_dict or {}).get("sha256") or "")
        same_source = bool(old_dict and previous_source_sha == source_sha)
        if not same_source or not source_path.is_file():
            shutil.copy2(source, source_path)
        prepared_sha = self._sha256(source_path)
        source_sha = prepared_sha

        relative_source = source_path.relative_to(self.root).as_posix()
        relative_prepared = prepared_path.relative_to(self.root).as_posix()
        if old_dict is None:
            connection.execute(
                """INSERT INTO animation_clips(
                    id,character_id,name,source_path,prepared_path,sha256,source_sha256,
                    asset_id,published_sha256,moderation_state,revision,created_at,updated_at,content_updated_at,published_at
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                (clip_id, character_id, clip_name, relative_source, relative_prepared, prepared_sha, source_sha, None, "", "", 1, now, now, now, None),
            )
            outcome = "created"
        else:
            content_changed = str(old_dict.get("sha256") or "") != prepared_sha
            revision = int(old_dict.get("revision") or 1) + (1 if content_changed else 0)
            if content_changed:
                connection.execute(
                    """UPDATE animation_clips SET name=?,source_path=?,prepared_path=?,sha256=?,source_sha256=?,revision=?,updated_at=?,content_updated_at=? WHERE id=?""",
                    (clip_name, relative_source, relative_prepared, prepared_sha, source_sha, revision, now, now, clip_id),
                )
            else:
                connection.execute(
                    """UPDATE animation_clips SET name=?,source_path=?,prepared_path=?,sha256=?,source_sha256=?,revision=?,updated_at=? WHERE id=?""",
                    (clip_name, relative_source, relative_prepared, prepared_sha, source_sha, revision, now, clip_id),
                )
            outcome = "changed" if content_changed else "unchanged"

        connection.execute(
            """INSERT INTO animation_bindings(
                id,character_id,scope,weapon_set,slot,variant,clip_id,weight,looped,priority,created_at,updated_at
            ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT(character_id,scope,weapon_set,slot,variant) DO UPDATE SET
                clip_id=excluded.clip_id,
                looped=excluded.looped,
                priority=excluded.priority,
                updated_at=excluded.updated_at""",
            (
                binding_id, character_id, binding["scope"], binding["weaponSet"], binding["slot"], int(binding["variant"]),
                clip_id, 100, 1 if binding["looped"] else 0, binding["priority"], now, now,
            ),
        )
        if document:
            destination=document_path(source_path)
            if document_path(source).resolve()!=destination.resolve():shutil.copy2(document_path(source),destination)
            save_document(connection,clip_id,document,doc_sha,now)
        return outcome, {"filename": source.name, "clipId": clip_id, "documentOnly":procedural,
                         "metadataOnly":bool(same_source and old_dict and old_dict.get('asset_id')), **binding}

    def assign_file(self, character_id: str, source_path: str, scope: str, weapon_set: str, slot: str, variant: int = 0) -> dict:
        character = self._character(character_id)
        profile = self._profile(character_id)
        source = Path(str(source_path or "")).expanduser().resolve()
        if not source.is_file() or source.suffix.lower() not in ANIMATION_EXTENSIONS:
            raise ValueError("choose an existing .rbxm/.rbxmx animation file")
        if self._is_managed_animation_path(source):
            raise ValueError("managed animation files cannot be manually re-imported")
        scan_root = str(profile.get("scan_root") or "").strip()
        if scan_root:
            try:
                source.relative_to(Path(scan_root).resolve())
            except ValueError as error:
                raise ValueError("manual assignment must use a file from the current scan folder") from error

        binding = normalize_manual_binding(scope, weapon_set, slot, variant)
        now = _now()
        with self.connect() as connection:
            outcome, imported = self._register_source(connection, character, source, binding, now)
            connection.execute(
                "UPDATE animation_profiles SET skeleton_signature=?,updated_at=? WHERE character_id=?",
                (str(character.get("skeleton_signature") or ""), now, character_id),
            )
        self.export()
        return {"characterId": character_id, "outcome": outcome, "item": imported}

    def scan_folder(self, character_id: str, folder: str) -> dict:
        character = self._character(character_id)
        self._profile(character_id)
        root = Path(str(folder or "")).expanduser().resolve()
        if not root.is_dir():
            raise ValueError("choose an existing animation folder")

        files = sorted(
            [
                path.resolve()
                for path in root.rglob("*")
                if path.is_file()
                and path.suffix.lower() in ANIMATION_EXTENSIONS
                and not self._is_managed_animation_path(path.resolve())
            ],
            key=lambda path: path.as_posix().casefold(),
        )
        if len(files) > MAX_SCAN_FILES:
            raise ValueError(f"animation scan found more than {MAX_SCAN_FILES} files; choose a narrower folder")

        recognized = []
        unassigned = []
        coordinate_sources: dict[tuple, Path] = {}
        for path in files:
            classification = classify_animation(path, character_id)
            if classification is None:
                unassigned.append({"path": str(path), "filename": path.name, "reason": "name does not match a registered semantic slot"})
                continue
            coordinate = (
                classification["scope"],
                classification["weaponSet"],
                classification["slot"],
                int(classification["variant"]),
            )
            if coordinate in coordinate_sources:
                raise ValueError(
                    "animation scan is ambiguous: "
                    + f"{coordinate_sources[coordinate].name} and {path.name} map to "
                    + "/".join(str(part) for part in coordinate if str(part) != "")
                )
            coordinate_sources[coordinate] = path
            recognized.append((path, classification))

        imported = []
        unchanged = 0
        changed = 0
        created = 0
        now = _now()
        with self.connect() as connection:
            for source, binding in recognized:
                outcome, item = self._register_source(connection, character, source, binding, now)
                if outcome == "created":
                    created += 1
                elif outcome == "changed":
                    changed += 1
                else:
                    unchanged += 1
                imported.append(item)

            connection.execute(
                "UPDATE animation_profiles SET scan_root=?,skeleton_signature=?,updated_at=? WHERE character_id=?",
                (str(root), str(character.get("skeleton_signature") or ""), now, character_id),
            )

        self.export()
        return {
            "characterId": character_id,
            "rootPath": str(root),
            "filesScanned": len(files),
            "recognized": len(recognized),
            "created": created,
            "changed": changed,
            "unchanged": unchanged,
            "unassigned": unassigned,
            "items": imported,
        }

    @staticmethod
    def _status(row: dict) -> str:
        source = str(row.get("prepared_path") or "")
        if not source:
            return "MISSING"
        if source.endswith('.animation.json'):return 'DOCUMENT_READY'
        asset = str(row.get("asset_id") or "")
        if not asset:
            return "LOCAL_ONLY"
        if str(row.get("published_sha256") or "") == str(row.get("sha256") or ""):
            return "PUBLISHED"
        return "CHANGED"

    def list_for_character(self, character_id: str) -> list[dict]:
        self._profile(character_id)
        with self.connect() as connection:
            rows = connection.execute(
                """SELECT b.id AS binding_id,b.character_id,b.scope,b.weapon_set,b.slot,b.variant,b.clip_id,b.weight,b.looped,b.priority,
                          c.name,c.source_path,c.prepared_path,c.sha256,c.source_sha256,c.asset_id,c.published_sha256,
                          c.moderation_state,c.revision,c.published_at
                   FROM animation_bindings b JOIN animation_clips c ON c.id=b.clip_id
                   WHERE b.character_id=?
                   ORDER BY CASE b.scope WHEN 'base' THEN 0 ELSE 1 END,b.weapon_set,b.slot,b.variant""",
                (character_id,),
            ).fetchall()
        result = []
        for raw in rows:
            row = dict(raw)
            row['document_only']=str(row.get('source_path') or '').endswith('.animation.json')
            with self.connect() as documents:
                row['document']=get_document(documents,row['clip_id'],'procedural' if row['document_only'] else row['sha256'])
            row["status"] = self._status(row)
            with self.connect() as history:
                latest = history.execute("""SELECT operation_path,sha256
                    FROM animation_publications WHERE clip_id=? ORDER BY id DESC LIMIT 1""",
                    (row['clip_id'],)).fetchone()
                row['user_attested'] = bool(latest and
                    str(latest['operation_path']).startswith('studio/user-attested/') and
                    str(latest['sha256']) == str(row['sha256']))
            row["looped"] = bool(row.get("looped"))
            row["animationId"] = f"rbxassetid://{row['asset_id']}" if str(row.get("asset_id") or "").isdigit() else ""
            result.append(row)
        return result

    def snapshot(self, character_id: str | None = None) -> dict:
        with self.connect() as connection:
            characters = [dict(row) for row in connection.execute("SELECT id,display_name,race,gender,skeleton_signature FROM characters ORDER BY race,gender,id")]
        selected = str(character_id or "").strip().lower()
        if not selected and characters:
            selected = str(characters[0]["id"])
        items = self.list_for_character(selected) if selected else []
        selected_row = next((row for row in characters if row['id']==selected), None)
        family = str((selected_row or {}).get('race') or '')
        if not family and selected.endswith('_common'):
            family = next((row['race'] for row in characters if selected == row['race'] + '_common'), '')
        shared = self.shared_rows(family) if family else []
        # Common clips which failed Cloud publication must remain reachable
        # even though they are intentionally absent from Runtime/inherited.
        with self.connect() as connection:
            pending_common_exists = bool(family and connection.execute(
                'SELECT 1 FROM animation_bindings WHERE character_id=? LIMIT 1',
                (family + '_common',)).fetchone())
        # Virtual Common sources have no personal rig tab. An unshare must
        # remove inheritance, not visibility of the still-registered asset.
        common_sources = []
        if pending_common_exists:
            common_id = family + '_common'
            common_sources = items if selected == common_id else self.list_for_character(common_id)
        pending_common = [row for row in common_sources if row['status'] in ('LOCAL_ONLY', 'CHANGED')]
        active_common = {(r['scope'], r['weapon_set'], r['slot'], r['variant'])
                         for r in shared if r['status'] == 'PUBLISHED'
                         and str(r['source_character']).endswith('_common')}
        for row in items:
            row['overriddenByCommon'] = (row['scope'], row['weapon_set'], row['slot'], row['variant']) in active_common
        local_keys = {(r['scope'],r['weapon_set'],r['slot'],r['variant']) for r in items}
        inherited = [dict(row, inherited=True, scope=row['scope'], weapon_set=row['weapon_set'],
                          sourceCharacter=row['source_character'], sourceBindingId=row['source_binding_id'],
                          status='COMMON', binding_id='', source_path='', document_only=False,
                          name=(row['source_character'] + '_' + row['name'])
                          if str(row['source_character']).endswith('_common') else row['name'],
                          missing=False, shared=True)
                     for row in shared if row['status']=='PUBLISHED' and
                     ((row['scope'],row['weapon_set'],row['slot'],row['variant']) not in local_keys
                      or str(row['source_character']).endswith('_common'))]
        profile = self._profile(selected) if selected else None
        character = next((row for row in characters if row["id"] == selected), None)
        compatible = bool(profile and character and str(profile.get("skeleton_signature") or "") == str(character.get("skeleton_signature") or ""))
        return {
            "schemaVersion": SCHEMA_VERSION,
            "project": PROJECT,
            "characterId": selected,
            "characters": characters,
            "profile": profile,
            "skeletonCompatible": compatible,
            "weaponSets": list(WEAPON_SETS),
            "namingExamples": list(NAMING_EXAMPLES),
            "filenameRules": filename_rule_catalog(selected),
            "slotCatalog": {
                "base": BASE_SLOT_CATALOG,
                "emotions": EMOTION_SLOT_CATALOG,
                "social": social_slots_for(selected, str((character or {}).get("gender") or "")),
                "fishing": FISHING_SLOT_CATALOG,
                "weapon": {weapon_set: list(_catalog_for_weapon(weapon_set).values()) for weapon_set in WEAPON_SETS},
            },
            "items": items,
            "shared": shared,
            "commonPending": pending_common,
            "commonSources": common_sources,
            "sharedCandidates": self.shared_candidates(family),
            "inherited": inherited,
            "summary": {
                "registered": len(items),
                "published": sum(row["status"] == "PUBLISHED" for row in items),
                "localOnly": sum(row["status"] == "LOCAL_ONLY" for row in items),
                "changed": sum(row["status"] == "CHANGED" for row in items),
            },
        }

    def clip(self, clip_id: str) -> dict:
        with self.connect() as connection:
            row = connection.execute(
                """SELECT b.id AS binding_id,b.character_id,b.scope,b.weapon_set,b.slot,b.variant,b.clip_id,b.weight,b.looped,b.priority,
                          c.name,c.source_path,c.prepared_path,c.sha256,c.source_sha256,c.asset_id,c.published_sha256,
                          c.moderation_state,c.revision,c.published_at
                   FROM animation_bindings b JOIN animation_clips c ON c.id=b.clip_id WHERE c.id=?""",
                (clip_id,),
            ).fetchone()
        if not row:
            raise ValueError(f"unknown animation clip: {clip_id}")
        value = dict(row)
        value["status"] = self._status(value)
        value["looped"] = bool(value.get("looped"))
        return value


    def set_weight(self, binding_id: str, weight: int) -> dict:
        weight = max(1, min(10000, int(weight)))
        with self.connect() as connection:
            row = connection.execute("SELECT * FROM animation_bindings WHERE id=?", (binding_id,)).fetchone()
            if not row:
                raise ValueError(f"unknown animation binding: {binding_id}")
            connection.execute("UPDATE animation_bindings SET weight=?,updated_at=? WHERE id=?", (weight, _now(), binding_id))
            character_id = str(row["character_id"])
        self.export()
        return self.snapshot(character_id)

    def delete_binding(self, binding_id: str) -> dict:
        with self.connect() as connection:
            row = connection.execute("SELECT * FROM animation_bindings WHERE id=?", (binding_id,)).fetchone()
            if not row:
                raise ValueError(f"unknown animation binding: {binding_id}")
            character_id = str(row["character_id"])
            clip_id = str(row["clip_id"])
            connection.execute("DELETE FROM animation_shared_bindings WHERE source_binding_id=?", (binding_id,))
            connection.execute("DELETE FROM animation_bindings WHERE id=?", (binding_id,))
            other = connection.execute("SELECT 1 FROM animation_bindings WHERE clip_id=? LIMIT 1", (clip_id,)).fetchone()
            if other is None:
                retire_unbound_clip(connection, "character", clip_id)
        self.export()
        return self.snapshot(character_id)
