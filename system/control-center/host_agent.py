from http.server import BaseHTTPRequestHandler
from pathlib import Path
from types import MappingProxyType
from urllib.parse import unquote, urlparse
import json
import hmac
import os
import sys

from host_agent_lifecycle import AgentServer, source_snapshot, supervise

if __name__ == "__main__" and sys.argv[1:] == ["--supervise"]:
    supervise(Path(__file__).resolve())
    raise SystemExit

STARTUP_SOURCES = source_snapshot() if __name__ == "__main__" else {}
ROOT = Path(__file__).resolve().parents[2]


def load_local_env(path: Path):
    if not path.is_file():
        return
    for raw in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip().strip('"').strip("'")
        if key and key not in os.environ:
            os.environ[key] = value


load_local_env(ROOT / ".env.local")
sys.path.insert(0, str(Path(__file__).resolve().parent))
from character_store import CharacterStore
from character_core.components import CharacterComponents
from character_core.assemblies import CharacterAssemblies
from character_core.armor import ArmorCatalog
from character_core.publication_queue import CharacterPublicationQueue
from animation_store import AnimationStore
from weapon_store import WeaponStore
from services.economy_catalog import EconomyCatalog
from services.skills_catalog import SkillsCatalog
from localization.postgres_catalog import LocalizationCatalog
from services.economy_inventory import EconomyInventory
from api import economy_runtime
from arrow_store import ArrowStore
from monster_store import MonsterStore
from monster_animation_store import MonsterAnimationStore
from npc_equipment_store import NpcEquipmentStore
from monster_spawn_store import MonsterSpawnStore
from animation_speed_scaling_store import AnimationSpeedScalingStore
from options_store import OptionsStore
from timeline_store import TimelineStore
from location_store import LocationStore
from location_asset_store import LocationAssetStore
from real_estate.store import RealEstateStore
from real_estate.placement import RealEstatePlacementStore
from services.studio_house_placement_bridge import capture_house_placement, preview_house_placement, anchor_house_placements, bulk_house_placements
from real_estate.studio_sync import RealEstateStudioSync
from deco_layout_store import DecoLayoutStore
from studio_save import request_active_studio_save
from character_core.identity import CharacterIdentityService
from studio_bridge import run_model_load_bridge, run_monster_spawn_bridge, run_timeline_editor_bridge, run_location_authoring_bridge
from services.studio_deco_bridge import run_deco_refresh_bridge
from services.studio_place_registry_bridge import run_place_registry_bridge
from services.studio_location_instance_bridge import run_location_instance_bridge
from services.location_instance_manager import LocationInstanceManager
from services.studio_location_collision_bridge import run_location_collision_bridge
from services.location_collision_authoring import LocationCollisionAuthoring
from services.place_registry.coordinator import LocationPlaceRegistry
from services.place_registry.revisions import PlaceRevisionStore
from services.location_lod_manager import LocationLodManager
from services.mnpc_lod_resource import MnpcLodResource
from services.location_asset_sync_history import LocationAssetSyncHistory
from services.mysql_asset_replacement_audit import MySqlAssetReplacementAudit, MySqlAuditConfig
from services.sqlite_asset_audit_importer import SqliteAssetAuditImporter
from services.studio_asset_sync import StudioAssetSyncService
from services.npc_atlas_sources import NpcAtlasSources
from services.animation_export import write_animation_export
from services.native_layer_catalog import NativeLayerCatalog, catalog_profiles
from services.native_pickers import (
    choose_animation_folder, choose_character_animation_file, choose_character_fbx, choose_character_atlas, choose_location_asset_fbx,
    choose_location_asset_texture, choose_monster_fbx, choose_monster_textures,
    choose_weapon_fbx, choose_weapon_textures, choose_real_estate_fbx, choose_real_estate_texture,
)
from services import fish_species
from api.read_dispatch import dispatch as dispatch_read_request
from api.write_dispatch import dispatch_post as dispatch_write_request, dispatch_delete as dispatch_delete_request
from kanban_store import KanbanStore
from source_only_assets import migrate_source_only_assets
from real_estate.jobs import RealEstatePublicationJobs

