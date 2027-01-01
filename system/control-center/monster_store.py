from __future__ import annotations

from services.projection_io import atomic_text

from pathlib import Path
import hashlib
import json
import math
import re
import shutil
import tempfile
import time
import unicodedata

from mnpc_asset_naming import model_slug, species_slug, model_variant, species_name, studio_template_parts
import npc_species_profiles
from character_analysis import analyze_character_fbx, prepare_character_publication_fbx
from character_store import _assert_publication_skeleton_matches
from sqlite_connection import connect as connect_sqlite
from services import mesh_visual_appearance as visual_policy, monster_mesh_appearance as mesh_policy
from services import monster_evolution, monster_atlas_bindings
from services.texture_atlas_registry import AtlasRegistry

from opencloud_assets import (
    create_image_asset,
    create_model_asset,
    update_image_asset,
    update_model_asset,
    wait_for_operation,
)

SCHEMA_VERSION = 1
PROJECT = "game1"
NPC_PUBLICATION_PIPELINE = "roblox-open-cloud-bone-survival-v3-four-influences"
TEXTURE_EXTENSIONS = {".png", ".jpg", ".jpeg", ".webp"}
STAT_KEYS = ("MaxHP", "Damage", "AttackSpeed", "RunSpeed", "CritChance")
DEFAULT_STATS = {
    "MaxHP": 100,
    "Damage": 10,
    "AttackSpeed": 100,
    "RunSpeed": 50,
    "CritChance": 0,
}
DEFAULT_BEHAVIOR = {
    "aggressive": False,
    "aggroRadiusStuds": 16.0,
    "attackRadiusStuds": 6.0,
    "riseFromGround": False,
}
NPC_DEFAULT_BEHAVIOR = {
    "retaliateWhenAttacked": False,
    "attackRadiusStuds": 6.0,
}
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9_]{0,63}$")


CYRILLIC_SLUG_MAP = str.maketrans({
    "а":"a","б":"b","в":"v","г":"g","д":"d","е":"e","ё":"e","ж":"zh","з":"z","и":"i","й":"y",
    "к":"k","л":"l","м":"m","н":"n","о":"o","п":"p","р":"r","с":"s","т":"t","у":"u","ф":"f",
    "х":"h","ц":"ts","ч":"ch","ш":"sh","щ":"sch","ъ":"","ы":"y","ь":"","э":"e","ю":"yu","я":"ya",
})


def slugify_english(value: str) -> str:
    raw = unicodedata.normalize("NFKD", str(value or "").strip().lower()).translate(CYRILLIC_SLUG_MAP)
    text = "".join(ch for ch in raw if not unicodedata.combining(ch))
    text = re.sub(r"[^a-z0-9]+", "_", text).strip("_")
    text = re.sub(r"_+", "_", text)
    if not text:
        raise ValueError("monster name cannot generate a slug")
    text = text[:64].rstrip("_")
    if not SLUG_RE.fullmatch(text):
        raise ValueError("generated monster slug is invalid")
    return text


def _safe_texture_slot(path: Path) -> str:
    value = re.sub(r"[^a-z0-9]+", "_", path.stem.lower()).strip("_")
    return (value or "texture")[:64]


