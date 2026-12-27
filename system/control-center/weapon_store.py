from __future__ import annotations

from services.projection_io import atomic_text
from services.rarity_contract import LEGACY_WEAPON, WEAPON_RARITIES as RARITIES

from model_publication_service import staged_model

from contextlib import contextmanager
from pathlib import Path
import hashlib
import json
import math
import re
import shutil
import sqlite3
import time

from opencloud_assets import (
    create_image_asset,
    create_model_asset,
    update_image_asset,
    update_model_asset,
    wait_for_operation,
)

SCHEMA_VERSION = 3
PROJECT = "game1"
ACTIVE_KEY = "active_weapon_slug"
WEAPON_TYPES = ("dagger", "sword", "bigsword", "bow", "dualswords", "axe")
MODEL_TYPES = (*WEAPON_TYPES, "fishing_rod")
ATTACK_LOCOMOTION_MODES = ("Run", "Walk")
ATTACK_MOVEMENT_DEFAULTS = {
    "dagger": {"animationSet": "1hs", "locomotionMode": "Run", "runSpeedMultiplier": 1.0},
    "sword": {"animationSet": "1hs", "locomotionMode": "Run", "runSpeedMultiplier": 1.0},
    "axe": {"animationSet": "1hs", "locomotionMode": "Run", "runSpeedMultiplier": 1.0},
    "bigsword": {"animationSet": "2hs", "locomotionMode": "Walk", "runSpeedMultiplier": 0.75},
    "bow": {"animationSet": "bow", "locomotionMode": "Walk", "runSpeedMultiplier": 0.75},
    "dualswords": {"animationSet": "dualswords", "locomotionMode": "Run", "runSpeedMultiplier": 1.0},
}
TEXTURE_EXTENSIONS = {".png", ".jpg", ".jpeg", ".webp"}
STAT_KEYS = ("Damage", "AttackSpeed")
MELEE_ARC_DEFAULT = 108.0
MELEE_ARC_MIN = 1.0
MELEE_ARC_MAX = 360.0
ATTACK_RADIUS_DEFAULT = 10.0
ATTACK_RADIUS_MIN = 1.0
ATTACK_RADIUS_MAX = 420.0
ATTACK_RADIUS_STEP = 0.5
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9_]{0,63}$")


def slugify_english(value: str) -> str:
    text = str(value or "").strip().lower()
    text = re.sub(r"[^a-z0-9]+", "_", text).strip("_")
    text = re.sub(r"_+", "_", text)
    if not text:
        raise ValueError("english name must contain latin letters or digits so a slug can be generated")
    if len(text) > 64:
        text = text[:64].rstrip("_")
    if not SLUG_RE.fullmatch(text):
        raise ValueError("generated weapon slug is invalid")
    return text


def _safe_texture_slot(path: Path) -> str:
    value = re.sub(r"[^a-z0-9]+", "_", path.stem.lower()).strip("_")
    return (value or "texture")[:64]