migrate_source_only_assets(ROOT, ROOT / ".control-center" / "game1.db")

control_agent_build = "game1-m50-environment-weapon-bounce-001"
port = int(os.environ.get("CONTROL_AGENT_PORT", "43821"))
token = os.environ.get("CONTROL_TOKEN", "Game1LocalControlV1")
asset_audit_repository = MySqlAssetReplacementAudit(MySqlAuditConfig.from_environment())
asset_replacement_audit = SqliteAssetAuditImporter(ROOT, asset_audit_repository)
kanban_store = KanbanStore(ROOT)
# CharacterAssemblies supplies the visual resolver before the first projection.
store = CharacterStore(ROOT, export_on_init=False)
character_components = CharacterComponents(ROOT)
armor = ArmorCatalog(character_components)
character_assemblies = CharacterAssemblies(ROOT, store, character_components, armor)
# Export v2-resolved recipes and preview choices after authoring changes.
character_components.after_export = store.export
store.export()

def export_character_publication():
    store.export()
    asset_replacement_audit.sync_all()


character_publications = CharacterPublicationQueue(
    ROOT, character_components, on_published=export_character_publication)
animations = AnimationStore(ROOT)
# Compose the single shared registry before any consumer's first export.
from services.texture_atlas_registry import AtlasRegistry
shared_atlases = AtlasRegistry(ROOT)
weapons = WeaponStore(ROOT, atlases=shared_atlases)
arrows = ArrowStore(ROOT, atlases=shared_atlases)
monsters = MonsterStore(ROOT, atlases=shared_atlases)
monster_animations = MonsterAnimationStore(ROOT)
from services.sound_catalog import SoundCatalog
from services.sound_timelines import SoundTimelines
from services.sound_mixer import SoundMixer
from services.sound_environment import SoundEnvironment
monster_spawns = MonsterSpawnStore(ROOT, monsters, monster_animations, run_monster_spawn_bridge)
# NPC data uses the same proven asset pipelines, with its own SQLite DB and runtime registries.
npcs = MonsterStore(ROOT, kind="npc", atlases=shared_atlases)
npc_animations = MonsterAnimationStore(ROOT, kind="npc")
from services.sound_subjects import SoundSubjects
sounds = SoundCatalog(ROOT, monster_animations, SoundSubjects(store, animations, npcs, npc_animations))
npc_equipment = NpcEquipmentStore(ROOT, npcs, weapons)
def run_npc_spawn_bridge(action, **kwargs):
    return run_monster_spawn_bridge(action, entity_kind="npc", **kwargs)
npc_spawns = MonsterSpawnStore(ROOT, npcs, npc_animations, run_npc_spawn_bridge, kind="npc")
monster_spawns.visual_stores["npc"] = npc_spawns
from services.actor_range_migration import apply as migrate_actor_range
migrate_actor_range(monsters, npcs)
from services.actor_range_migration import apply_attack_reach
apply_attack_reach(weapons, monsters, npcs)
animation_speed_scaling = AnimationSpeedScalingStore(ROOT)
items = EconomyCatalog(ROOT, weapons)
skills = SkillsCatalog(ROOT)
economy_inventory = EconomyInventory(items.database, capacity=30)
try:
    items.initialize()
except (OSError, ValueError, TypeError, RuntimeError) as error:
    print(f'[game1][items] Catalog export failed; repair Items before Runtime Build: {error}', flush=True)
try:
    skills.database.migrate()
    skills.export()
    skills.verify()
except Exception as error:
    import traceback
    print(f'[game1][skills] Catalog initialization failed; repair Skills before Runtime Build: {error}', flush=True)
    traceback.print_exc()
options_store = OptionsStore(ROOT, atlases=shared_atlases)
timelines = TimelineStore(ROOT, store, animations, monsters, monster_animations)
locations = LocationStore(ROOT, run_location_authoring_bridge)
location_assets = LocationAssetStore(ROOT, atlases=shared_atlases)
from services.gameplay_icon_runtime import export as export_gameplay_icons
try:
    export_gameplay_icons(location_assets.atlases)
