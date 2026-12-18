from __future__ import annotations

from services.projection_io import atomic_text

from model_publication_service import staged_model

from pathlib import Path
import hashlib
import json
import re
import shutil
import time
from datetime import datetime, timezone

from sqlite_connection import connect as connect_sqlite
from services.texture_alpha import texture_uses_alpha
from services import location_asset_rename
from services.location_publication_audit_keys import freeze_before_identity_change
from services.location_fbx_inspection import inspect as inspect_location_fbx
from services.mesh_authoring_policy import normalize_location_options, new_location_mesh_options
from services.retired_col_mesh import strip_options
from services import location_asset_taxonomy as taxonomy
from services.location_asset_category_migration import migrate_ivy_category
from services import location_asset_alpha
from services import mesh_visual_appearance as appearance
from services import location_collision_blueprint
from services import location_lod_resource
from services.texture_atlas_registry import AtlasRegistry, parse_filename

from opencloud_assets import (
    create_model_asset,
    wait_for_operation,
)

SCHEMA_VERSION = 6
PROJECT = "game1"
CATEGORIES = taxonomy.CATEGORIES
CATEGORY_LABELS = taxonomy.CATEGORY_LABELS
TEXTURE_SUFFIXES = (".png", ".jpg", ".jpeg")
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9_]{0,63}$")


def parse_bool(value, default: bool = False) -> bool:
    if value is None:
        return default
    if isinstance(value, bool):
        return value
    if isinstance(value, (int, float)):
        return value != 0
    normalized = str(value).strip().lower()
    if normalized in {"1", "true", "yes", "on"}:
        return True
    if normalized in {"0", "false", "no", "off", ""}:
        return False
    raise ValueError("destructible must be a boolean")


def slugify_english(value: str) -> str:
    text = str(value or "").strip().lower()
    text = re.sub(r"[^a-z0-9]+", "_", text).strip("_")
    text = re.sub(r"_+", "_", text)
    if not text:
        raise ValueError("asset name must contain latin letters or digits so a slug can be generated")
    if len(text) > 64:
        text = text[:64].rstrip("_")
    if not SLUG_RE.fullmatch(text):
        raise ValueError("generated location asset slug is invalid")
    return text