class WeaponStore:
    def __init__(self, root: Path, *, atlases=None):
        self.root = root.resolve()
        self.runtime = self.root / ".control-center"
        self.runtime.mkdir(parents=True, exist_ok=True)
        self.db = self.runtime / "game1.db"
        self.atlases = atlases
        self._init()
        self.export()

    @contextmanager
    def connect(self):
        """Keep the transaction contract while releasing the SQLite file handle.

        sqlite3.Connection.__exit__ commits/rolls back but does not close the
        connection.  On Windows that leaks a lock on temporary/authoring DBs.
        """
        connection = sqlite3.connect(self.db)
        try:
            connection.row_factory = sqlite3.Row
            with connection:
                yield connection
        finally:
            connection.close()

    def _init(self):
        with self.connect() as connection:
            connection.execute(
                """CREATE TABLE IF NOT EXISTS weapons(
                    slug TEXT PRIMARY KEY,
                    name_en TEXT NOT NULL,
                    name_ru TEXT NOT NULL DEFAULT '',
                    weapon_type TEXT NOT NULL,
                    rarity TEXT NOT NULL,
                    attack_radius_studs REAL NOT NULL DEFAULT 7,
                    melee_arc_angle_degrees REAL NOT NULL DEFAULT 108,
                    model_source_path TEXT NOT NULL DEFAULT '',
                    model_prepared_path TEXT NOT NULL DEFAULT '',
                    model_sha256 TEXT NOT NULL DEFAULT '',
                    model_asset_id TEXT,
                    model_published_sha256 TEXT NOT NULL DEFAULT '',
                    moderation_state TEXT NOT NULL DEFAULT '',
                    revision INTEGER NOT NULL DEFAULT 1,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    published_at REAL
                )"""
            )
            connection.execute(
                """CREATE TABLE IF NOT EXISTS weapon_textures(
                    id TEXT PRIMARY KEY,
                    weapon_slug TEXT NOT NULL,
                    slot TEXT NOT NULL,
                    source_path TEXT NOT NULL,
                    prepared_path TEXT NOT NULL,
                    sha256 TEXT NOT NULL,
                    asset_id TEXT,
                    published_sha256 TEXT NOT NULL DEFAULT '',
                    moderation_state TEXT NOT NULL DEFAULT '',
                    revision INTEGER NOT NULL DEFAULT 1,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    published_at REAL,
                    UNIQUE(weapon_slug, slot)
                )"""
            )
            connection.execute(
                """CREATE TABLE IF NOT EXISTS weapon_stat_modifiers(
                    weapon_slug TEXT NOT NULL,
                    stat_key TEXT NOT NULL,
                    delta REAL NOT NULL DEFAULT 0,
                    PRIMARY KEY(weapon_slug, stat_key)
                )"""
            )
            connection.execute(
                """CREATE TABLE IF NOT EXISTS weapon_publications(
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    weapon_slug TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    slot TEXT NOT NULL DEFAULT '',
                    weapon_revision INTEGER NOT NULL,
                    asset_id TEXT NOT NULL,
                    operation_path TEXT NOT NULL,
                    sha256 TEXT NOT NULL,
                    moderation_state TEXT,
                    published_at REAL NOT NULL
                )"""
            )
            connection.execute(
                """CREATE TABLE IF NOT EXISTS project_settings(
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL DEFAULT ''
                )"""
            )
            connection.execute(
                """CREATE TABLE IF NOT EXISTS weapon_attack_movement(
                    weapon_type TEXT PRIMARY KEY,
                    animation_set TEXT NOT NULL DEFAULT '',
                    locomotion_mode TEXT NOT NULL DEFAULT 'Run',
                    run_speed_multiplier REAL NOT NULL DEFAULT 1
                )"""
            )
            # Canonical gameplay weapon types replace the old animation-set labels.
            # Keep canonical asset paths untouched; _storage_type() preserves the
            # already-synced legacy ServerStorage location until the model is re-synced.
            connection.execute("UPDATE weapons SET weapon_type='sword' WHERE lower(weapon_type)='1hs'")
            connection.execute("UPDATE weapons SET weapon_type='bigsword' WHERE lower(weapon_type)='2hs'")
            # One semantic rename of persisted metadata; asset/model, revision and publication rows are untouched.
            connection.executemany("UPDATE weapons SET rarity=? WHERE rarity=?",
                                   ((new, old) for old, new in LEGACY_WEAPON.items()))
            unknown = connection.execute(
                "SELECT slug FROM weapons WHERE rarity NOT IN (" + ",".join("?" for _ in RARITIES) + ") LIMIT 1",
                RARITIES,
            ).fetchone()
            if unknown:
                raise ValueError(f"Unknown stored weapon rarity: {unknown['slug']}")
            # M806: classify the existing asset once; retain all publication/source history.
            if not connection.execute("SELECT 1 FROM project_settings WHERE key='m806_axe_migrated'").fetchone():
                connection.execute("UPDATE weapons SET weapon_type='axe' WHERE slug='newbie_axe' AND weapon_type='sword'")
                connection.execute("INSERT INTO project_settings(key,value) VALUES('m806_axe_migrated','1')")
            for weapon_type, defaults in ATTACK_MOVEMENT_DEFAULTS.items():
                connection.execute(
                    """INSERT OR IGNORE INTO weapon_attack_movement(
                        weapon_type,animation_set,locomotion_mode,run_speed_multiplier
                    ) VALUES(?,?,?,?)""",
                    (
                        weapon_type,
                        defaults["animationSet"],
                        defaults["locomotionMode"],
                        defaults["runSpeedMultiplier"],
                    ),
                )
            columns = {str(row[1]) for row in connection.execute("PRAGMA table_info(weapons)")}
            if "attack_radius_studs" not in columns:
                connection.execute(
                    "ALTER TABLE weapons ADD COLUMN attack_radius_studs REAL NOT NULL DEFAULT 7"
                )
            if "melee_arc_angle_degrees" not in columns:
                connection.execute("ALTER TABLE weapons ADD COLUMN melee_arc_angle_degrees REAL NOT NULL DEFAULT 108")
            connection.execute("DELETE FROM project_settings WHERE key='test_loadout_weapon'")

    @staticmethod
    def _sha256(path: Path) -> str:
        digest = hashlib.sha256()
        with path.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
        return digest.hexdigest()

    def options(self):
        return {
            "weaponTypes": list(WEAPON_TYPES),
            "modelTypes": list(MODEL_TYPES),
            "rarities": list(RARITIES),
            "statKeys": list(STAT_KEYS),
            "attackRadius": {
                "default": ATTACK_RADIUS_DEFAULT,
                "min": ATTACK_RADIUS_MIN,
                "max": ATTACK_RADIUS_MAX,
                "step": ATTACK_RADIUS_STEP,
            },
            "meleeArcAngle": {"default": MELEE_ARC_DEFAULT, "min": MELEE_ARC_MIN, "max": MELEE_ARC_MAX, "step": 1},
            "attackLocomotionModes": list(ATTACK_LOCOMOTION_MODES),
        }

    def attack_movement(self) -> list[dict]:
        with self.connect() as connection:
            rows = {
                str(row["weapon_type"]): dict(row)
                for row in connection.execute(
                    "SELECT * FROM weapon_attack_movement ORDER BY weapon_type"
                ).fetchall()
            }
        result = []
        for weapon_type in WEAPON_TYPES:
            defaults = ATTACK_MOVEMENT_DEFAULTS[weapon_type]
            row = rows.get(weapon_type) or {}
            mode = str(row.get("locomotion_mode") or defaults["locomotionMode"])
            if mode not in ATTACK_LOCOMOTION_MODES:
                mode = defaults["locomotionMode"]
            raw_multiplier = row.get("run_speed_multiplier")
            multiplier = float(defaults["runSpeedMultiplier"] if raw_multiplier is None else raw_multiplier)
            result.append({
                "weaponType": weapon_type,
                "animationSet": str(row.get("animation_set") or defaults["animationSet"]),
                "locomotionMode": mode,
                "runSpeedMultiplier": multiplier,
                "runSpeedPercent": multiplier * 100,
            })
        return result

    def update_attack_movement(self, payload: dict) -> dict:
        weapon_type = str(payload.get("weaponType") or "").strip().lower()
        if weapon_type not in WEAPON_TYPES:
            raise ValueError("unknown weapon type")
        animation_set = str(payload.get("animationSet") or "").strip().lower()
        if not animation_set:
            raise ValueError("animation set is required")
        locomotion_mode = str(payload.get("locomotionMode") or "").strip().title()
        if locomotion_mode not in ATTACK_LOCOMOTION_MODES:
            raise ValueError("attack locomotion mode must be Run or Walk")
        try:
            multiplier = float(payload.get("runSpeedMultiplier"))
        except (TypeError, ValueError):
            raise ValueError("attack movement multiplier must be a number")
        if not (0.0 <= multiplier <= 2.0):
            raise ValueError("attack movement multiplier must be between 0 and 2")
        with self.connect() as connection:
            connection.execute(
                """INSERT OR REPLACE INTO weapon_attack_movement(
                    weapon_type,animation_set,locomotion_mode,run_speed_multiplier
                ) VALUES(?,?,?,?)""",
                (weapon_type, animation_set, locomotion_mode, multiplier),
            )
        self.export()
        return self.snapshot()

    def active_slug(self) -> str | None:
        with self.connect() as connection:
            row = connection.execute("SELECT value FROM project_settings WHERE key=?", (ACTIVE_KEY,)).fetchone()
        value = str(row["value"] if row else "").strip()
        return value or None

    def set_active(self, slug: str):
        slug = str(slug or "").strip().lower()
        row = self.get(slug)
        if not row:
            raise ValueError(f"unknown weapon: {slug}")
        if not str(row.get("model_asset_id") or "").isdigit():
            raise ValueError("publish the weapon model before setting it as the startup weapon")
        with self.connect() as connection:
            connection.execute("INSERT OR REPLACE INTO project_settings(key,value) VALUES(?,?)", (ACTIVE_KEY, slug))
        self.export()
        return self.snapshot()

    def clear_active(self):
        with self.connect() as connection:
            connection.execute("DELETE FROM project_settings WHERE key=?", (ACTIVE_KEY,))
        self.export()
        return self.snapshot()

    def _modifiers(self, connection, slug: str) -> dict[str, float]:
        rows = connection.execute(
            "SELECT stat_key,delta FROM weapon_stat_modifiers WHERE weapon_slug=? ORDER BY stat_key", (slug,)
        ).fetchall()
        result = {}
        for row in rows:
            value = float(row["delta"])
            if value.is_integer():
                value = int(value)
            result[str(row["stat_key"])] = value
        return result

    def _textures(self, connection, slug: str) -> list[dict]:
        return [dict(row) for row in connection.execute(
            "SELECT * FROM weapon_textures WHERE weapon_slug=? ORDER BY slot", (slug,)
        )]

    def _status(self, row: dict, textures: list[dict]) -> str:
        if not str(row.get("model_source_path") or ""):
            return "INCOMPLETE"
        model_asset = str(row.get("model_asset_id") or "")
        model_current = bool(model_asset and str(row.get("model_published_sha256") or "") == str(row.get("model_sha256") or ""))
        textures_current = all(
            str(item.get("asset_id") or "")
            and str(item.get("published_sha256") or "") == str(item.get("sha256") or "")
            for item in textures
        )
        if model_current and textures_current:
            return "PUBLISHED"
        any_published = bool(model_asset or any(str(item.get("asset_id") or "") for item in textures))
        return "UPDATE_AVAILABLE" if any_published else "LOCAL_ONLY"

    @staticmethod
    def _storage_type(row: dict) -> str:
        # Existing Studio templates may still live under weapons.1hs / weapons.2hs.
        # Preserve that physical location until an explicit model re-register/sync
        # creates the canonical sword/bigsword folder.
        source_path = str(row.get("model_source_path") or "").replace("\\", "/")
        parts = source_path.split("/")
        if len(parts) >= 4 and parts[0:3] == ["assets", "source", "weapons"]:
            folder = parts[3].lower()
            if folder in (*MODEL_TYPES, "1hs", "2hs"):
                return folder
        return str(row.get("weapon_type") or "").strip().lower()

    def atlas_binding(self, slug: str):
        if self.atlases is None:
            return None
        binding = self.atlases.binding('weapon', slug)
        if binding:
            binding['id'] = binding['variant_id']  # UI variant row identity from shared Registry
        return binding

    def select_atlas(self, slug: str, variant_id: int, expected_revision: int):
        if not self.get(slug):
            raise ValueError('unknown weapon for atlas selection')
        if self.atlases is None:
            raise ValueError('shared atlas registry is unavailable')
        self.atlases.bind('weapon', slug, variant_id, expected_revision=expected_revision)
        self.export()  # generated Registry reflects chosen published variant; no Cloud or Studio calls
        return self.get(slug)

    def clear_atlas(self, slug: str):
        if not self.get(slug):
            raise ValueError('unknown weapon')
        self.atlases.unbind('weapon', slug)
        self.export()
        return self.get(slug)

    def _decorate(self, connection, row) -> dict:
        result = dict(row)
        result["textures"] = self._textures(connection, result["slug"])
        result["atlas_binding"] = self.atlas_binding(result["slug"])
        result["atlas_variants"] = self.atlases.attached_variants("weapon", result["slug"]) if self.atlases else []
        result["stat_modifiers"] = self._modifiers(connection, result["slug"])
        # A published shared atlas is selected independently of local texture revisions.
        source_textures = [] if result["atlas_binding"] else result["textures"]
        result["status"] = self._status(result, source_textures)
        if result["atlas_binding"] and not result["atlas_binding"]["current"]:
            # Never claim a retired/outdated shared image is ready for Studio Sync.
            result["status"] = "UPDATE_AVAILABLE" if result.get("model_asset_id") else "LOCAL_ONLY"
        result["storage_type"] = self._storage_type(result)
        result["server_storage_path"] = (
            f"ServerStorage.weapons.{result['storage_type']}.{result['slug']}.model.{result['slug']}"
        )
        return result

    def list(self) -> list[dict]:
        with self.connect() as connection:
            order = 'CASE rarity ' + ' '.join(f'WHEN ? THEN {rank}' for rank in range(len(RARITIES))) + ' ELSE 100 END'
            rows = connection.execute(f"SELECT * FROM weapons ORDER BY weapon_type,{order},name_en,slug", RARITIES).fetchall()
            return [self._decorate(connection, row) for row in rows]

    def get(self, slug: str) -> dict | None:
        with self.connect() as connection:
            row = connection.execute("SELECT * FROM weapons WHERE slug=?", (str(slug or "").strip().lower(),)).fetchone()
            return self._decorate(connection, row) if row else None

    def _validate_identity(self, payload: dict, old: dict | None = None) -> tuple[str, str, str, str, str]:
        name_en = str(payload.get("nameEn", old.get("name_en") if old else "") or "").strip()
        name_ru = str(payload.get("nameRu", old.get("name_ru") if old else "") or "").strip()
        if not name_en:
            raise ValueError("english weapon name is required")
        slug = str(payload.get("slug") or (old.get("slug") if old else "") or "").strip().lower()
        if not slug:
            slug = slugify_english(name_en)
        if not SLUG_RE.fullmatch(slug):
            raise ValueError("weapon slug must be lowercase snake_case")
        weapon_type = str(payload.get("weaponType", old.get("weapon_type") if old else "") or "").strip().lower()
        rarity = str(payload.get("rarity", old.get("rarity") if old else "common") or "").strip().lower()
        if weapon_type not in MODEL_TYPES:
            raise ValueError("model type must be one of: " + ", ".join(MODEL_TYPES))
        if rarity not in RARITIES:
            raise ValueError("rarity must be one of: " + ", ".join(RARITIES))
        return slug, name_en, name_ru, weapon_type, rarity

    def _archive_existing(self, path: Path, slug: str, revision: int):
        if not path.is_file():
            return
        relative = path.resolve().relative_to(self.root)
        tail = relative.parts[-2:]
        destination = self.root / "assets/reimported/weapons" / slug / f"r{revision:04d}" / Path(*tail)
        destination.parent.mkdir(parents=True, exist_ok=True)
        if not destination.exists():
            shutil.copy2(path, destination)

    def register(self, payload: dict) -> dict:
        incoming_slug = str(payload.get("slug") or "").strip().lower()
        old = self.get(incoming_slug) if incoming_slug else None
        slug, name_en, name_ru, weapon_type, rarity = self._validate_identity(payload, old)
        attack_radius_raw = payload.get("attackRadiusStuds", old.get("attack_radius_studs") if old else ATTACK_RADIUS_DEFAULT)
        try:
            attack_radius_studs = float(attack_radius_raw)
        except (TypeError, ValueError):
            raise ValueError("attack radius must be a number in Roblox studs")
        if not (ATTACK_RADIUS_MIN <= attack_radius_studs <= ATTACK_RADIUS_MAX):
            raise ValueError(
                f"attack radius must be between {ATTACK_RADIUS_MIN:g} and {ATTACK_RADIUS_MAX:g} studs"
            )
        attack_radius_studs = round(attack_radius_studs, 2)
        arc_raw = payload.get("meleeArcAngleDegrees", old.get("melee_arc_angle_degrees") if old else MELEE_ARC_DEFAULT)
        try:
            melee_arc_angle = float(arc_raw)
        except (TypeError, ValueError):
            raise ValueError("melee arc angle must be a number in degrees")
        if not math.isfinite(melee_arc_angle) or not (MELEE_ARC_MIN <= melee_arc_angle <= MELEE_ARC_MAX):
            raise ValueError("melee arc angle must be between 1 and 360 degrees")
        melee_arc_angle = round(melee_arc_angle, 2)
        if not old:
            old = self.get(slug)
        model_source = str(payload.get("modelSourcePath") or "").strip()
        texture_paths = [str(value).strip() for value in (payload.get("texturePaths") or []) if str(value).strip()]
        if not old and not model_source:
            raise ValueError("choose a weapon FBX before registration")

        now = time.time()
        revision = int(old.get("revision") or 0) + 1 if old else 1
        model_source_path = str(old.get("model_source_path") or "") if old else ""
        model_prepared_path = str(old.get("model_prepared_path") or "") if old else ""
        model_sha256 = str(old.get("model_sha256") or "") if old else ""

        if model_source:
            source = Path(model_source).expanduser().resolve()
            if not source.is_file() or source.suffix.lower() != ".fbx":
                raise ValueError("weapon model must be an FBX file")
            source_target = self.root / "assets/source/weapons" / weapon_type / slug / "model" / f"{slug}.fbx"
            source_target.parent.mkdir(parents=True, exist_ok=True)
            if old:
                self._archive_existing(source_target, slug, int(old.get("revision") or 1))
            shutil.copy2(source, source_target)
            canonical_path = source_target.relative_to(self.root).as_posix()
            model_source_path = canonical_path
            model_prepared_path = canonical_path
            model_sha256 = self._sha256(source_target)

        with self.connect() as connection:
            connection.execute(
                """INSERT OR REPLACE INTO weapons(
                    slug,name_en,name_ru,weapon_type,rarity,attack_radius_studs,melee_arc_angle_degrees,model_source_path,model_prepared_path,model_sha256,
                    model_asset_id,model_published_sha256,moderation_state,revision,created_at,updated_at,published_at
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                (
                    slug, name_en, name_ru, weapon_type, rarity, attack_radius_studs, melee_arc_angle, model_source_path, model_prepared_path, model_sha256,
                    old.get("model_asset_id") if old else None,
                    str(old.get("model_published_sha256") or "") if old else "",
                    str(old.get("moderation_state") or "") if old else "",
                    revision,
                    old.get("created_at") if old else now,
                    now,
                    old.get("published_at") if old else None,
                ),
            )

            modifiers = payload.get("statModifiers") or {}
            for key in STAT_KEYS:
                if key in modifiers or not old:
                    delta = float(modifiers.get(key) or 0)
                    connection.execute(
                        "INSERT OR REPLACE INTO weapon_stat_modifiers(weapon_slug,stat_key,delta) VALUES(?,?,?)",
                        (slug, key, delta),
                    )

            for raw in texture_paths:
                source = Path(raw).expanduser().resolve()
                if not source.is_file() or source.suffix.lower() not in TEXTURE_EXTENSIONS:
                    raise ValueError(f"weapon texture must be png/jpg/jpeg/webp: {source.name}")
                slot = _safe_texture_slot(source)
                texture_id = f"{slug}__{slot}"
                previous = connection.execute("SELECT * FROM weapon_textures WHERE id=?", (texture_id,)).fetchone()
                canonical_name = f"{slot}{source.suffix.lower()}"
                source_target = self.root / "assets/source/weapons" / weapon_type / slug / "textures" / canonical_name
                source_target.parent.mkdir(parents=True, exist_ok=True)
                if previous:
                    self._archive_existing(source_target, slug, int(previous["revision"] or 1))
                shutil.copy2(source, source_target)
                digest = self._sha256(source_target)
                texture_revision = int(previous["revision"] or 0) + 1 if previous else 1
                connection.execute(
                    """INSERT OR REPLACE INTO weapon_textures(
                        id,weapon_slug,slot,source_path,prepared_path,sha256,asset_id,published_sha256,
                        moderation_state,revision,created_at,updated_at,published_at
                    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                    (
                        texture_id, slug, slot,
                        source_target.relative_to(self.root).as_posix(),
                        source_target.relative_to(self.root).as_posix(),
                        digest,
                        previous["asset_id"] if previous else None,
                        str(previous["published_sha256"] or "") if previous else "",
                        str(previous["moderation_state"] or "") if previous else "",
                        texture_revision,
                        previous["created_at"] if previous else now,
                        now,
                        previous["published_at"] if previous else None,
                    ),
                )

        self.export()
        return self.get(slug)

    def publish(self, slug: str, credentials: dict, *, include_legacy_textures: bool = True) -> dict:
        row = self.get(slug)
        if not row:
            raise ValueError(f"unknown weapon: {slug}")
        model = self.root / str(row.get("model_prepared_path") or row.get("model_source_path") or "")
        if not model.is_file():
            raise ValueError("canonical weapon FBX is missing")
        api_key = str(credentials.get("apiKey") or "")
        creator_type = str(credentials.get("creatorType") or "")
        creator_id = str(credentials.get("creatorId") or "")
        description = str(credentials.get("description") or "game1 weapon").strip()

        # Location Assets contract: do not publish an unchanged model revision.
        if not row.get('model_asset_id') or row.get('model_sha256') != row.get('model_published_sha256'):
            current_asset_id = str(row.get("model_asset_id") or "").strip()
            with staged_model(self.root, model) as publication:
                if current_asset_id:
                    operation = update_model_asset(
                        publication, asset_id=current_asset_id, display_name=row["name_en"], description=description,
                        creator_type=creator_type, creator_id=creator_id, api_key=api_key,
                    )
                else:
                    operation = create_model_asset(
                        publication, display_name=row["name_en"], description=description,
                        creator_type=creator_type, creator_id=creator_id, api_key=api_key,
                    )
            result = wait_for_operation(operation, api_key=api_key)
            now = time.time()
            with self.connect() as connection:
                connection.execute(
                    """UPDATE weapons SET model_asset_id=?,model_published_sha256=?,moderation_state=?,published_at=?,updated_at=?
                       WHERE slug=?""",
                    (result.asset_id, row["model_sha256"], result.moderation_state or "", now, now, slug),
                )
                connection.execute(
                    """INSERT INTO weapon_publications(
                        weapon_slug,kind,slot,weapon_revision,asset_id,operation_path,sha256,moderation_state,published_at
                    ) VALUES(?,?,?,?,?,?,?,?,?)""",
                    (slug, "model", "", int(row["revision"]), result.asset_id, result.operation_path,
                     row["model_sha256"], result.moderation_state or "", now),
                )

        row = self.get(slug)
        # Shared AtlasRegistry owns publication and variants. Never re-upload
        # a bound shared atlas from Weapons -> Publish.
        for texture in ([] if row.get("atlas_binding") or not include_legacy_textures else row.get("textures") or []):
            if str(texture.get("asset_id") or "") and str(texture.get("published_sha256") or "") == str(texture.get("sha256") or ""):
                continue
            file_path = self.root / str(texture.get("prepared_path") or texture.get("source_path") or "")
            texture_asset = str(texture.get("asset_id") or "").strip()
            display_name = f"{row['name_en']} {texture['slot']}"
            if texture_asset:
                operation = update_image_asset(
                    file_path, asset_id=texture_asset, display_name=display_name, description=description,
                    creator_type=creator_type, creator_id=creator_id, api_key=api_key,
                )
            else:
                operation = create_image_asset(
                    file_path, display_name=display_name, description=description,
                    creator_type=creator_type, creator_id=creator_id, api_key=api_key,
                )
            result = wait_for_operation(operation, api_key=api_key)
            now = time.time()
            with self.connect() as connection:
                connection.execute(
                    """UPDATE weapon_textures SET asset_id=?,published_sha256=?,moderation_state=?,published_at=?,updated_at=? WHERE id=?""",
                    (result.asset_id, texture["sha256"], result.moderation_state or "", now, now, texture["id"]),
                )
                connection.execute(
                    """INSERT INTO weapon_publications(
                        weapon_slug,kind,slot,weapon_revision,asset_id,operation_path,sha256,moderation_state,published_at
                    ) VALUES(?,?,?,?,?,?,?,?,?)""",
                    (slug, "texture", texture["slot"], int(row["revision"]), result.asset_id,
                     result.operation_path, texture["sha256"], result.moderation_state or "", now),
                )

        self.export()
        return self.get(slug)

    def delete(self, slug: str):
        slug = str(slug or "").strip().lower()
        if not self.get(slug):
            return
        with self.connect() as connection:
            connection.execute("DELETE FROM weapon_stat_modifiers WHERE weapon_slug=?", (slug,))
            connection.execute("DELETE FROM weapon_textures WHERE weapon_slug=?", (slug,))
            connection.execute("DELETE FROM weapon_publications WHERE weapon_slug=?", (slug,))
            connection.execute("DELETE FROM weapons WHERE slug=?", (slug,))
            current = connection.execute("SELECT value FROM project_settings WHERE key=?", (ACTIVE_KEY,)).fetchone()
            if current and str(current["value"]) == slug:
                connection.execute("DELETE FROM project_settings WHERE key=?", (ACTIVE_KEY,))
        if self.atlases is not None:
            self.atlases.unbind('weapon', slug)
        self.export()

    def publications(self, slug: str) -> list[dict]:
        with self.connect() as connection:
            return [dict(row) for row in connection.execute(
                "SELECT * FROM weapon_publications WHERE weapon_slug=? ORDER BY id DESC", (slug,)
            )]

    def snapshot(self) -> dict:
        items = self.list()
        active = self.active_slug()
        return {
            "schemaVersion": SCHEMA_VERSION,
            "project": PROJECT,
            "activeWeaponSlug": active,
            "options": self.options(),
            "attackMovement": self.attack_movement(),
            "items": items,
            "summary": {
                "registered": len(items),
                "published": sum(1 for item in items if item["status"] == "PUBLISHED"),
                "active": 1 if active else 0,
            },
        }

    @staticmethod
    def _lua_string(value: str) -> str:
        return json.dumps(str(value), ensure_ascii=False)

    @staticmethod
    def _lua_number(value) -> str:
        number = float(value or 0)
        return str(int(number)) if number.is_integer() else repr(number)

    def export(self):
        snapshot = self.snapshot()
        manifest_path = self.root / "assets/manifests/weapons.json"
        manifest_path.parent.mkdir(parents=True, exist_ok=True)
        atomic_text(manifest_path, json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n")

        registry_path = self.root / "src/shared/weapon/WeaponRegistry.luau"
        registry_path.parent.mkdir(parents=True, exist_ok=True)
        lines = [
            "-- generated. do not edit by hand.",
            "return table.freeze({",
            f"\tschemaVersion = {SCHEMA_VERSION},",
            '\tproject = "game1",',
            f"\tactiveWeaponSlug = {self._lua_string(snapshot.get('activeWeaponSlug') or '')},",
            "\tattackMovementByType = table.freeze({",
        ]
        for rule in snapshot.get("attackMovement") or []:
            lines.extend([
                f"\t\t[{self._lua_string(rule['weaponType'])}] = table.freeze({{",
                f"\t\t\tanimationSet = {self._lua_string(rule['animationSet'])},",
                f"\t\t\tlocomotionMode = {self._lua_string(rule['locomotionMode'])},",
                f"\t\t\trunSpeedMultiplier = {self._lua_number(rule['runSpeedMultiplier'])},",
                "\t\t}),",
            ])
        lines.extend([
            "\t}),",
            "\tweapons = table.freeze({",
        ])
        for row in snapshot["items"]:
            lines.extend([
                f"\t\t[{self._lua_string(row['slug'])}] = table.freeze({{",
                f"\t\t\tslug = {self._lua_string(row['slug'])},",
                f"\t\t\tnameEn = {self._lua_string(row['name_en'])},",
                f"\t\t\tnameRu = {self._lua_string(row['name_ru'])},",
                f"\t\t\tweaponType = {self._lua_string(row['weapon_type'])},",
                f"\t\t\trarity = {self._lua_string(row['rarity'])},",
                f"\t\t\tattackRadiusStuds = {self._lua_number(row.get('attack_radius_studs') or ATTACK_RADIUS_DEFAULT)},",
                f"\t\t\tmeleeArcAngleDegrees = {self._lua_number(row.get('melee_arc_angle_degrees') or MELEE_ARC_DEFAULT)},",
                f"\t\t\tstatus = {self._lua_string(row['status'])},",
                f"\t\t\tmodelAssetId = {self._lua_string(row.get('model_asset_id') or '')},",
                f"\t\t\tserverStoragePath = {self._lua_string(row['server_storage_path'])},",
                "\t\t\tstatModifiers = table.freeze({",
            ])
            for key, value in sorted((row.get("stat_modifiers") or {}).items()):
                lines.append(f"\t\t\t\t[{self._lua_string(key)}] = {self._lua_number(value)},")
            atlas = row.get("atlas_binding")
            lines.extend(["\t\t\t}),", f"\t\t\tatlasVariantId = {int(atlas['id']) if atlas else 0},", "\t\t\ttextures = table.freeze({"])
            if atlas and atlas.get('current'):
                lines.extend([
                    '\t\t\t\t["atlas"] = table.freeze({',
                    f"\t\t\t\t\tassetId = {self._lua_string(atlas.get('published_id') or '')},",
                    f"\t\t\t\t\tsha256 = {self._lua_string(atlas.get('source_sha256') or '')},",
                    '\t\t\t\t}),',
                ])
            for texture in ([] if atlas else row.get("textures") or []):
                lines.extend([
                    f"\t\t\t\t[{self._lua_string(texture['slot'])}] = table.freeze({{",
                    f"\t\t\t\t\tassetId = {self._lua_string(texture.get('asset_id') or '')},",
                    f"\t\t\t\t\tsha256 = {self._lua_string(texture.get('sha256') or '')},",
                    "\t\t\t\t}),",
                ])
            lines.extend(["\t\t\t}),", "\t\t}),"])
        lines.extend(["\t}),", "})", ""])
        atomic_text(registry_path, "\n".join(lines))