except (ValueError, OSError, KeyError, TypeError, RuntimeError) as error:
    # Keep authoring accessible so an unavailable assigned atlas can be reset.
    # Runtime preflight rejects the stale projection instead of shipping it.
    print(f'[game1][interface] Gameplay icon export failed; repair Interface / Icons before Runtime Build: {error}', flush=True)
location_collision_authoring = LocationCollisionAuthoring(location_assets, run_location_collision_bridge)
# Weapon and Arrow atlases are consumers of the ONE shared published atlas catalog.
# Switching a variant updates authoring only; Sync Studio remains an explicit action.
mnpc_lod = MnpcLodResource(ROOT, monsters, npcs, npc_equipment, weapons, location_assets.atlases,
    animations={"monster": monster_animations, "npc": npc_animations})
from services.mnpc_lod_runtime import export as export_mnpc_runtime, affects_runtime as mnpc_runtime_mutation
export_mnpc_runtime(mnpc_lod)
location_asset_sync_history = LocationAssetSyncHistory(ROOT, database=asset_audit_repository)
place_registry = LocationPlaceRegistry(location_assets, PlaceRevisionStore(ROOT), run_place_registry_bridge)
location_instance_manager = LocationInstanceManager(location_assets, run_location_instance_bridge)
lod_manager = LocationLodManager(location_assets, place_registry)
real_estate = RealEstateStore(ROOT, location_assets=location_assets)
from socket_volume_store import SocketVolumeStore
socket_volumes = SocketVolumeStore(ROOT, {"real_estate": real_estate, "location_assets": location_assets})
house_collision_authoring = LocationCollisionAuthoring(real_estate, run_location_collision_bridge, domain='house')
npc_atlas_sources = NpcAtlasSources(npcs, monsters, weapons, location_assets, real_estate)
real_estate_placements = RealEstatePlacementStore(ROOT, real_estate)
real_estate.placement_store = real_estate_placements
lod_manager.houses = real_estate
lod_manager.house_placements = real_estate_placements
real_estate_publications = RealEstatePublicationJobs(
    real_estate, on_succeeded=asset_replacement_audit.sync_all,
    status_file=ROOT / '.control-center' / 'real-estate-publication-results.json')
deco_layouts = DecoLayoutStore(ROOT)
character_identity = CharacterIdentityService(ROOT, store, animations)
real_estate_studio_sync = RealEstateStudioSync(real_estate, run_model_load_bridge)
studio_asset_sync = StudioAssetSyncService(
    characters=store, weapons=weapons, arrows=arrows, monsters=monsters, npcs=npcs,
    load_model=run_model_load_bridge,
)


def npc_place_spawn(payload: dict):
    # The Studio authoring preview needs the same published rig/textures that the
    # runtime will clone. Synchronize it before starting the viewport gesture.
    slug = str(payload.get("monsterSlug") or "").strip().lower()
    if not npc_spawns.readiness(slug)["ready"]:
        return npc_spawns.place(payload)  # Preserve the store's readiness error.
    studio_asset_sync.sync_monster_to_studio(slug, kind="npc")
    return npc_spawns.place(payload)


def npc_register_spawn(payload: dict):
    slug = str(payload.get("monsterSlug") or "").strip().lower()
    studio_asset_sync.sync_monster_to_studio(slug, kind="npc")
    return npc_spawns.register(payload)


def publication_config():
    creator_type = str(os.environ.get("roblox_creator_type") or os.environ.get("ROBLOX_CREATOR_TYPE") or "").strip().lower()
    creator_id = str(os.environ.get("roblox_creator_id") or os.environ.get("ROBLOX_CREATOR_ID") or "").strip()
    api_key = str(os.environ.get("roblox_open_cloud_api_key") or os.environ.get("ROBLOX_OPEN_CLOUD_API_KEY") or "").strip()
    return {
        "configured": bool(api_key and creator_type in {"user", "group"} and creator_id.isdigit()),
        "creatorType": creator_type,
        "creatorId": creator_id,
        "apiKeyConfigured": bool(api_key),
    }