class LocationAssetStore:
    def __init__(self, root: Path, *, atlases=None):
        self.root = root.resolve()
        self.runtime = self.root / ".control-center"
        self.runtime.mkdir(parents=True, exist_ok=True)
        self.db = self.runtime / "game1.db"
        self._init()
        migrate_ivy_category(self)
        location_lod_resource.ensure_schema(self)
        self.atlases = atlases if atlases is not None else AtlasRegistry(self.root)
        self._index_legacy_texture_publications()
        with self.connect() as db:
            columns = {r[1] for r in db.execute('PRAGMA table_info(location_assets)')}
            unfinished = bool('texture_path' in columns)  # upgrade before projections
        if not unfinished:
            self.export()

    def connect(self):
        # Shared closing connection commits/rolls back AND releases the file handle.
        # sqlite3.Connection.__exit__ alone leaves the database open on Windows.
        return connect_sqlite(self.db)

    def _init(self):
        with self.connect() as connection:
            connection.execute(
                """CREATE TABLE IF NOT EXISTS location_assets(
                    slug TEXT PRIMARY KEY,
                    name_en TEXT NOT NULL,
                    category TEXT NOT NULL,
                    model_path TEXT NOT NULL DEFAULT '',
                    model_sha256 TEXT NOT NULL DEFAULT '',
                    model_asset_id TEXT,
                    model_published_sha256 TEXT NOT NULL DEFAULT '',
                    model_moderation_state TEXT NOT NULL DEFAULT '',
                    destructible INTEGER NOT NULL DEFAULT 0,
                    revision INTEGER NOT NULL DEFAULT 1,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    published_at REAL
                )"""
            )
            columns = {row[1] for row in connection.execute("PRAGMA table_info(location_assets)").fetchall()}
            required = {
                'slug','name_en','category','model_path','model_sha256',
                'model_asset_id','model_published_sha256','model_moderation_state',
                'destructible','revision','created_at','updated_at','published_at',
            }
            if not required.issubset(columns):
                missing = ", ".join(sorted(required - columns))
                raise RuntimeError(f"Location Asset database schema is incomplete after migration: {missing}")
            connection.execute(
                """CREATE TABLE IF NOT EXISTS location_asset_publications(
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    asset_slug TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    revision INTEGER NOT NULL,
                    asset_id TEXT NOT NULL,
                    operation_path TEXT NOT NULL,
                    sha256 TEXT NOT NULL,
                    moderation_state TEXT NOT NULL DEFAULT '',
                    published_at REAL NOT NULL
                )"""
            )
            connection.execute("""CREATE TABLE IF NOT EXISTS location_asset_mesh_id_inventory(
                asset_slug TEXT NOT NULL,
                model_asset_id TEXT NOT NULL,
                meshes_json TEXT NOT NULL,
                observed_at REAL NOT NULL,
                PRIMARY KEY(asset_slug,model_asset_id)
            )""")
            if not connection.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='location_asset_rig_manifests'").fetchone():
                # Additive M256 storage. Back up current identity and publications.
                target_dir = self.runtime / 'backups'
                target_dir.mkdir(parents=True, exist_ok=True)
                target = target_dir / ('location_rig_manifest_m256_' +
                    datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '.sqlite')
                with connect_sqlite(target) as saved:
                    connection.backup(saved)
            connection.execute("""CREATE TABLE IF NOT EXISTS location_asset_rig_manifests(
                asset_slug TEXT NOT NULL,
                model_asset_id TEXT NOT NULL,
                source_sha256 TEXT NOT NULL,
                manifest_json TEXT NOT NULL,
                created_at REAL NOT NULL,
                PRIMARY KEY(asset_slug, model_asset_id)
            )""")
            if 'mesh_options_json' not in columns:
                # Capture a consistent SQLite snapshot before the additive migration.
                # Do not mix the backup with the authoring source/assets.
                backup_dir = self.runtime / 'backups'
                backup_dir.mkdir(parents=True, exist_ok=True)
                backup = backup_dir / ('location_mesh_options_m232_' +
                    datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '.sqlite')
                with connect_sqlite(backup) as saved:
                    connection.backup(saved)
                connection.execute("ALTER TABLE location_assets ADD COLUMN mesh_options_json TEXT NOT NULL DEFAULT '{}'")
            # M343: versioned Part recipes, independent of existing Places.
            connection.execute("""CREATE TABLE IF NOT EXISTS location_asset_collision_blueprints(
                asset_slug TEXT NOT NULL,
                revision INTEGER NOT NULL,
                blueprint_json TEXT NOT NULL,
                sha256 TEXT NOT NULL,
                captured_at REAL NOT NULL,
                PRIMARY KEY(asset_slug,revision)
            )""")
            connection.execute("""CREATE INDEX IF NOT EXISTS idx_location_collision_latest
                ON location_asset_collision_blueprints(asset_slug,revision DESC)""")
            connection.execute("""CREATE TABLE IF NOT EXISTS location_asset_slug_aliases(
                old_slug TEXT PRIMARY KEY,
                current_slug TEXT NOT NULL,
                renamed_at REAL NOT NULL
            )""")
            if 'surface_material' not in columns:
                # Additive, idempotent: old rows keep their existing physical appearance.
                backup_dir = self.runtime / 'backups'
                backup_dir.mkdir(parents=True, exist_ok=True)
                path = backup_dir / ('location_surface_material_m249_' +
                    datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '.sqlite')
                with connect_sqlite(path) as saved:
                    connection.backup(saved)
                connection.execute("ALTER TABLE location_assets ADD COLUMN surface_material TEXT NOT NULL DEFAULT 'default'")
            if 'alpha_enabled' not in columns:
                # M250 additive migration: no change to current Place; the
                # next explicit Sync applies opaque mode. Back up SQLite first.
                backup_dir = self.runtime / 'backups'
                backup_dir.mkdir(parents=True, exist_ok=True)
                path = backup_dir / ('location_alpha_m250_' +
                    datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '.sqlite')
                with connect_sqlite(path) as saved:
                    connection.backup(saved)
                connection.execute('ALTER TABLE location_assets ADD COLUMN alpha_enabled INTEGER NOT NULL DEFAULT 0')
            # Separate appearance from the sound-surface classification.
            # Old rows remain atlas based. Never invent Image IDs for material mode.
            appearance_columns = {
                'appearance_mode': "TEXT NOT NULL DEFAULT 'atlas'",
                'visual_material': "TEXT NOT NULL DEFAULT 'Plastic'",
                'visual_color': "TEXT NOT NULL DEFAULT '#FFFFFF'",
            }
            if any(key not in columns for key in appearance_columns):
                # Keep a durable pre-migration snapshot. ClosingConnection
                # releases Windows file handles when a test tempdir is removed.
                backup_dir = self.runtime / 'backups'
                backup_dir.mkdir(parents=True, exist_ok=True)
                backup = backup_dir / ('location_visual_appearance_m343d_' +
                    datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '.sqlite')
                with connect_sqlite(backup) as saved:
                    connection.backup(saved)
            for key, declaration in appearance_columns.items():
                if key not in columns:
                    connection.execute(f'ALTER TABLE location_assets ADD COLUMN {key} {declaration}')
            # Owner-era texture columns remain readable only until the M203
            # atlas migration drops them; never mutate old Image Asset IDs.

    def _index_legacy_texture_publications(self) -> None:
        # Import history into the shared registry without renaming files or
        # changing any published Roblox identity. Conflicts remain pending.
        with self.connect() as connection:
            columns = {r[1] for r in connection.execute('PRAGMA table_info(location_assets)')}
            if not {'texture_sha256','texture_asset_id','texture_published_sha256'} <= columns:
                return
            rows = connection.execute("""SELECT slug,texture_sha256,texture_asset_id
                FROM location_assets WHERE texture_sha256=texture_published_sha256
                AND texture_asset_id IS NOT NULL""").fetchall()
        self.atlases.import_legacy_publications('location_asset', [
            {'id':r['slug'],'sha256':r['texture_sha256'],'imageId':r['texture_asset_id']}
            for r in rows])

    @staticmethod
    def _sha256(path: Path) -> str:
        digest = hashlib.sha256()
        with path.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
        return digest.hexdigest()

    @staticmethod
    def options_category_ids() -> tuple[str, ...]:
        return CATEGORIES

    def aliases_for(self, slug: str) -> list[str]:
        return location_asset_rename.aliases(self, slug)

    def rename_identity(self, old_slug: str, payload: dict) -> dict:
        return location_asset_rename.rename(self, old_slug, payload)

    def options(self) -> dict:
        return dict(taxonomy.options(), visualMaterials=appearance.options())

    @staticmethod
    def _texture_current(row: dict) -> bool:
        return bool(
            str(row.get("texture_asset_id") or "")
            and str(row.get("texture_published_sha256") or "") == str(row.get("texture_sha256") or "")
        )

    def _status(self, row: dict) -> str:
        model_current = bool(row.get('model_asset_id') and
            row.get('model_published_sha256') == row.get('model_sha256'))
        if not row.get('model_path'):
            return 'INCOMPLETE'
        if row.get('appearanceMode') == 'material':
            if model_current:
                return 'PUBLISHED'
        elif not row.get('atlasVariantId'):
            return 'INCOMPLETE'
        elif model_current and self._texture_current(row):
            return 'PUBLISHED'
        return 'UPDATE_AVAILABLE' if row.get('model_asset_id') else 'LOCAL_ONLY'

    def _raw_get(self, slug: str) -> dict | None:
        normalized = str(slug or "").strip().lower()
        if not normalized:
            return None
        with self.connect() as connection:
            row = connection.execute("SELECT * FROM location_assets WHERE slug=?", (normalized,)).fetchone()
        return dict(row) if row else None

    def _analysis_path(self, slug: str) -> Path:
        if not SLUG_RE.fullmatch(str(slug)):
            raise ValueError('invalid Location Asset slug for FBX analysis')
        return self.root / 'assets/manifests/location-assets-fbx' / f'{slug}.json'

    def _fbx_analysis(self, row: dict) -> dict | None:
        path = self._analysis_path(row['slug'])
        if not path.is_file():
            for alias in reversed(self.aliases_for(row['slug'])):
                candidate = self._analysis_path(alias)
                if candidate.is_file():
                    path = candidate
                    break
            else:
                return None
        try:
            document = json.loads(path.read_text(encoding='utf-8'))
        except (OSError, UnicodeError, json.JSONDecodeError):
            return None
        if (document.get('sourceSha256') != row.get('model_sha256')
                or not isinstance(document.get('analysis'), dict)):
            return None
        return document['analysis']

    def _save_fbx_analysis(self, slug: str, sha: str, analysis: dict) -> None:
        destination = self._analysis_path(slug)
        destination.parent.mkdir(parents=True, exist_ok=True)
        payload = {'schemaVersion': 1, 'slug': slug, 'sourceSha256': sha,
                   'analysis': analysis}
        staged = destination.with_suffix('.tmp')
        staged.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
        staged.replace(destination)

    def inspect_source_fbx(self, source_path: str) -> dict:
        """Pure preview matching Real Estate /inspect. No registration or uploads."""
        source = Path(str(source_path or '')).expanduser().resolve()
        analysis = inspect_location_fbx(self.root, source)
        return {'sourcePath':str(source), 'name':source.stem,
                'analysis':analysis, 'meshOptions':normalize_location_options(analysis, {})}

    def inspect_registered_fbx(self, slug: str) -> dict:
        """Explicit inspection of a pre-M231 canonical FBX (no asset revision)."""
        row = self._raw_get(slug)
        if not row:
            raise ValueError('unknown Location Asset')
        source = self.root / str(row['model_path'])
        if not source.is_file() or self._sha256(source) != row['model_sha256']:
            raise ValueError('canonical FBX missing or changed; save a new revision first')
        analysis = inspect_location_fbx(self.root, source)
        # Another tab may have registered a new revision during inspection.
        current = self._raw_get(slug)
        if not current or current['model_sha256'] != row['model_sha256']:
            raise ValueError('FBX revision changed during inspection; retry')
        self._save_fbx_analysis(slug, row['model_sha256'], analysis)
        self.export()
        return self.get(slug)

    def _decorate(self, row, rows_by_slug=None, atlas_catalog=None) -> dict:
        """Only a direct binding determines the effective image publication."""
        result = dict(row)
        result['lod1'] = location_lod_resource.describe(self, result['slug'])
        result['fbxAnalysis'] = self._fbx_analysis(result)
        result['rigManifest'] = (self.rig_manifest(str(result.get('slug') or ''),
                                 str(result.get('model_asset_id') or ''))
                                 if result.get('model_asset_id') else None)
        analysis = result['fbxAnalysis']
        # Legacy static publications have no v2 rig manifest. A SHA-bound
        # inspection proves the *published* FBX contains no skeleton; Studio
        # independently checks its loaded geometry for Bones and RootPart.
        result['needsFbxInspection'] = bool(
            result.get('model_asset_id') and not result['rigManifest']
            and result.get('model_sha256')
            and result.get('model_sha256') == result.get('model_published_sha256')
            and analysis is None)
        result['legacyStaticPublication'] = bool(
            result.get('model_asset_id') and not result['rigManifest']
            and result.get('model_sha256')
            and result.get('model_sha256') == result.get('model_published_sha256')
            and isinstance(analysis, dict)
            and isinstance(analysis.get('meshes'), list) and analysis['meshes']
            and not analysis.get('unassignedArmatures')
            and not any(mesh.get('bones') or str(mesh.get('name', '')).casefold() == 'rig_carrier'
                        for mesh in analysis['meshes']))
        try:
            stored_options = json.loads(result.pop('mesh_options_json', '{}') or '{}')
            result['meshOptions'] = strip_options(stored_options) if isinstance(stored_options, dict) else {}
        except (ValueError, TypeError):
            result['meshOptions'] = {}

        atlas_catalog = self.atlases.catalog() if atlas_catalog is None else atlas_catalog
        binding = self.atlases.binding('location_asset', str(result.get('slug') or ''))
        result['destructible'] = bool(result.get('destructible'))
        collision = location_collision_blueprint.latest(self, result['slug'])
        # A Collision Blueprint v2 is relative to a specific published visual
        # Mesh ID. Replacing an FBX may replace the mesh and/or remove its rig.
        # Keep immutable history, but never apply an anchor that cannot be
        # verified against the CURRENT publication's Mesh ID inventory.
        stale_collision = False
        if (collision and result.get('model_asset_id')
                and collision['blueprint'].get('schemaVersion') == 2):
            anchor_id = collision['blueprint']['anchor']['meshId']
            with self.connect() as db:
                inventory_row = db.execute(
                    'SELECT meshes_json FROM location_asset_mesh_id_inventory '
                    'WHERE asset_slug=? AND model_asset_id=?',
                    (result['slug'], str(result.get('model_asset_id') or ''))).fetchone()
            try:
                published_ids = {str(part['meshId']) for part in
                    json.loads(inventory_row['meshes_json'])} if inventory_row else set()
            except (TypeError, ValueError, KeyError):
                published_ids = set()
            stale_collision = anchor_id not in published_ids
        result['collisionBlueprintNeedsCapture'] = stale_collision
        result['collisionBlueprintRetainedRevision'] = collision['revision'] if collision else 0
        active_collision = None if stale_collision else collision
        result['collisionBlueprintRevision'] = active_collision['revision'] if active_collision else 0
        result['collisionBlueprintPartCount'] = len(active_collision['blueprint']['parts']) if active_collision else 0
        result['collisionBlueprint'] = active_collision['blueprint'] if active_collision else None
        result['collisionBlueprintSha256'] = active_collision['sha256'] if active_collision else ''
        result['surfaceMaterial'] = result.get('surface_material') or 'default'
        result['appearanceMode'] = result.get('appearance_mode') or 'atlas'
        result['visualMaterial'] = result.get('visual_material') or 'SmoothPlastic'
        result['visualColor'] = result.get('visual_color') or '#FFFFFF'
        result['alphaEnabled'] = bool(result.get('alpha_enabled', 0))
        result['materialDefinition'] = taxonomy.MATERIAL_BY_ID.get(result['surfaceMaterial'], taxonomy.MATERIAL_BY_ID['default']).copy()
        for field, default in (('texture_path',''),('texture_filename',''),('texture_sha256',''),
                               ('texture_asset_id',None),('texture_published_sha256',''),
                               ('texture_moderation_state',''),('texture_reference_slug','')):
            result.setdefault(field,default)
        if binding:
            result.update(texture_path=binding['source_path'],
                texture_filename=binding['original_filename'],
                texture_sha256=binding['source_sha256'],
                texture_asset_id=binding['published_id'],
                texture_published_sha256=binding['published_sha256'],
                texture_moderation_state=binding['moderation_state'],
                atlasVariantId=binding['variant_id'],
                atlasFamily=binding['atlas_key'],
                atlasResolution=binding['resolution'],
                bindingRevision=binding['revision'],
                # An unacknowledged *atlas binding* is not proof that any
                # placed mesh is stale. Only a Studio Find report can establish
                # an actionable difference. Keep the unverified state neutral.
                studioSyncStatus=('synced' if binding['syncStatus'] == 'synced' else 'unverified'),
                atlasVariants=self.atlases.attached_variants('location_asset', result['slug']))
        result.setdefault('atlasVariants', self.atlases.attached_variants('location_asset', result['slug']))
        result['textureUsesAlpha'] = (texture_uses_alpha(self.root, str(result.get('texture_path') or ''))
                                       if binding and binding['current'] else None)
        # A variant is the stable identity; its current published Image ID is
        # resolved only when exporting/loading. Image ID is never authored.
        variant_lookup = {int(v['id']): v for family in atlas_catalog
                          for v in family.get('variants', [])}
        mesh_atlases_current = True
        for mesh_name, settings in result['meshOptions'].items():
            if not isinstance(settings, dict) or not appearance.uses_atlas(settings.get('appearanceMode')):
                continue
            variant_id = settings.get('atlasVariantId', 0)
            if not variant_id:
                continue  # inherited asset atlas is validated by _status
            variant = variant_lookup.get(variant_id)
            if variant and variant['current']:
                settings['texture_asset_id'] = str(variant['published_id'])
            else:
                mesh_atlases_current = False
                settings['texture_asset_id'] = ''
        result['meshAtlasesCurrent'] = mesh_atlases_current
        if result['appearanceMode'] == 'material':
            # No active texture identity, even when a historical atlas remains
            # attached for an explicit future switch back to atlas mode.
            result.update(texture_asset_id=None, texture_path='', texture_filename='',
                          texture_sha256='', texture_published_sha256='',
                          atlasVariantId=0, atlasVariants=[], bindingRevision=int(result.get('revision') or 1),
                          textureUsesAlpha=None)
        result['atlasLegacyWarning'] = bool(binding and not parse_filename(result['texture_filename']))
        result['status'] = self._status(result)
        if not result['meshAtlasesCurrent'] and result['status'] == 'PUBLISHED':
            result['status'] = 'UPDATE_AVAILABLE' if result.get('model_asset_id') else 'LOCAL_ONLY'
        result['category_label'] = CATEGORY_LABELS.get(result.get('category'), str(result.get('category') or ''))
        return result

    def list(self) -> list[dict]:
        with self.connect() as connection:
            rows = [dict(row) for row in connection.execute(
                "SELECT * FROM location_assets ORDER BY category,name_en,slug"
            ).fetchall()]
        rows_by_slug = {str(row.get("slug") or ""): row for row in rows}
        atlas_catalog = self.atlases.catalog()
        decorated = [self._decorate(row, rows_by_slug, atlas_catalog) for row in rows]
        # Read-only library presentation: reuse the scan inventory already in SQLite.
        # No Roblox asset loads, no inference from names in an FBX.
        with self.connect() as db:
            inventories = db.execute('SELECT asset_slug,model_asset_id,meshes_json '
                'FROM location_asset_mesh_id_inventory').fetchall()
        by_version = {(record['asset_slug'],str(record['model_asset_id'])):
            json.loads(record['meshes_json']) for record in inventories}
        for item in decorated:
            item['publishedVisualMeshes'] = [
                {'meshId':entry['meshId'],'name':name}
                for entry in by_version.get((item['slug'],str(item.get('model_asset_id') or '')),[])
                for name in entry.get('visualNames',[])
            ]
        return decorated

    def get(self, slug: str) -> dict | None:
        row = self._raw_get(slug)
        return self._decorate(row) if row else None

    def collision_blueprint_history(self, slug: str, limit: int = 25) -> list[dict]:
        return location_collision_blueprint.history(self, slug, limit)

    def collision_blueprint(self, slug: str) -> dict | None:
        return location_collision_blueprint.latest(self, slug)

    def save_collision_blueprint(self, slug: str, payload: dict) -> dict:
        """Persist a complete validated capture; never mutate Roblox Place."""
        saved = location_collision_blueprint.save(self, slug, payload)
        self.export()
        return saved

    def update_alpha(self, slug: str, payload: dict) -> dict:
        """Update per-consumer alpha only; NEVER publish or bind Atlas/Model."""
        if not SLUG_RE.fullmatch(slug):
            raise ValueError('invalid Location Asset slug')
        return location_asset_alpha.update(self, slug, payload)

    def _archive_existing(self, path: Path, slug: str, revision: int):
        """Archive replaced MODEL FBX; never retire Atlas Registry files."""
        if not path.is_file():
            return
        relative = path.resolve().relative_to(self.root)
        destination = self.root / 'assets/reimported/location-assets' / slug / f'r{revision:04d}' / Path(*relative.parts[-2:])
        destination.parent.mkdir(parents=True, exist_ok=True)
        if not destination.exists():
            shutil.copy2(path, destination)

    def register(self, payload: dict) -> dict:
        incoming_slug = str(payload.get("slug") or "").strip().lower()
        old = self._raw_get(incoming_slug) if incoming_slug else None
        name_en = str(payload.get("nameEn") or (old.get("name_en") if old else "") or "").strip()
        if not name_en:
            raise ValueError("location asset name is required")
        slug = incoming_slug or (str(old.get("slug") or "") if old else "") or slugify_english(name_en)
        if not SLUG_RE.fullmatch(slug):
            raise ValueError("location asset slug must be lowercase snake_case")
        if old is None:
            old = self._raw_get(slug)
        if old is None:
            with self.connect() as db:
                if db.execute('SELECT 1 FROM location_asset_slug_aliases WHERE old_slug=?',
                              (slug,)).fetchone():
                    raise ValueError('slug belongs to a renamed Location Asset; reserved for history')
        # Registration and editing have separate authoring contracts. A stale
        # editor must never accidentally create a new asset or overwrite an
        # unrelated slug that somebody registered in another tab.
        if payload.get('createOnly') and old is not None:
            raise ValueError('asset already registered; open Edit instead')
        if payload.get('editOnly') and old is None:
            raise ValueError('asset no longer registered; refresh the library')
        expected = payload.get('expectedRevision')
        if expected is not None and (old is None or type(expected) is not int or
                                     int(old['revision']) != expected):
            raise ValueError('Location Asset changed since Edit opened; refresh before saving')
        category = str(payload.get("category") or (old.get("category") if old else "") or "").strip().lower()
        destructible = parse_bool(payload.get("destructible"), bool(old.get("destructible")) if old else False)
        surface_material = taxonomy.surface_material(payload.get('surfaceMaterial',
            old.get('surface_material', 'default') if old else 'default'))
        # The modern editor always specifies one of the two appearance modes.
        # Legacy programmatic registration may supply an Atlas without a mode;
        # infer the combined mode instead of silently rejecting its Image source.
        initial_mode = (old.get('appearance_mode') if old else
            'material_atlas' if (payload.get('textureSourcePath') or payload.get('atlasVariantId'))
            else 'material')
        appearance_mode, visual_material, visual_color = appearance.validated(
            payload.get('appearanceMode', initial_mode),
            payload.get('visualMaterial', old.get('visual_material') if old else 'Plastic'),
            payload.get('visualColor', old.get('visual_color') if old else '#FFFFFF'))
        alpha_enabled = (location_asset_alpha.validate_alpha(payload['alphaEnabled'])
                         if 'alphaEnabled' in payload else bool(old.get('alpha_enabled')) if old else False)
        if category not in CATEGORIES:
            raise ValueError("location asset category must be one of: " + ", ".join(CATEGORIES))

        selected_model = str(payload.get("modelSourcePath") or "").strip()
        inspected = None
        if payload.get('inspectFbx') is True:
            if not selected_model:
                raise ValueError('FBX inspection requires a selected model file')
            candidate = Path(selected_model).expanduser().resolve()
            if not candidate.is_file() or candidate.suffix.casefold() != '.fbx':
                raise ValueError('choose a valid Location Asset FBX')
            inspected = inspect_location_fbx(self.root, candidate)
        # Campfires have a stable two-socket authoring contract. The fire
        # presentation and the pot attachment must remain independently
        # addressable across immutable FBX publications.
        if inspected is not None and slug.startswith('campfire_'):
            bone_names = {bone.get('name')
                          for mesh in inspected.get('meshes', [])
                          for bone in mesh.get('bones', [])
                          if isinstance(bone, dict)}
            required = {'fire_socket', 'cooking_pot_01_socket'}
            missing = sorted(required - bone_names)
            if missing:
                raise ValueError('campfire FBX requires Bones: ' + ', '.join(missing))
        # Physics authoring is explicit. Old registrations retain their original
        # model behavior until the operator saves per-mesh controls.
        option_source = payload.get('meshOptions')
        prior_options = json.loads(old.get('mesh_options_json') or '{}') if old else {}
        # M256 pre-authoring registries may have erroneously exposed carrier as
        # editable visual physics. That generated slot is never authoritative.
        prior_options.pop('rig_carrier', None)
        if option_source is not None and inspected is None:
            inspected = self._fbx_analysis(old) if old else None
            if inspected is None:
                raise ValueError('Analyze the FBX before saving per-mesh physics')
        if isinstance(option_source, dict):
            valid_names={mesh['name'] for mesh in (inspected or {}).get('meshes', [])}
            if set(option_source)-valid_names:
                raise ValueError('meshOptions references missing FBX meshes')
            option_source = {name: dict(settings) if isinstance(settings, dict) else settings
                             for name, settings in option_source.items()}
            for mesh_name, settings in option_source.items():
                if not isinstance(settings, dict):
                    continue
                source_path = settings.pop('textureSourcePath', '')
                if source_path:
                    if settings.get('appearanceMode') not in ('atlas', 'material_atlas'):
                        raise ValueError(f'{mesh_name}: choose Atlas appearance before selecting an image')
                    if settings.get('atlasVariantId'):
                        raise ValueError(f'{mesh_name}: choose an atlas file OR registered variant')
                    settings['atlasVariantId'] = self.atlases.adopt_file(str(source_path))['id']
        # Defaults are assigned only at first registration. Revising an existing
        # asset must never silently rewrite its physics or atlas overrides.
        if old is None and inspected is not None and payload.get('seedNewMeshDefaults') is True:
            option_source = new_location_mesh_options(inspected, option_source)
        effective_options = (normalize_location_options(inspected, option_source)
            if option_source is not None else
            normalize_location_options(inspected, prior_options) if inspected and prior_options else prior_options)
        for mesh_name, settings in effective_options.items():
            if not isinstance(settings, dict) or not appearance.uses_atlas(settings.get('appearanceMode')):
                continue
            variant_id = settings.get('atlasVariantId', 0)
            if variant_id:
                variant = self.atlases.get_variant(variant_id)
                if not variant or variant['retired']:
                    raise ValueError(f'{mesh_name}: select an active Atlas Registry variant')
        selected_texture = str(payload.get('textureSourcePath') or '').strip()
        atlas_variant_id = int(payload.get('atlasVariantId') or 0)
        if payload.get('textureReferenceSlug'):
            raise ValueError('select an independent Atlas Registry variant, not a model owner')
        if selected_texture and atlas_variant_id:
            raise ValueError('choose either an atlas file or registered variant')
        if appearance_mode == 'material':
            if selected_texture or atlas_variant_id:
                raise ValueError('material appearance must not publish or select an atlas')
        else:
            if selected_texture:
                atlas_variant_id = self.atlases.adopt_file(selected_texture)['id']
            if not atlas_variant_id and old:
                binding = self.atlases.binding('location_asset', slug)
                atlas_variant_id = int(binding['variant_id']) if binding else 0
            if not atlas_variant_id or not self.atlases.get_variant(atlas_variant_id):
                raise ValueError('select an independent atlas variant or PNG/JPG source')
        for mesh_name, settings in effective_options.items():
            if not isinstance(settings, dict) or not appearance.uses_atlas(settings.get('appearanceMode')):
                continue
            if not settings.get('atlasVariantId') and appearance_mode == 'material':
                raise ValueError(f'{mesh_name}: select an Atlas Registry variant for this MeshPart')
        if old is None and not selected_model:
            raise ValueError('choose a location asset FBX before registration')

        now = time.time()
        revision = int(old.get("revision") or 0) + 1 if old else 1
        # Model rows do not store authoritative atlas paths/IDs.
        values = {'model_path': str(old.get('model_path') or '') if old else '',
                  'model_sha256': str(old.get('model_sha256') or '') if old else ''}
        texture_filename = ''
        texture_asset_id = None
        texture_published_sha256 = ''
        texture_moderation_state = ''
        stored_reference = ''

        # Legacy API callers that omit inspectFbx can analyze the registered
        # canonical source later; all Asset Manager writes request inspection.
        if selected_model:
            selected = Path(selected_model).expanduser().resolve()
            if not selected.is_file() or selected.suffix.lower() != ".fbx":
                raise ValueError("location asset model must be an FBX file")
            canonical_target = self.root / "assets/source/location-assets" / category / slug / "model" / f"{slug}.fbx"
            canonical_target.parent.mkdir(parents=True, exist_ok=True)
            if old:
                self._archive_existing(canonical_target, slug, int(old.get("revision") or 1))
            shutil.copy2(selected, canonical_target)
            values["model_path"] = canonical_target.relative_to(self.root).as_posix()
            values["model_sha256"] = self._sha256(canonical_target)

        with self.connect() as connection:
            connection.execute("""INSERT OR REPLACE INTO location_assets (
                slug,name_en,category,model_path,model_sha256,model_asset_id,
                model_published_sha256,model_moderation_state,destructible,
                revision,created_at,updated_at,published_at,mesh_options_json,surface_material,alpha_enabled,
                appearance_mode,visual_material,visual_color
            ) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
            (slug,name_en,category,values['model_path'],values['model_sha256'],
             old.get('model_asset_id') if old else None,
             str(old.get('model_published_sha256') or '') if old else '',
             str(old.get('model_moderation_state') or '') if old else '',
             1 if destructible else 0,revision,old.get('created_at') if old else now,
             now,old.get('published_at') if old else None,
             json.dumps(effective_options, ensure_ascii=False, sort_keys=True),surface_material,int(alpha_enabled),
             appearance_mode,visual_material,visual_color))
        if appearance.uses_atlas(appearance_mode):
            self.atlases.bind('location_asset', slug, atlas_variant_id, allow_unpublished=True)
        if inspected is not None:
            self._save_fbx_analysis(slug, values['model_sha256'], inspected)
        self.export()
        return self.get(slug)

    def select_atlas(self, slug: str, variant_id: int, expected_revision: int | None) -> dict:
        row = self._raw_get(slug)
        if not row:
            raise ValueError('unknown location asset')
        if row.get('appearance_mode') == 'material':
            if expected_revision is not None and expected_revision != int(row['revision']):
                raise ValueError('appearance revision changed; refresh before binding atlas')
            self.atlases.bind("location_asset", slug, variant_id, allow_unpublished=True)
            with self.connect() as db:
                db.execute("UPDATE location_assets SET appearance_mode='material_atlas', "
                           "revision=revision+1,updated_at=? WHERE slug=?",(time.time(),slug))
        else:
            self.atlases.bind("location_asset", slug, variant_id, expected_revision=expected_revision)
        self.export()
        return self.get(slug)

    def publish(self, slug: str, credentials: dict, *, scope: str = 'changed',
                force_model: bool = False) -> dict:
        '''Publish selected resources independently with immutable Model IDs.

        Publishing a changed FBX creates a new Model Asset ID (as in Real
        Estate), never updates the old published version in place. The old ID
        remains active until Roblox confirms success. Atlas publication is
        delegated to the shared Atlas Registry and never changes the FBX.
        '''
        if scope not in ('changed', 'model', 'atlas'):
            raise ValueError('publication scope must be changed, model, or atlas')
        if force_model and scope != 'model':
            raise ValueError('force model publication requires model scope')
        row = self.get(slug)
        if not row:
            raise ValueError(f'unknown location asset: {slug}')
        model = self.root / str(row.get('model_path') or '')
        atlas_binding = self.atlases.binding('location_asset', slug)
        if scope in ('changed', 'model') and not model.is_file():
            raise ValueError('canonical Location Asset FBX is missing')
        if scope == 'atlas' and row['appearanceMode'] == 'material':
            raise ValueError('no atlas to publish for material appearance')
        if scope in ('changed', 'atlas') and appearance.uses_atlas(row['appearanceMode']):
            if atlas_binding is None:
                raise ValueError('independent atlas binding missing')
            texture = self.root / str(row.get('texture_path') or '')
            if not texture.is_file():
                raise ValueError('canonical Location Asset texture is missing')
        api_key = str(credentials.get('apiKey') or '')
        creator_type = str(credentials.get('creatorType') or '')
        creator_id = str(credentials.get('creatorId') or '')
        description = str(credentials.get('description') or 'game1 location asset').strip() or 'game1 location asset'
        asset_name = str(row.get('name_en') or '').strip()
        if asset_name and asset_name.casefold() not in description.casefold():
            description = f'{description} · {asset_name}'

        needs_model = (str(row.get('model_published_sha256') or '') !=
                       str(row.get('model_sha256') or ''))
        if scope in ('changed', 'model') and (needs_model or force_model):
            # NEVER update_model_asset: versioned publication and the M217 audit
            # must retain an immutable chain of previous -> new Model IDs.
            # No embedded textures: the independent Atlas Registry alone publishes Image IDs.
            prepared = {}
            with staged_model(self.root, model, texture_mode="geometry_only",
                              report_receiver=prepared) as publication:
                operation = create_model_asset(
                    publication, display_name=row['name_en'], description=description,
                    creator_type=creator_type, creator_id=creator_id, api_key=api_key)
            result = wait_for_operation(operation, api_key=api_key)
            now = time.time()
            with self.connect() as connection:
                connection.execute('''UPDATE location_assets
                    SET model_asset_id=?,model_published_sha256=?,model_moderation_state=?,
                        updated_at=?,published_at=? WHERE slug=?''',
                    (result.asset_id, row['model_sha256'], result.moderation_state or '', now, now, slug))
                manifest = prepared['locationRigManifest']
                connection.execute('''INSERT INTO location_asset_rig_manifests(
                    asset_slug,model_asset_id,source_sha256,manifest_json,created_at
                ) VALUES(?,?,?,?,?)''',
                    (slug, str(result.asset_id), str(row['model_sha256']),
                     json.dumps(manifest, sort_keys=True, ensure_ascii=False), now))
                connection.execute('''INSERT INTO location_asset_publications(
                    asset_slug,kind,revision,asset_id,operation_path,sha256,moderation_state,published_at
                ) VALUES(?,?,?,?,?,?,?,?)''',
                    (slug, 'model', int(row['revision']), result.asset_id, result.operation_path,
                     row['model_sha256'], result.moderation_state or '', now))

        if scope in ('changed', 'atlas') and appearance.uses_atlas(row['appearanceMode']) and atlas_binding is not None and not atlas_binding['current']:
            self.atlases.ensure_published(atlas_binding['variant_id'], credentials, description)

        self.export()
        return self.get(slug)

    def delete(self, slug: str, *, retain_shared: bool | None = None):
        """Retire the model registration, never the underlying published image.

        Atlas Registry entries and published Image Asset IDs survive.
        """
        normalized = str(slug or "").strip().lower()
        row = self.get(normalized)
        if not row:
            return {'ok': True}
        # Atlas variants have no model owner. Only this consumer is removed.
        with self.connect() as connection:
            raw = dict(connection.execute('SELECT * FROM location_assets WHERE slug=?', (normalized,)).fetchone())
            history = [dict(item) for item in connection.execute(
                'SELECT * FROM location_asset_publications WHERE asset_slug=? ORDER BY id',
                (normalized,))]
        with self.connect() as connection:
            manifests = [dict(item) for item in connection.execute(
                'SELECT * FROM location_asset_rig_manifests WHERE asset_slug=?', (normalized,))]
            lod_resources = [dict(item) for item in connection.execute(
                'SELECT * FROM location_asset_lod_resources WHERE asset_slug=?', (normalized,))]
            collision_history = [dict(item) for item in connection.execute(
                'SELECT * FROM location_asset_collision_blueprints WHERE asset_slug=? ORDER BY revision', (normalized,))]
        archive = self.root / '.control-center' / 'location-assets-retired'
        archive.mkdir(parents=True, exist_ok=True)
        target = archive / (normalized + '_' + datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '.json')
        with target.open('x', encoding='utf-8') as file:
            json.dump({'asset': raw, 'publications': history, 'rigManifests': manifests, 'collisionBlueprints': collision_history, 'lodResources': lod_resources, 'sourceFilesPreserved': True},
                      file, ensure_ascii=False, indent=2)
        with self.connect() as connection:
            freeze_before_identity_change(connection, normalized)
            connection.execute("DELETE FROM location_asset_publications WHERE asset_slug=?", (normalized,))
            connection.execute("DELETE FROM location_asset_mesh_id_inventory WHERE asset_slug=?", (normalized,))
            connection.execute("DELETE FROM location_asset_rig_manifests WHERE asset_slug=?", (normalized,))
            connection.execute("DELETE FROM location_asset_collision_blueprints WHERE asset_slug=?", (normalized,))
            connection.execute("DELETE FROM location_asset_lod_resources WHERE asset_slug=?", (normalized,))
            connection.execute("DELETE FROM location_assets WHERE slug=?", (normalized,))
        self.atlases.unbind('location_asset', normalized)
        self.export()
        return {'ok': True, 'sharedTextureRetained': True,
                'archived': target.relative_to(self.root).as_posix(),
                'sourceFilesPreserved': True}

    def stage_lod1(self, slug: str, source_path: str, expected_revision: int) -> dict:
        return location_lod_resource.stage(self, slug, source_path, expected_revision)

    def publish_lod1(self, slug: str, expected_revision: int, credentials: dict) -> dict:
        return location_lod_resource.publish(self, slug, expected_revision, credentials)

    def reuse_lod1(self, slug: str, source: dict, expected_revision: int) -> dict:
        return location_lod_resource.reuse(self, slug, source, expected_revision)

    def lod1_history(self, slug: str) -> list[dict]:
        return location_lod_resource.history(self, slug)

    def publications(self, slug: str) -> list[dict]:
        with self.connect() as connection:
            rows = connection.execute(
                "SELECT * FROM location_asset_publications WHERE asset_slug=? ORDER BY id DESC",
                (str(slug or "").strip().lower(),),
            ).fetchall()
        return [dict(row) for row in rows]

    def rig_manifest(self, slug: str, model_asset_id: str) -> dict | None:
        """Immutable Blender-verified v2 manifest, or None for a legacy model."""
        with self.connect() as db:
            row = db.execute('SELECT manifest_json FROM location_asset_rig_manifests '
                             'WHERE asset_slug=? AND model_asset_id=?',
                             (slug, str(model_asset_id))).fetchone()
        return json.loads(row['manifest_json']) if row else None

    def model_publication_ids(self, slug: str) -> list[str]:
        """The immutable published Model Asset IDs; never infer MeshPart IDs from them."""
        if not SLUG_RE.fullmatch(slug):
            raise ValueError('invalid Location Asset slug')
        with self.connect() as db:
            rows = db.execute("SELECT asset_id FROM location_asset_publications "
                              "WHERE asset_slug=? AND kind='model' ORDER BY id DESC", (slug,)).fetchall()
        ids = list(dict.fromkeys(str(row['asset_id']) for row in rows))
        current = self.get(slug)
        if current and current.get('model_asset_id'):
            value = str(current['model_asset_id'])
            if value not in ids:
                ids.insert(0, value)
        return ids[:48]

    def record_mesh_id_inventory(self, slug: str, records: list[dict]) -> None:
        """Cache Studio-observed MeshPart IDs per immutable published Model version."""
        if not SLUG_RE.fullmatch(slug) or not isinstance(records, list) or len(records) > 48:
            raise ValueError('invalid MeshPart inventory')
        import re as _re
        observed = set()
        prepared = []
        for record in records:
            model_id = str(record.get('modelAssetId') or '')
            if not _re.fullmatch(r'[1-9][0-9]{0,19}', model_id) or model_id in observed:
                raise ValueError('invalid/duplicate published Model ID')
            observed.add(model_id)
            meshes = record.get('meshes')
            if not isinstance(meshes, list) or len(meshes) > 4096:
                raise ValueError('invalid MeshPart inventory size')
            mesh_ids = set()
            for item in meshes:
                mesh_id = str(item.get('meshId') or '')
                count = item.get('count')
                if (not _re.fullmatch(r'[1-9][0-9]{0,19}', mesh_id)
                        or mesh_id in mesh_ids or type(count) is not int or not 1 <= count <= 4096):
                    raise ValueError('invalid MeshPart ID or count')
                mesh_ids.add(mesh_id)
                names = item.get('visualNames', [])
                if (not isinstance(names,list) or len(names)>4096 or
                    any(not isinstance(name,str) or not 1 <= len(name) <= 128 for name in names) or
                    len(set(names)) != len(names)):
                    raise ValueError('invalid published visual MeshPart names')
            prepared.append((slug, model_id, json.dumps(meshes, separators=(',', ':')), time.time()))
        with self.connect() as db:
            db.executemany("INSERT INTO location_asset_mesh_id_inventory"
                           "(asset_slug,model_asset_id,meshes_json,observed_at) VALUES(?,?,?,?) "
                           "ON CONFLICT(asset_slug,model_asset_id) DO UPDATE SET "
                           "meshes_json=excluded.meshes_json,observed_at=excluded.observed_at", prepared)

    def mesh_id_inventory(self, slug: str) -> list[dict]:
        if not SLUG_RE.fullmatch(slug):
            raise ValueError('invalid Location Asset slug')
        with self.connect() as db:
            records = db.execute('SELECT model_asset_id,meshes_json FROM location_asset_mesh_id_inventory '
                                 'WHERE asset_slug=? ORDER BY observed_at DESC LIMIT 48', (slug,)).fetchall()
        return [{'modelAssetId': str(row['model_asset_id']), 'meshes': json.loads(row['meshes_json'])}
                for row in records]

    def model_history_inventory(self, slug: str) -> list[dict]:
        """Bounded immutable Model history with its exact per-version rig manifest.

        Mesh IDs are a Studio-observed cache.  The rig manifest is publication
        evidence and must stay paired with the Model Asset ID that produced it;
        using the current manifest to interpret an older importer RootPart can
        reject a legitimate skeleton revision or authorize the wrong layout.
        """
        cached = {row['modelAssetId']: row for row in self.mesh_id_inventory(slug)}
        return [
            {
                'modelAssetId': model_id,
                'meshes': cached.get(model_id, {}).get('meshes', []),
                'rigManifest': self.rig_manifest(slug, model_id),
            }
            for model_id in self.model_publication_ids(slug)
        ]

    def snapshot(self) -> dict:
        items = self.list()
        with self.connect() as db:
            aliases = {row['old_slug']: row['current_slug'] for row in db.execute(
                'SELECT old_slug,current_slug FROM location_asset_slug_aliases ORDER BY old_slug')}
        # Studio ownership must understand retained identities after a rename.
        # Keep the top-level map for runtime compatibility and also attach the
        # bounded reverse list to each authoring row consumed by DecoManager.
        by_current: dict[str, list[str]] = {}
        for old_slug, current_slug in aliases.items():
            by_current.setdefault(current_slug, []).append(old_slug)
        for item in items:
            item['aliases'] = sorted(by_current.get(item['slug'], []))
        return {
            "schemaVersion": SCHEMA_VERSION,
            "project": PROJECT,
            "options": self.options(),
            "aliases": aliases,
            "atlases": self.atlases.catalog(),
            "items": items,
            "summary": {
                "registered": len(items),
                "published": sum(1 for item in items if item["status"] == "PUBLISHED"),
                "changed": sum(1 for item in items if item["status"] == "UPDATE_AVAILABLE"),
            },
        }

    @staticmethod
    def _lua_string(value: str) -> str:
        return json.dumps(str(value), ensure_ascii=False)

    @staticmethod
    def _lua_value(value) -> str:
        if isinstance(value, dict):
            return 'table.freeze({' + ','.join('['+json.dumps(str(k))+']=' +
                LocationAssetStore._lua_value(v) for k,v in sorted(value.items())) + '})'
        if type(value) is bool:
            return 'true' if value else 'false'
        if value is None:
            return 'nil'
        return json.dumps(value, ensure_ascii=False)

    def export(self):
        snapshot = self.snapshot()
        manifest_path = self.root / "assets/manifests/location-assets.json"
        manifest_path.parent.mkdir(parents=True, exist_ok=True)
        atomic_text(manifest_path, json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n")

        registry_path = self.root / "src/shared/world/LocationAssetRegistry.luau"
        registry_path.parent.mkdir(parents=True, exist_ok=True)
        lines = [
            "-- generated. do not edit by hand.",
            "return table.freeze({",
            f"\tschemaVersion = {SCHEMA_VERSION},",
            '\tproject = "game1",',
            "\tassets = table.freeze({",
        ]
        for row in snapshot["items"]:
            lines.extend([
                f"\t\t[{self._lua_string(row['slug'])}] = table.freeze({{",
                f"\t\t\tslug = {self._lua_string(row['slug'])},",
                f"\t\t\tname = {self._lua_string(row['name_en'])},",
                f"\t\t\tcategory = {self._lua_string(row['category'])},",
                f"\t\t\tsurfaceMaterial = {self._lua_string(row.get('surfaceMaterial') or 'default')},",
                f"\t\t\tappearanceMode = {self._lua_string(row.get('appearanceMode') or 'atlas')},",
                f"\t\t\tvisualMaterial = {self._lua_string(row.get('visualMaterial') or 'SmoothPlastic')},",
                f"\t\t\tvisualColor = {self._lua_string(row.get('visualColor') or '#FFFFFF')},",
                f"\t\t\talphaEnabled = {str(bool(row.get('alphaEnabled'))).lower()},",
                f"\t\t\trobloxMaterial = {self._lua_string(row.get('visualMaterial') if appearance.uses_material(row.get('appearanceMode')) else '')},",
                f"\t\t\tsoundFamily = {self._lua_string(row['materialDefinition']['soundFamily'])},",
                f"\t\t\tstatus = {self._lua_string(row['status'])},",
                f"\t\t\tmodelAssetId = {self._lua_string(row.get('model_asset_id') or '')},",
                f"\t\t\tlod1ModelAssetId = {self._lua_string(row['lod1'].get('modelAssetId') or '') if row['lod1']['status'] == 'PUBLISHED' else self._lua_string('')},",
                f"\t\t\tlod1Status = {self._lua_string(row['lod1']['status'])},",
                f"\t\t\ttextureAssetId = {self._lua_string(row.get('texture_asset_id') or '')},",
                ("\t\t\ttextureUsesAlpha = " + (
                    "nil" if row.get('textureUsesAlpha') is None else
                    str(row['textureUsesAlpha']).lower()) + ","),
                f"\t\t\tatlasVariantId = {int(row.get('atlasVariantId') or 0)},",
                f"\t\t\tbindingRevision = {int(row.get('bindingRevision') or 0)},",
                f"\t\t\tdestructible = {str(bool(row.get('destructible'))).lower()},",
                f"\t\t\tmeshOptions = {self._lua_value(row.get('meshOptions') or {})},",
                "\t\t}),",
            ])
        lines.extend(["\t}),", "\taliases = table.freeze({"])
        for old_slug, new_slug in sorted(snapshot.get('aliases', {}).items()):
            lines.append(f"\t\t[{self._lua_string(old_slug)}] = {self._lua_string(new_slug)},")
        lines.extend(["\t}),", "})", ""])
        atomic_text(registry_path, "\n".join(lines))