class MonsterStore:
    def __init__(self, root: Path, kind: str = "monster", *, atlases=None):
        if kind not in {"monster", "npc"}:
            raise ValueError("unsupported actor kind")
        self.kind = kind
        self.atlases = atlases
        self.root = root.resolve()
        self.runtime = self.root / ".control-center"
        self.runtime.mkdir(parents=True, exist_ok=True)
        self.db = self.runtime / ("game1_npcs.db" if self.kind == "npc" else "game1.db")
        self._init()
        if self.kind == "monster" and self.atlases is None:
            self.atlases = AtlasRegistry(self.root)
        self.export()

    def connect(self):
        return connect_sqlite(self.db)

    def _init(self):
        with self.connect() as connection:
            connection.executescript(
                """
                CREATE TABLE IF NOT EXISTS monsters(
                    slug TEXT PRIMARY KEY,
                    name_en TEXT NOT NULL,
                    name_ru TEXT NOT NULL DEFAULT '',
                    model_source_path TEXT NOT NULL DEFAULT '',
                    model_prepared_path TEXT NOT NULL DEFAULT '',
                    model_sha256 TEXT NOT NULL DEFAULT '',
                    model_asset_id TEXT,
                    model_published_sha256 TEXT NOT NULL DEFAULT '',
                    moderation_state TEXT NOT NULL DEFAULT '',
                    revision INTEGER NOT NULL DEFAULT 1,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    published_at REAL,
                    armature_name TEXT NOT NULL DEFAULT '',
                    bone_count INTEGER NOT NULL DEFAULT 0,
                    mesh_count INTEGER NOT NULL DEFAULT 0,
                    skeleton_signature TEXT NOT NULL DEFAULT '',
                    skeleton_structure_signature TEXT NOT NULL DEFAULT '',
                    skeleton_json TEXT NOT NULL DEFAULT '{}'
                );
                CREATE TABLE IF NOT EXISTS monster_textures(
                    id TEXT PRIMARY KEY,
                    monster_slug TEXT NOT NULL,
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
                    UNIQUE(monster_slug, slot)
                );
                CREATE TABLE IF NOT EXISTS monster_stats(
                    monster_slug TEXT NOT NULL,
                    stat_key TEXT NOT NULL,
                    value REAL NOT NULL DEFAULT 0,
                    PRIMARY KEY(monster_slug, stat_key)
                );
                CREATE TABLE IF NOT EXISTS monster_behavior(
                    monster_slug TEXT PRIMARY KEY,
                    aggressive INTEGER NOT NULL DEFAULT 0,
                    aggro_radius_studs REAL NOT NULL DEFAULT 16,
                    attack_radius_studs REAL NOT NULL DEFAULT 3
                );
                CREATE TABLE IF NOT EXISTS monster_publications(
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    monster_slug TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    slot TEXT NOT NULL DEFAULT '',
                    monster_revision INTEGER NOT NULL,
                    asset_id TEXT NOT NULL,
                    operation_path TEXT NOT NULL,
                    sha256 TEXT NOT NULL,
                    moderation_state TEXT,
                    published_at REAL NOT NULL
                );
                """
            )
            # Migration for existing NPC databases; do not clear published ids.
            columns = {row[1] for row in connection.execute("PRAGMA table_info(monsters)")}
            if "publication_pipeline" not in columns:
                connection.execute(
                    "ALTER TABLE monsters ADD COLUMN publication_pipeline TEXT NOT NULL DEFAULT ''"
                )
            if self.kind == "monster":
                monster_evolution.init(connection)
                if "mesh_appearance_json" not in columns:
                    connection.execute("ALTER TABLE monsters ADD COLUMN mesh_appearance_json TEXT NOT NULL DEFAULT '{}'")
                behavior_columns = {row[1] for row in connection.execute("PRAGMA table_info(monster_behavior)")}
                if "rise_from_ground" not in behavior_columns:
                    connection.execute("ALTER TABLE monster_behavior ADD COLUMN rise_from_ground INTEGER NOT NULL DEFAULT 0")
            if self.kind == "npc":
                npc_species_profiles.init(connection)
                behavior_columns = {row[1] for row in connection.execute("PRAGMA table_info(monster_behavior)")}
                if "retaliate_when_attacked" not in behavior_columns:
                    connection.execute("ALTER TABLE monster_behavior ADD COLUMN retaliate_when_attacked INTEGER NOT NULL DEFAULT 0")
                    # Legacy 'aggressive' was an opt-in. Migrate the opt-in but
                    # never retain proximity-based, unsolicited aggression.
                    connection.execute("UPDATE monster_behavior SET retaliate_when_attacked = aggressive")

    @staticmethod
    def _sha256(path: Path) -> str:
        digest = hashlib.sha256()
        with path.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
        return digest.hexdigest()

    def former_spawn_leash_for_migration(self, slug: str) -> float:
        """Read retired species radius only to migrate old spawn records once.

        This value is never used by the live AI or new actor registrations.
        """
        column = "aggro_radius_studs" if self.kind == "npc" else "pursuit_radius_studs"
        with self.connect() as connection:
            if self.kind == "npc":
                slug = npc_species_profiles.owner(connection, slug)
            columns = {row[1] for row in connection.execute("PRAGMA table_info(monster_behavior)")}
            row = (connection.execute(
                f"SELECT {column} FROM monster_behavior WHERE monster_slug=?", (slug,)
            ).fetchone() if column in columns else None)
        default = 16.0 if self.kind == "npc" else 150.0
        value = float(row[column]) if row else default
        return value if math.isfinite(value) and 1 <= value <= 10000 else default

    def options(self) -> dict:
        return {
            "statKeys": list(STAT_KEYS),
            "defaultStats": dict(DEFAULT_STATS),
            "defaultBehavior": dict(NPC_DEFAULT_BEHAVIOR if self.kind == "npc" else DEFAULT_BEHAVIOR),
            **({"visualMaterials": visual_policy.options()} if self.kind == "monster" else {}),
        }

    def _behavior(self, connection, slug: str) -> dict:
        if self.kind == "npc":
            slug = npc_species_profiles.owner(connection, slug)
            result = dict(NPC_DEFAULT_BEHAVIOR)
            row = connection.execute(
                "SELECT retaliate_when_attacked,attack_radius_studs "
                "FROM monster_behavior WHERE monster_slug=?", (slug,),
            ).fetchone()
            if row:
                result.update(
                    retaliateWhenAttacked=bool(row["retaliate_when_attacked"]),
                    attackRadiusStuds=float(row["attack_radius_studs"]),
                )
            return result
        result = dict(DEFAULT_BEHAVIOR)
        row = connection.execute(
            "SELECT aggressive,aggro_radius_studs,attack_radius_studs,rise_from_ground FROM monster_behavior WHERE monster_slug=?",
            (slug,),
        ).fetchone()
        if row:
            result["aggressive"] = bool(row["aggressive"])
            result["aggroRadiusStuds"] = float(row["aggro_radius_studs"])
            result["attackRadiusStuds"] = float(row["attack_radius_studs"])
            result["riseFromGround"] = bool(row["rise_from_ground"])
        return result

    def _stats(self, connection, slug: str) -> dict[str, float]:
        if self.kind == "npc":
            slug = npc_species_profiles.owner(connection, slug)
        values = dict(DEFAULT_STATS)
        for row in connection.execute(
            "SELECT stat_key,value FROM monster_stats WHERE monster_slug=? ORDER BY stat_key", (slug,)
        ):
            value = float(row["value"])
            values[str(row["stat_key"])] = int(value) if value.is_integer() else value
        return values

    def _textures(self, connection, slug: str) -> list[dict]:
        return [dict(row) for row in connection.execute(
            "SELECT * FROM monster_textures WHERE monster_slug=? ORDER BY slot", (slug,)
        )]

    def _status(self, row: dict, textures: list[dict]) -> str:
        if not str(row.get("model_source_path") or ""):
            return "INCOMPLETE"
        model_asset = str(row.get("model_asset_id") or "")
        model_current = bool(model_asset and str(row.get("model_published_sha256") or "") == str(row.get("model_sha256") or ""))
        textures_current = all(
            str(item.get("asset_id") or "") and str(item.get("published_sha256") or "") == str(item.get("sha256") or "")
            for item in textures
        )
        if model_current and textures_current:
            return "PUBLISHED"
        any_published = bool(model_asset or any(str(item.get("asset_id") or "") for item in textures))
        return "UPDATE_AVAILABLE" if any_published else "LOCAL_ONLY"

    def _decorate(self, connection, row) -> dict:
        result = dict(row)
        result["textures"] = self._textures(connection, result["slug"])
        if self.kind == 'npc' and self.atlases:
            binding = self.atlases.binding('npc', result['slug'])
            if binding:
                binding['id'] = binding['variant_id']
            result['atlas_binding'] = binding
            result['atlas_variants'] = self.atlases.attached_variants('npc', result['slug'])
        if self.kind == 'monster':
            result['meshAppearance'] = json.loads(result.pop('mesh_appearance_json', '{}'))
            result['textures'].extend(monster_atlas_bindings.textures(connection, result['slug']))
            result['meshParts'] = mesh_policy.mesh_names(json.loads(result.get('skeleton_json') or '{}'))
        result["stats"] = self._stats(connection, result["slug"])
        result["behavior"] = self._behavior(connection, result["slug"])
        active = [] if result.get('atlas_binding') else mesh_policy.active_textures(result)
        if self.kind == 'monster':
            result['activeTextureSlots'] = [t['slot'] for t in active]
        result["status"] = self._status(result, active)
        if result.get('atlas_binding') and not result['atlas_binding']['current']:
            result['status'] = 'UPDATE_AVAILABLE' if result.get('model_asset_id') else 'LOCAL_ONLY'
        result["publicationUpgradeAvailable"] = bool(
            self.kind == "npc"
            and result.get("model_asset_id")
            and str(result.get("publication_pipeline") or "") != NPC_PUBLICATION_PIPELINE
        )
        result["modelSlug"] = model_slug(result["slug"])
        result["speciesSlug"] = species_slug(result["slug"])
        result["modelVariant"] = model_variant(result["slug"])
        result["name_en"] = species_name(result["name_en"], result["slug"])
        result["name_ru"] = species_name(result["name_ru"], result["slug"])
        if self.kind == "npc":
            profile = npc_species_profiles.profile(connection, result["slug"])
            if profile:
                result["speciesProfileState"] = profile["state"]
                if profile["state"] == "shared":
                    result["name_en"], result["name_ru"] = profile["name_en"], profile["name_ru"]
        result["server_storage_path"] = "ServerStorage." + ".".join(studio_template_parts(self.kind, result["slug"]))
        return result

    def list(self) -> list[dict]:
        with self.connect() as connection:
            if self.kind == "npc":
                # Latest successful model/texture publication, not registration or
                # metadata edit time. Unpublished NPCs are listed after published.
                # The publication journal is already present in legacy databases.
                rows = connection.execute("""
                    SELECT m.*,
                        COALESCE((
                            SELECT MAX(p.published_at)
                            FROM monster_publications AS p
                            WHERE p.monster_slug = m.slug AND p.kind IN ('model', 'texture')
                        ), m.published_at) AS last_published_at
                    FROM monsters AS m
                    ORDER BY last_published_at IS NULL, last_published_at DESC,
                             m.name_en COLLATE NOCASE, m.slug
                """).fetchall()
            else:
                rows = connection.execute("SELECT * FROM monsters ORDER BY name_en,slug").fetchall()
            return [self._decorate(connection, row) for row in rows]

    def get(self, slug: str) -> dict | None:
        slug = str(slug or "").strip().lower()
        with self.connect() as connection:
            row = connection.execute("SELECT * FROM monsters WHERE slug=?", (slug,)).fetchone()
            return self._decorate(connection, row) if row else None

    def _archive_existing(self, target: Path, slug: str, revision: int):
        if not target.is_file():
            return
        relative = target.relative_to(self.root)
        archive = self.root / f"assets/reimported/{self.kind}s" / slug / f"r{revision:04d}" / relative.name
        archive.parent.mkdir(parents=True, exist_ok=True)
        if not archive.exists():
            shutil.copy2(target, archive)

    @staticmethod
    def _validate_stats(payload: dict, old: dict | None) -> dict[str, float]:
        incoming = payload.get("stats") or {}
        previous = (old or {}).get("stats") or {}
        result = {}
        for key, default in DEFAULT_STATS.items():
            raw = incoming[key] if key in incoming else previous.get(key, default)
            value = float(raw)
            if key in {"MaxHP", "Damage", "AttackSpeed", "RunSpeed"} and value < 0:
                raise ValueError(f"monster {key} cannot be negative")
            if key == "CritChance" and not 0 <= value <= 100:
                raise ValueError("monster CritChance must be between 0 and 100")
            result[key] = value
        return result

    def _validate_behavior(self, payload: dict, old: dict | None) -> dict:
        incoming = payload.get("behavior") or {}
        previous = (old or {}).get("behavior") or {}
        if self.kind == "npc":
            raw = incoming.get("retaliateWhenAttacked", previous.get("retaliateWhenAttacked", False))
            if isinstance(raw, str):
                raw = raw.strip().lower() in {"1", "true", "yes", "on"}
            attack = float(incoming.get("attackRadiusStuds", previous.get("attackRadiusStuds", 6)))
            if not math.isfinite(attack) or attack < 0:
                raise ValueError("NPC attack radius must be finite and nonnegative")
            return {"retaliateWhenAttacked": bool(raw), "attackRadiusStuds": attack}
        aggressive = incoming.get("aggressive", previous.get("aggressive", DEFAULT_BEHAVIOR["aggressive"]))
        if isinstance(aggressive, str):
            aggressive = aggressive.strip().lower() in {"1", "true", "yes", "on", "aggressive"}
        aggro_radius = float(incoming.get("aggroRadiusStuds", previous.get("aggroRadiusStuds", DEFAULT_BEHAVIOR["aggroRadiusStuds"])))
        attack_radius = float(incoming.get("attackRadiusStuds", previous.get("attackRadiusStuds", DEFAULT_BEHAVIOR["attackRadiusStuds"])))
        if not math.isfinite(aggro_radius) or not math.isfinite(attack_radius) or aggro_radius < 0 or attack_radius < 0:
            raise ValueError("monster aggro/attack radii must be finite and nonnegative")
        rise = incoming.get("riseFromGround", previous.get("riseFromGround", DEFAULT_BEHAVIOR["riseFromGround"]))
        if isinstance(rise, str):
            rise = rise.strip().lower() in {"1", "true", "yes", "on"}
        return {
            "aggressive": bool(aggressive),
            "riseFromGround": bool(rise),
            "aggroRadiusStuds": aggro_radius,
            "attackRadiusStuds": attack_radius,
        }

    def inspect_fbx(self, source_path: str) -> dict:
        source = Path(str(source_path or '')).expanduser().resolve()
        if self.kind != 'monster' or not source.is_file() or source.suffix.lower() != '.fbx':
            raise ValueError('choose a monster FBX file')
        analysis = analyze_character_fbx(self.root, source)
        return {'meshParts': mesh_policy.mesh_names(analysis)}

    def register(self, payload: dict) -> dict:
        incoming_slug = str(payload.get("slug") or "").strip().lower()
        old = self.get(incoming_slug) if incoming_slug else None
        name_en = str(payload.get("nameEn", old.get("name_en") if old else "") or "").strip()
        name_ru = str(payload.get("nameRu", old.get("name_ru") if old else "") or "").strip()
        if not name_en:
            raise ValueError("english monster name is required")
        slug = incoming_slug or slugify_english(name_en)
        if payload.get("createOnly") is True:
            if old or self.get(slug):
                raise ValueError("model already registered; edit the existing variant instead")
            if slug != model_slug(slug) or not 1 <= model_variant(slug) <= 999:
                raise ValueError("new model must have a numbered variant suffix _01.._999")
        name_en = species_name(name_en, slug)
        name_ru = species_name(name_ru, slug)
        if not name_en:
            raise ValueError("species name is required")
        if not SLUG_RE.fullmatch(slug):
            raise ValueError("monster slug must be lowercase snake_case")
        if self.kind == "monster":
            with self.connect() as connection:
                monster_evolution.assert_base_available(connection, slug)
        if old is None:
            old = self.get(slug)
        if old is None:
            with self.connect() as connection:
                existing_rows = list(connection.execute("SELECT slug,name_en,name_ru FROM monsters"))
                for existing in existing_rows:
                    if model_slug(existing["slug"]) == model_slug(slug):
                        raise ValueError(f"model name {model_slug(slug)} already belongs to {existing['slug']}")
                family = [r for r in existing_rows if species_slug(r["slug"]) == species_slug(slug)]
                if payload.get("createOnly") is True and not family and model_variant(slug) != 1:
                    raise ValueError("register the first model of a species as _01")
                if self.kind == "monster" and family:
                    primary = min(family, key=lambda r: model_variant(r["slug"]))
                    name_en = species_name(primary["name_en"], primary["slug"])
                    name_ru = species_name(primary["name_ru"], primary["slug"])
        profile = None
        if self.kind == "npc":
            with self.connect() as connection:
                row = npc_species_profiles.profile(connection, slug)
                profile = dict(row) if row else None
                if profile and profile["state"] == "conflict" and not old:
                    raise ValueError("resolve the existing NPC species profile conflict before adding another model")
                if profile and profile["state"] == "shared" and not old:
                    name_en, name_ru = profile["name_en"], profile["name_ru"]
        model_source = str(payload.get("modelSourcePath") or "").strip()
        texture_paths = [str(value).strip() for value in (payload.get("texturePaths") or []) if str(value).strip()]
        if not old and not model_source:
            raise ValueError("choose a monster FBX before registration")
        # Asset-only saves must not validate or rewrite an existing balance fallback.
        stats = self._validate_stats(payload, old) if self.kind == "npc" or not old or "stats" in payload else {}
        behavior = self._validate_behavior(payload, old) if self.kind == "npc" or not old or "behavior" in payload else None

        if profile and profile["state"] == "conflict":
            # Keep a metadata/model save from accidentally resolving historical balance differences.
            if stats != {k: old["stats"][k] for k in DEFAULT_STATS} or behavior != old["behavior"]:
                raise ValueError("NPC species has conflicting stats; resolve explicitly before editing its balance")
            stats, behavior = {}, None
        elif profile and profile["state"] == "shared":
            if not old:
                # A visual variant inherits the single shared profile; form defaults are not new stats.
                stats, behavior = {}, None
            else:
                if stats == {k: old["stats"][k] for k in DEFAULT_STATS}:
                    stats = {}
                if behavior == old["behavior"]:
                    behavior = None

        now = time.time()
        revision = int(old.get("revision") or 0) + 1 if old else 1
        model_source_path = str(old.get("model_source_path") or "") if old else ""
        model_prepared_path = str(old.get("model_prepared_path") or "") if old else ""
        model_sha256 = str(old.get("model_sha256") or "") if old else ""
        analysis = json.loads(str(old.get("skeleton_json") or "{}")) if old else {}

        if model_source:
            source = Path(model_source).expanduser().resolve()
            if not source.is_file() or source.suffix.lower() != ".fbx":
                raise ValueError("monster model must be an FBX file")
            analysis = analyze_character_fbx(self.root, source)

        overrides = {}
        shared = {}
        if self.kind == 'monster':
            previous = (old or {}).get('meshAppearance', {})
            # Reimport retains only uniquely named surviving parts; never guesses a new target.
            names = mesh_policy.mesh_names(analysis)
            raw = payload.get('meshAppearance', previous)
            if model_source and 'meshAppearance' not in payload:
                raw = {name: entry for name, entry in previous.items() if names.count(name) == 1}
            old_textures = (old or {}).get('textures', [])
            slots = {t['slot'] for t in old_textures if not t.get('sharedAtlasVariantId')}
            for path in texture_paths:
                candidate = Path(path).expanduser().resolve()
                if not candidate.is_file() or candidate.suffix.lower() not in TEXTURE_EXTENSIONS:
                    raise ValueError(f'monster texture must be png/jpg/jpeg/webp: {candidate.name}')
                slot = _safe_texture_slot(candidate)
                if slot.startswith(monster_atlas_bindings.PREFIX):
                    raise ValueError("texture name uses a reserved shared atlas prefix")
                slots.add(slot)
            # Validate the draft before indexing legacy atlas metadata.
            proposed = slots | {str(v.get("textureSlot") or "") for v in raw.values()
                if isinstance(v, dict)} if isinstance(raw, dict) else slots
            raw = mesh_policy.validated(analysis, raw, proposed)
            raw, shared = monster_atlas_bindings.resolve_draft(self, slug, raw, slots,
                [t for t in old_textures if t.get("sharedAtlasVariantId")])
            overrides = mesh_policy.validated(analysis, raw, slots | shared.keys())

        if model_source:
            source_target = self.root / f"assets/source/{self.kind}s" / slug / "model" / f"{model_slug(slug)}.fbx"
            source_target.parent.mkdir(parents=True, exist_ok=True)
            if old:
                self._archive_existing(source_target, slug, int(old.get("revision") or 1))
            if source != source_target.resolve():
                shutil.copy2(source, source_target)
            canonical_path = source_target.relative_to(self.root).as_posix()
            model_source_path = canonical_path
            model_prepared_path = canonical_path
            model_sha256 = self._sha256(source_target)

        with self.connect() as connection:
            if self.kind == "monster":
                connection.execute("BEGIN IMMEDIATE")
                monster_evolution.assert_base_available(connection, slug)
                monster_atlas_bindings.reconcile(connection, slug, shared)
            connection.execute(
                """INSERT OR REPLACE INTO monsters(
                    slug,name_en,name_ru,model_source_path,model_prepared_path,model_sha256,
                    model_asset_id,model_published_sha256,moderation_state,revision,created_at,updated_at,published_at,
                    armature_name,bone_count,mesh_count,skeleton_signature,skeleton_structure_signature,skeleton_json
                ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                (
                    slug, name_en, name_ru, model_source_path, model_prepared_path, model_sha256,
                    old.get("model_asset_id") if old else None,
                    str(old.get("model_published_sha256") or "") if old else "",
                    str(old.get("moderation_state") or "") if old else "",
                    revision, old.get("created_at") if old else now, now, old.get("published_at") if old else None,
                    str(analysis.get("armature") or ""), int(analysis.get("boneCount") or 0), int(analysis.get("meshCount") or 0),
                    str(analysis.get("skeletonSignature") or ""), str(analysis.get("skeletonStructureSignature") or ""),
                    json.dumps(analysis, ensure_ascii=False, separators=(",", ":")),
                ),
            )
            if self.kind == 'monster':
                connection.execute('UPDATE monsters SET mesh_appearance_json=? WHERE slug=?',
                    (json.dumps(overrides, ensure_ascii=False, separators=(',', ':')), slug))
            stats_owner = slug
            if self.kind == "npc":
                if profile and profile["state"] == "shared":
                    stats_owner = species_slug(slug)
                    if old:
                        connection.execute("UPDATE npc_species_profiles SET name_en=?,name_ru=? WHERE species_slug=?",
                                           (name_en,name_ru,stats_owner))
                elif not profile and not old and len(npc_species_profiles.members(connection, species_slug(slug))) == 1:
                    stats_owner = species_slug(slug)
                    connection.execute("INSERT INTO npc_species_profiles VALUES (?,?,?,'shared')",
                                       (stats_owner,name_en,name_ru))
            for key, value in stats.items():
                connection.execute(
                    "INSERT OR REPLACE INTO monster_stats(monster_slug,stat_key,value) VALUES(?,?,?)",
                    (stats_owner, key, value),
                )
            if self.kind == "npc" and behavior is not None:
                connection.execute(
                    "INSERT INTO monster_behavior(monster_slug,aggressive,attack_radius_studs,retaliate_when_attacked) VALUES(?,?,?,?) ON CONFLICT(monster_slug) DO UPDATE SET attack_radius_studs=excluded.attack_radius_studs,retaliate_when_attacked=excluded.retaliate_when_attacked,aggressive=excluded.aggressive",
                    (stats_owner, 0, behavior["attackRadiusStuds"], int(behavior["retaliateWhenAttacked"])),
                )
            elif self.kind == "monster" and (not old or "behavior" in payload):
                connection.execute(
                    "INSERT OR REPLACE INTO monster_behavior(monster_slug,aggressive,aggro_radius_studs,attack_radius_studs,rise_from_ground) VALUES(?,?,?,?,?)",
                    (slug, 1 if behavior["aggressive"] else 0, behavior["aggroRadiusStuds"], behavior["attackRadiusStuds"], int(behavior["riseFromGround"])),
                )

            for raw in texture_paths:
                source = Path(raw).expanduser().resolve()
                if not source.is_file() or source.suffix.lower() not in TEXTURE_EXTENSIONS:
                    raise ValueError(f"monster texture must be png/jpg/jpeg/webp: {source.name}")
                slot = _safe_texture_slot(source)
                texture_id = f"{slug}__{slot}"
                previous = connection.execute("SELECT * FROM monster_textures WHERE id=?", (texture_id,)).fetchone()
                canonical_name = f"{slot}{source.suffix.lower()}"
                source_target = self.root / f"assets/source/{self.kind}s" / slug / "textures" / canonical_name
                source_target.parent.mkdir(parents=True, exist_ok=True)
                if previous:
                    self._archive_existing(source_target, slug, int(previous["revision"] or 1))
                shutil.copy2(source, source_target)
                digest = self._sha256(source_target)
                texture_revision = int(previous["revision"] or 0) + 1 if previous else 1
                connection.execute(
                    """INSERT OR REPLACE INTO monster_textures(
                        id,monster_slug,slot,source_path,prepared_path,sha256,asset_id,published_sha256,
                        moderation_state,revision,created_at,updated_at,published_at
                    ) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                    (
                        texture_id, slug, slot, source_target.relative_to(self.root).as_posix(),
                        source_target.relative_to(self.root).as_posix(), digest,
                        previous["asset_id"] if previous else None,
                        str(previous["published_sha256"] or "") if previous else "",
                        str(previous["moderation_state"] or "") if previous else "",
                        texture_revision, previous["created_at"] if previous else now, now,
                        previous["published_at"] if previous else None,
                    ),
                )

        self.export()
        return self.get(slug)

    def select_atlas(self, slug: str, variant_id: int, expected_revision: int) -> dict:
        if self.kind != 'npc' or not self.atlases or not self.get(slug):
            raise ValueError('unknown NPC or shared atlas registry unavailable')
        self.atlases.bind('npc',slug,variant_id,expected_revision=expected_revision)
        self.export()
        return self.get(slug)

    def clear_atlas(self, slug: str) -> dict:
        if self.kind != 'npc' or not self.atlases or not self.get(slug):
            raise ValueError('unknown NPC or shared atlas registry unavailable')
        self.atlases.unbind('npc',slug)
        self.export()
        return self.get(slug)

    def publish(self, slug: str, credentials: dict) -> dict:
        row = self.get(slug)
        if not row:
            raise ValueError(f"unknown monster: {slug}")
        if self.kind == "monster":
            for texture in mesh_policy.active_textures(row):
                if texture.get("sharedAtlasVariantId") and (not texture.get("asset_id") or texture.get("sha256") != texture.get("published_sha256")):
                    raise ValueError("choose a current published shared atlas before publication")
                if not texture.get("sharedAtlasVariantId") and texture.get("asset_id") and texture.get("sha256") != texture.get("published_sha256"):
                    with self.connect() as db:
                        indexed = db.execute("SELECT 1 FROM texture_atlas_variants WHERE published_id=?", (texture["asset_id"],)).fetchone()
                    if indexed:
                        raise ValueError("this Image ID is indexed in the shared Atlas Registry; use a new local texture slot or a shared atlas replacement")
        model = self.root / str(row.get("model_prepared_path") or row.get("model_source_path") or "")
        if not model.is_file():
            raise ValueError("canonical monster FBX is missing")
        api_key = str(credentials.get("apiKey") or "")
        creator_type = str(credentials.get("creatorType") or "")
        creator_id = str(credentials.get("creatorId") or "")
        description = str(credentials.get("description") or "game1 monster").strip()

        if (not str(row.get("model_asset_id") or "")
            or str(row.get("model_published_sha256") or "") != str(row.get("model_sha256") or "")
            or (self.kind == "npc" and str(row.get("publication_pipeline") or "") != NPC_PUBLICATION_PIPELINE)
        ):
            with tempfile.TemporaryDirectory(prefix="game1-monster-publication-") as tmp:
                publication_fbx = Path(tmp) / f"{model_slug(slug)}.fbx"
                prepared = prepare_character_publication_fbx(self.root, model, publication_fbx)
                _assert_publication_skeleton_matches(
                    {
                        "bone_count": row.get("bone_count"),
                        "skeleton_structure_signature": row.get("skeleton_structure_signature"),
                        "skeleton_json": row.get("skeleton_json"),
                    },
                    prepared["analysis"],
                )
                current_asset_id = "" if self.kind == "npc" else str(row.get("model_asset_id") or "").strip()
                common = dict(
                    display_name=row["name_en"], description=description,
                    creator_type=creator_type, creator_id=creator_id, api_key=api_key,
                )
                operation = update_model_asset(publication_fbx, asset_id=current_asset_id, **common) if current_asset_id else create_model_asset(publication_fbx, **common)
                result = wait_for_operation(operation, api_key=api_key)
            now = time.time()
            with self.connect() as connection:
                connection.execute(
                    """UPDATE monsters SET model_asset_id=?,model_published_sha256=?,publication_pipeline=?,moderation_state=?,published_at=?,updated_at=? WHERE slug=?""",
                    (result.asset_id, row["model_sha256"],
                     NPC_PUBLICATION_PIPELINE if self.kind == "npc" else "",
                     result.moderation_state or "", now, now, slug),
                )
                connection.execute(
                    """INSERT INTO monster_publications(monster_slug,kind,slot,monster_revision,asset_id,operation_path,sha256,moderation_state,published_at)
                       VALUES(?,?,?,?,?,?,?,?,?)""",
                    (slug, "model", "", int(row["revision"]), result.asset_id, result.operation_path, row["model_sha256"], result.moderation_state or "", now),
                )

        row = self.get(slug)
        # A shared monster slot is never an upload target.
        # A shared atlas is already published and has its own independent ID.
        # Do not upload or update a retired local texture for this NPC.
        for texture in ([] if row.get('atlas_binding') else mesh_policy.active_textures(row)):
            if texture.get("sharedAtlasVariantId"):
                continue
            if str(texture.get("asset_id") or "") and str(texture.get("published_sha256") or "") == str(texture.get("sha256") or ""):
                continue
            file_path = self.root / str(texture.get("prepared_path") or texture.get("source_path") or "")
            texture_asset = str(texture.get("asset_id") or "").strip()
            common = dict(
                display_name=f"{row['name_en']} {texture['slot']}", description=description,
                creator_type=creator_type, creator_id=creator_id, api_key=api_key,
            )
            operation = update_image_asset(file_path, asset_id=texture_asset, **common) if texture_asset else create_image_asset(file_path, **common)
            result = wait_for_operation(operation, api_key=api_key)
            now = time.time()
            with self.connect() as connection:
                connection.execute(
                    "UPDATE monster_textures SET asset_id=?,published_sha256=?,moderation_state=?,published_at=?,updated_at=? WHERE id=?",
                    (result.asset_id, texture["sha256"], result.moderation_state or "", now, now, texture["id"]),
                )
                connection.execute(
                    """INSERT INTO monster_publications(monster_slug,kind,slot,monster_revision,asset_id,operation_path,sha256,moderation_state,published_at)
                       VALUES(?,?,?,?,?,?,?,?,?)""",
                    (slug, "texture", texture["slot"], int(row["revision"]), result.asset_id, result.operation_path, texture["sha256"], result.moderation_state or "", now),
                )
        self.export()
        return self.get(slug)

    def assert_deletable(self, slug: str):
        if self.kind == "monster":
            with self.connect() as connection:
                monster_evolution.assert_base_available(connection, slug)
                monster_evolution.assert_no_dependents(connection, slug)

    def delete(self, slug: str):
        slug = str(slug or "").strip().lower()
        if not self.get(slug):
            return
        with self.connect() as connection:
            if self.kind == "monster":
                connection.execute("BEGIN IMMEDIATE")
                monster_evolution.assert_no_dependents(connection, slug)
                monster_atlas_bindings.reconcile(connection, slug, {})
            if self.kind == "npc":
                npc_species_profiles.delete_variant(connection, slug)
            else:
                connection.execute("DELETE FROM monster_stats WHERE monster_slug=?", (slug,))
                connection.execute("DELETE FROM monster_behavior WHERE monster_slug=?", (slug,))
            connection.execute("DELETE FROM monster_textures WHERE monster_slug=?", (slug,))
            connection.execute("DELETE FROM monster_publications WHERE monster_slug=?", (slug,))
            connection.execute("DELETE FROM monsters WHERE slug=?", (slug,))
        if self.kind == 'npc' and self.atlases:
            self.atlases.unbind('npc', slug)
        self.export()

    def publications(self, slug: str) -> list[dict]:
        with self.connect() as connection:
            return [dict(row) for row in connection.execute(
                "SELECT * FROM monster_publications WHERE monster_slug=? ORDER BY id DESC", (slug,)
            )]

    @staticmethod
    def _species_groups(items):
        groups = {}
        for row in items:
            groups.setdefault(row["speciesSlug"], []).append(row)
        result = []
        for key, variants in sorted(groups.items()):
            variants.sort(key=lambda row: row["modelVariant"])
            first = variants[0]
            conflict = any(row.get("speciesProfileState") == "conflict" or (row["stats"], row["behavior"]) != (first["stats"], first["behavior"]) for row in variants)
            result.append({"speciesSlug": key, "nameEn": first["name_en"], "nameRu": first["name_ru"],
                           "modelSlugs": [row["modelSlug"] for row in variants],
                           "statsConflict": conflict})
        return result

    def snapshot(self) -> dict:
        items = self.list()
        return {
            "schemaVersion": SCHEMA_VERSION,
            "project": PROJECT,
            "options": self.options(),
            "items": items,
            "species": self._species_groups(items),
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
    def _lua_number(value) -> str:
        number = float(value or 0)
        return str(int(number)) if number.is_integer() else repr(number)

    def export(self):
        snapshot = self.snapshot()
        manifest_path = self.root / f"assets/manifests/{self.kind}s.json"
        manifest_path.parent.mkdir(parents=True, exist_ok=True)
        atomic_text(manifest_path, json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n")

        registry_path = self.root / ("src/shared/npc/NpcRegistry.luau" if self.kind == "npc" else "src/shared/monster/MonsterRegistry.luau")
        registry_path.parent.mkdir(parents=True, exist_ok=True)
        lines = [
            "-- generated. do not edit by hand.",
            "return table.freeze({",
            f"\tschemaVersion = {SCHEMA_VERSION},",
            '\tproject = "game1",',
            f"\t{self.kind}s = table.freeze({{",
        ]
        for row in snapshot["items"]:
            lines.extend([
                f"\t\t[{self._lua_string(row['slug'])}] = table.freeze({{",
                f"\t\t\tslug = {self._lua_string(row['slug'])},",
                f"\t\t\tspeciesSlug = {self._lua_string(row['speciesSlug'])},",
                f"\t\t\tmodelSlug = {self._lua_string(row['modelSlug'])},",
                f"\t\t\tmodelVariant = {row['modelVariant']},",
                f"\t\t\tnameEn = {self._lua_string(row['name_en'])},",
                f"\t\t\tnameRu = {self._lua_string(row['name_ru'])},",
                f"\t\t\tstatus = {self._lua_string(row['status'])},",
                f"\t\t\tmodelAssetId = {self._lua_string(row.get('model_asset_id') or '')},",
                f"\t\t\tserverStoragePath = {self._lua_string(row['server_storage_path'])},",
                f"\t\t\tskeletonSignature = {self._lua_string(row.get('skeleton_signature') or '')},",
                "\t\t\tbehavior = table.freeze({",
                *([
                    f"\t\t\t\tretaliateWhenAttacked = {str(bool(row.get('behavior', {}).get('retaliateWhenAttacked'))).lower()},",
                ] if self.kind == 'npc' else [
                    f"\t\t\t\taggressive = {str(bool(row.get('behavior', {}).get('aggressive'))).lower()},",
                    f"\t\t\t\taggroRadiusStuds = {self._lua_number(row.get('behavior', {}).get('aggroRadiusStuds', 16))},",
                    f"\t\t\t\triseFromGround = {str(bool(row.get('behavior', {}).get('riseFromGround', False))).lower()},",
                ]),
                f"\t\t\t\tattackRadiusStuds = {self._lua_number(row.get('behavior', {}).get('attackRadiusStuds', 6))},",
                "\t\t\t}),",
                "\t\t\tstats = table.freeze({",
            ])
            for key, value in row.get("stats", {}).items():
                lines.append(f"\t\t\t\t[{self._lua_string(key)}] = {self._lua_number(value)},")
            lines.extend(["\t\t\t}),", "\t\t\ttextures = table.freeze({"])
            textures = mesh_policy.active_textures(row)
            binding = row.get('atlas_binding')
            if binding:
                textures = [{'slot':'atlas','asset_id':binding['published_id'],
                    'sha256':binding['source_sha256']}]
            for texture in textures:
                lines.extend([
                    f"\t\t\t\t[{self._lua_string(texture['slot'])}] = table.freeze({{",
                    f"\t\t\t\t\tassetId = {self._lua_string(texture.get('asset_id') or '')},",
                    f"\t\t\t\t\tsha256 = {self._lua_string(texture.get('sha256') or '')},",
                    "\t\t\t\t}),",
                ])
            lines.extend(["\t\t\t}),", "\t\t}),"])
        lines.extend(["\t}),", "})", ""])
        atomic_text(registry_path, "\n".join(lines))
        if self.kind == "monster":
            monster_evolution.export_runtime(self)