def publication_credentials(description: str = ""):
    config = publication_config()
    if not config["configured"]:
        raise ValueError(
            "open cloud publication is not configured. set roblox_open_cloud_api_key, roblox_creator_type and roblox_creator_id in .env.local"
        )
    return {
        "apiKey": str(os.environ.get("roblox_open_cloud_api_key") or os.environ.get("ROBLOX_OPEN_CLOUD_API_KEY") or "").strip(),
        "creatorType": config["creatorType"],
        "creatorId": config["creatorId"],
        "description": description,
    }


try:
    SoundMixer(ROOT, sounds.lock).export()
except (OSError, ValueError, TypeError) as exc:
    print(f'[sound mixer] Export failed; correct manifest before Runtime build: {exc}')
native_layers = NativeLayerCatalog(ROOT)


def sync_character_animation_projections():
    animations.reconcile_character_profiles()
    native_layers.export_runtime(publication_config())


store.after_export = sync_character_animation_projections
try:
    native_layers.export_runtime(publication_config())
except Exception as exc:
    # Never leave a previously generated active registry after failed startup validation.
    from services.native_layer_runtime import write_actor_runtime, write_player_runtime
    write_actor_runtime(ROOT, {})
    write_player_runtime(ROOT, {"layers": {}, "curves": {}})
    print(f"[native layers] Runtime export disabled: {exc}")

sound_timelines = SoundTimelines(ROOT, sounds, monsters, timelines, publication_config, native_layers)
try:
    for warning in sound_timelines.export(): print('[sound timelines] ' + warning)
except Exception as exc:
    sound_timelines.write_runtime({})
    print(f'[sound timelines] Runtime export disabled: {exc}')

sound_environment = SoundEnvironment(ROOT, sounds, publication_config)
try:
    for warning in sound_environment.export(): print('[sound environment] ' + warning)
except Exception as exc:
    sound_environment.write_runtime({'zones':{},'events':{},'cues':{},'sourceDigest':''})
    print(f'[sound environment] Runtime export disabled: {exc}')

from services.quest_dialog_catalog import QuestDialogCatalog
localization = LocalizationCatalog(ROOT)
try:
    localization.initialize()
except (OSError, ValueError, RuntimeError) as error:
    print(f'[game1][localization] PostgreSQL initialization/export failed: {error}', flush=True)
quest_dialogs = QuestDialogCatalog(ROOT, localization.snapshot,
                                    role_localization=localization, npc_spawns=npc_spawns)

# Application composition root for read-only HTTP adapters. Built once, not per request.
READ_SOURCES = MappingProxyType({
    "localization": localization,
    "quest_dialogs": quest_dialogs,
    "items": items,
    "skills": skills,
    "fish_species": lambda: fish_species.load(ROOT),
    "sounds": sounds,
    "sound_timelines": sound_timelines,
    "characters": store, "animations": animations, "character_components": character_components, "armor": armor, "character_assemblies": character_assemblies, "character_publications": character_publications,
    "weapons": weapons, "arrows": arrows, "monsters": monsters, "monster_animations": monster_animations,
    "npc_atlas_sources": npc_atlas_sources,
    "npcs": npcs, "npc_animations": npc_animations, "npc_equipment": npc_equipment,
    "location_assets": location_assets, "location_asset_sync_history": location_asset_sync_history,
    "place_registry": place_registry, "location_instance_manager": location_instance_manager, "lod_manager": lod_manager, "mnpc_lod": mnpc_lod,
    "asset_replacement_audit": asset_replacement_audit, "real_estate": real_estate,
    "real_estate_placements": real_estate_placements,
    "real_estate_publications": real_estate_publications, "npc_spawns": npc_spawns,
    "monster_spawns": monster_spawns, "animation_speed_scaling": animation_speed_scaling,
    "options": options_store, "timelines": timelines, "locations": locations,
    "publication_config": publication_config,
    "native_layers": native_layers,
    "native_layer_profiles": lambda: catalog_profiles(ROOT, allow_incomplete=True),
    "kanban": kanban_store,
    "socket_volumes": socket_volumes,
})


