"""SQLite setup and startup migration of Location Asset publication history."""
from datetime import datetime, timezone
from pathlib import Path

from sqlite_connection import connect as connect_sqlite


def ensure_schema(connect, runtime: Path) -> None:
    with connect() as connection:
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
            target_dir = runtime / 'backups'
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
            backup_dir = runtime / 'backups'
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
            backup_dir = runtime / 'backups'
            backup_dir.mkdir(parents=True, exist_ok=True)
            path = backup_dir / ('location_surface_material_m249_' +
                datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '.sqlite')
            with connect_sqlite(path) as saved:
                connection.backup(saved)
            connection.execute("ALTER TABLE location_assets ADD COLUMN surface_material TEXT NOT NULL DEFAULT 'default'")
        if 'alpha_enabled' not in columns:
            # M250 additive migration: no change to current Place; the
            # next explicit Sync applies opaque mode. Back up SQLite first.
            backup_dir = runtime / 'backups'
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
            backup_dir = runtime / 'backups'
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

def index_legacy_texture_publications(connect, atlases) -> None:
    # Import history into the shared registry without renaming files or
    # changing any published Roblox identity. Conflicts remain pending.
    with connect() as connection:
        columns = {r[1] for r in connection.execute('PRAGMA table_info(location_assets)')}
        if not {'texture_sha256','texture_asset_id','texture_published_sha256'} <= columns:
            return
        rows = connection.execute("""SELECT slug,texture_sha256,texture_asset_id
            FROM location_assets WHERE texture_sha256=texture_published_sha256
            AND texture_asset_id IS NOT NULL""").fetchall()
    atlases.import_legacy_publications('location_asset', [
        {'id':r['slug'],'sha256':r['texture_sha256'],'imageId':r['texture_asset_id']}
        for r in rows])