# Explicit application dependencies for write-side domain routes. Routes do not
# import host_agent or instantiate production stores, so unit tests can replace
# these with in-memory fakes without touching SQLite, Roblox, or the filesystem.
WRITE_SOURCES = MappingProxyType({
    "quest_dialogs": quest_dialogs,
    "items": items,
    "skills": skills,
    "animation_speed_scaling": animation_speed_scaling,
    "kanban": kanban_store,
    "socket_volumes": socket_volumes,
    "animations": animations,
    "character_identity": character_identity,
    "character_components": character_components,
    "armor": armor, "character_assemblies": character_assemblies, "character_publications": character_publications,
    "choose_animation_folder": choose_animation_folder,
    "choose_character_animation_file": choose_character_animation_file,
    "choose_character_fbx": choose_character_fbx,
    "choose_character_atlas": choose_character_atlas,
    "choose_location_asset_fbx": choose_location_asset_fbx,
    "choose_location_asset_texture": choose_location_asset_texture,
    "choose_real_estate_fbx": choose_real_estate_fbx,
    "choose_real_estate_texture": choose_real_estate_texture,
    "real_estate": real_estate, "house_collision_authoring": house_collision_authoring,
    "real_estate_placements": real_estate_placements,
    "capture_house_placement": capture_house_placement,
    "preview_house_placement": preview_house_placement,
    "bulk_house_placements": bulk_house_placements,
    "anchor_house_placements": anchor_house_placements,
    "real_estate_publications": real_estate_publications,
    "sync_real_estate_to_studio": real_estate_studio_sync.sync,
    "choose_monster_fbx": choose_monster_fbx,
    "choose_monster_textures": choose_monster_textures,
    "choose_weapon_fbx": choose_weapon_fbx,
    "choose_weapon_textures": choose_weapon_textures,
    "deco_layouts": deco_layouts,
    "location_assets": location_assets, "location_collision_authoring": location_collision_authoring,
    "location_asset_sync_history": location_asset_sync_history,
    "asset_replacement_audit": asset_replacement_audit,
    "sync_location_assets_to_studio": run_deco_refresh_bridge,
    "place_registry": place_registry, "location_instance_manager": location_instance_manager, "lod_manager": lod_manager, "mnpc_lod": mnpc_lod,
    "locations": locations,
    "sounds": sounds,
    "sound_timelines": sound_timelines,
    "monster_animations": monster_animations,
    "monster_spawns": monster_spawns,
    "monsters": monsters,
    "npc_animations": npc_animations,
    "npc_equipment": npc_equipment,
    "npc_atlas_sources": npc_atlas_sources,
    "npc_place_spawn": npc_place_spawn,
    "npc_register_spawn": npc_register_spawn,
    "npc_spawns": npc_spawns,
    "npcs": npcs,
    "options_store": options_store,
    "publication_credentials": publication_credentials,
    "native_layers": native_layers,
    "publication_config": publication_config,
    "request_active_studio_save": request_active_studio_save,
    "run_timeline_editor_bridge": run_timeline_editor_bridge,
    "store": store,
    "sync_character_to_studio": studio_asset_sync.sync_character_to_studio,
    "sync_monster_to_studio": studio_asset_sync.sync_monster_to_studio,
    "sync_weapon_to_studio": studio_asset_sync.sync_weapon_to_studio,
    "timelines": timelines,
    "weapons": weapons,
    "arrows": arrows,
    "sync_arrow_to_studio": studio_asset_sync.sync_arrow_to_studio,
    "write_animation_export": write_animation_export,
})


def read_host_info():
    return {
        "build": control_agent_build, "project": "game1", "projectRoot": str(ROOT),
        "db": str(store.db), "publication": publication_config(),
    }


class Handler(BaseHTTPRequestHandler):
    def out(self, status, obj):
        body = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def auth(self):
        return self.headers.get("X-Control-Token") == token

    def body(self):
        length = int(self.headers.get("Content-Length", "0"))
        return json.loads(self.rfile.read(length) or b"{}")

    def parsed(self):
        return urlparse(self.path)

    def do_GET(self):
        if not self.auth():
            return self.out(401, {"error": "unauthorized"})
        status, payload = dispatch_read_request(self.parsed(), READ_SOURCES, read_host_info)
        return self.out(status, payload)

    def do_POST(self):
        path = self.parsed().path
        if path.startswith(economy_runtime.PREFIX):
            secret = os.environ.get("GAME1_ECONOMY_RUNTIME_TOKEN", "")
            supplied = self.headers.get("Authorization", "")
            if (self.command != "POST" or self.client_address[0] != "127.0.0.1" or not secret
                    or not hmac.compare_digest(supplied.encode(), ("Bearer " + secret).encode())):
                return self.out(401, {"error": "unauthorized"})
            try:
                if not 0 < int(self.headers.get("Content-Length", "0")) <= 32768:
                    return self.out(413, {"error": "invalid economy payload size"})
                status, result = economy_runtime.dispatch(path, self.body(), economy_inventory)
                return self.out(status, result)
            except ValueError as error:
                return self.out(400, {"error": str(error)})
            except Exception:
                import traceback
                traceback.print_exc()
                return self.out(503, {"error": "economy_unavailable"})
        if not self.auth():
            return self.out(401, {"error": "unauthorized"})
        try:
            if self.server.stale_for_build(path):
                return self.out(409, {"error": "Host Agent code changed. Wait for the reload, then run Scan Place and Preflight again."})
            if path == '/api/monster-evolution' and not 0 < int(self.headers.get('Content-Length', '0')) <= 1024 * 1024:
                return self.out(413, {'error': 'Tint profile request exceeds 1 MiB or is empty'})
            if path == '/api/sounds/register' and not 0 < int(self.headers.get('Content-Length', '0')) <= 28 * 1024 * 1024:
                return self.out(413, {'error': 'WAV request too large or empty'})
            if path == '/api/interface-icons/import' and not 0 < int(self.headers.get('Content-Length', '0')) <= 6 * 1024 * 1024:
                return self.out(413, {'error': 'atlas request too large or empty'})
            if path.startswith('/api/animations/native-layers/') and not 0 < int(self.headers.get('Content-Length', '0')) <= 16 * 1024 * 1024:
                return self.out(413, {'error': 'native layer request too large or empty'})
            status, payload = dispatch_write_request(path, self.body, WRITE_SOURCES)
            if status < 300 and mnpc_runtime_mutation(path):
                export_mnpc_runtime(mnpc_lod)
        except Exception:
            import traceback
            traceback.print_exc()
            return self.out(500, {"error": "Host Agent failed to process the request; check its console log"})
        return self.out(status, payload)

    def do_PUT(self):
        # Same authenticated authoring route, explicit idempotent binding operation.
        return self.do_POST()

    def do_DELETE(self):
        if not self.auth():
            return self.out(401, {"error": "unauthorized"})
        path = self.parsed().path
        status, payload = dispatch_delete_request(path, self.body, WRITE_SOURCES)
        if status < 300 and mnpc_runtime_mutation(path):
            export_mnpc_runtime(mnpc_lod)
        return self.out(status, payload)

    def log_message(self, fmt, *args):
        print("[host-agent]", fmt % args)


if __name__ == "__main__":
    print(f"[game1] control agent http://127.0.0.1:{port} · {ROOT}")
    with AgentServer(("127.0.0.1", port), Handler, STARTUP_SOURCES) as server:
        if sys.argv[1:] == ["--worker"]:
            server.serve_worker(lambda: not (real_estate_publications.has_active_work()
                                             or character_publications.has_active_work()))
        else:
            server.serve_forever()
