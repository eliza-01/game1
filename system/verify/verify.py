from pathlib import Path
import sys

from validators.actor_runtime import check_actor_runtime_contracts
from validators.combat_foundation import check_combat_foundation
from validators.hitbox_runtime import check_hitbox_runtime
from validators.studio_character_bridge import check_studio_character_bridge
from validators.studio_plugin_manifest import check_studio_plugin_manifest
from validators.registered_attack_clips import check_registered_attack_clips
from validators.deco_studio import check_deco_studio
from validators.environment_bounce import check_environment_bounce
from validators.location_authoring import check_location_authoring
from validators.location_assets import check_location_assets_core
from validators.location_asset_categories import check_location_asset_categories
from validators.location_asset_variants import check_location_asset_variants
from validators.location_texture_sync import check_location_texture_sync
from validators.attack_timelines import check_attack_timelines
from validators.authoring_tooling import check_authoring_tooling
from validators.death_runtime import check_death_runtime
from validators.studio_debug import check_studio_debug
from validators.animations import check_animation_scaling, check_character_animation, check_manual_animation_reimport
from validators.characters import (
    check_character_manifest, check_character_rig, check_character_publication,
    check_character_identity, check_character_starting_stats,
)
from validators.weapons import check_weapon_registration, check_weapon_attack_movement
from validators.combat_contact import check_combat_contact_contracts
from validators.monsters import check_monster_contracts
from validators.project_layout import check_project_identity, check_project_layout
from validators.source_only import check_source_only_contract
from validators.atlas_independence import check_atlas_independence
from validators.kanban_integrity import check_kanban_integrity

ROOT = Path(__file__).resolve().parents[2]
errors = []


def err(message: str) -> None:
    errors.append(message)


# Mixer manifest is the only authored gain configuration; fail stale exports.
import threading
sys.path.insert(0, str(ROOT / 'system/control-center'))
try:
    from services.sound_mixer import SoundMixer, compiled, RUNTIME
    if (ROOT / RUNTIME).read_text(encoding='utf-8') != compiled(SoundMixer(ROOT, threading.RLock()).load()):
        err('SoundMixerData does not match sound-mixer.json; restart Control Center to regenerate')
except (OSError, ValueError, TypeError, KeyError) as exc:
    err(f'Sound mixer verification failed: {exc}')
finally:
    sys.path.pop(0)

# Item definitions are authored once; the generated catalog must match.
sys.path.insert(0, str(ROOT / 'system/control-center'))
try:
    from services.item_catalog import ItemCatalog
    from services import equipment_grade_policy
    equipment_grade_policy.verify(ROOT)
    ItemCatalog(ROOT).verify()
    from character_core.armor_equipment_export import verify_catalog
    verify_catalog(ROOT)
    from mechanics import gathering, wood_carry, fishing, enchant, day_night, ore, entrances
    enchant.verify(ROOT)
    day_night.verify(ROOT)
    fishing.verify(ROOT)
    gathering.verify(ROOT)
    ore.verify(ROOT)
    entrances.verify(ROOT)
    wood_carry.verify(ROOT)
    from mechanics import settings as fireplace_settings
    fireplace_settings.verify(ROOT)
except (OSError, ValueError, TypeError) as exc:
    err(f'Item catalog / mechanics verification failed: {exc}')
finally:
    sys.path.pop(0)

# Environment profiles are linked by ID, never by copied zone geometry or files.
sys.path.insert(0, str(ROOT / 'system/control-center'))
try:
    from services.sound_environment import SoundEnvironment, source_digest, RUNTIME as ENV_RUNTIME, SLOTS, EVENTS, PROGRESSION_EVENTS
    from services import sound_materials, sound_combat, sound_equipment, sound_interactions, sound_fishing, sound_asset_loops
    import re, json
    env=SoundEnvironment(ROOT, None, None)
    authored, zones=env.load(),env.zones()
    runtime=(ROOT/ENV_RUNTIME).read_text(encoding='utf-8')
    match=re.search(r"\[(=+)\[(.*)\]\1\]",runtime,re.S)
    compiled_env=json.loads(match.group(2)) if match else {}
    if compiled_env.get('sourceDigest') != source_digest(authored,zones):
        err('SoundEnvironmentData stale or disabled; restart Control Center and inspect environment warnings')
    else:
        for profile in authored['zones'].values(): env.normalize_zone(profile)
        if sound_materials.category_overrides(compiled_env.get('materialCategories',{})) != sound_materials.category_overrides(authored.get('materialCategories',{})):
            err('SoundEnvironmentData material categories stale or invalid')
        cues=compiled_env['cues']
        references=[p[slot] for p in compiled_env['zones'].values() for slot in SLOTS if slot in p]+list(compiled_env['events'].values())
        for event,ref in compiled_env['events'].items():
            if event not in EVENTS or ref != event+'|'+authored['events'].get(event,'') or (event in ('waterenter','waterexit') and cues.get(ref,{}).get('event') != event):
                err('SoundEnvironmentData invalid environment event cue')
        authored_equipment=sound_equipment.normalize(authored.get('equipment',{}))
        if 'weaponSwitch' in compiled_env: err('SoundEnvironmentData obsolete weapon switch bank')
        for event,kind,ref in sound_equipment.entries(compiled_env.get('equipment',{})):
            references.append(ref)
            if ref != event+'|'+authored_equipment.get(event,{}).get(kind,'') or cues.get(ref,{}).get('event') != event:
                err('SoundEnvironmentData invalid equipment cue')
        contact=compiled_env.get('materials',{})
        authored_contact=sound_materials.normalize(authored.get('materials',{}))
        if set(contact) & set(sound_materials.LEGACY):
            authored_contact=sound_materials.validated(authored.get('materials',{}))
        for source, rows in sound_materials.validated(contact).items():
            for family, ref in rows.items():
                references.append(ref)
                if ref != 'step|' + authored_contact.get(source,{}).get(family,'') or cues.get(ref,{}).get('event') != 'step':
                    err('SoundEnvironmentData invalid contact cue')
        authored_hits={(mode,source,family):group for mode,source,family,group in sound_combat.entries(authored.get('combat',{}))}
        authored_hits.update({(mode,source,family):group for mode,source,family,group in sound_combat.entries(authored.get('combat',{}),legacy=True)})
        if set(compiled_env.get('combat',{})) - set(sound_combat.MODES):
            err('SoundEnvironmentData obsolete combat profiles; restart Control Center')
        for mode,source,family,ref in sound_combat.entries(compiled_env.get('combat',{}),legacy=True):
            references.append(ref)
            if ref != 'hit|' + authored_hits.get((mode,source,family),'') or cues.get(ref,{}).get('event') != 'hit':
                err('SoundEnvironmentData invalid combat contact cue')
        for bank,namespace,actions in (('interactions','interaction',sound_interactions.ACTIONS),
                                       ('progression','progression',PROGRESSION_EVENTS),
                                       ('fishing','fishing',sound_fishing.ACTIONS),
                                       ('assetLoops','asset-loop',sound_asset_loops.ACTIONS)):
            bindings = compiled_env.get(bank,{})
            for event,ref in bindings.items():
                references.append(ref)
                saved = authored.get(bank,{}).get(event,{})
                cue = cues.get(ref,{})
                if event not in actions or ref != namespace+'|'+event or cue.get('event') != event or cue.get('group') != saved.get('group') or saved.get('volume') == 0:
                    err('SoundEnvironmentData invalid '+bank+' cue')
                if bank == 'assetLoops' and 'distance' in saved and any(variant.get('distance') != saved['distance'] for variant in cue.get('variants', [])):
                    err('SoundEnvironmentData invalid asset loop distance')
        if set(references)!=set(cues): err('SoundEnvironmentData cue references mismatch')
        if not set(compiled_env['zones']).issubset(zones): err('SoundEnvironmentData contains unknown zone')
        if runtime!=env.compiled(compiled_env): err('SoundEnvironmentData invalid generated format')
except (OSError,ValueError,TypeError,KeyError,AttributeError) as exc:
    err(f'Sound environment verification failed: {exc}')
finally:
    sys.path.pop(0)

# Socket registry must be the exact projection of the saved authoring manifest.
# Checking this before Rojo starts catches stale generated source on disk.
import json
sys.path.insert(0, str(ROOT / 'system/control-center'))
try:
    from socket_volume_store import SocketVolumeStore, read_document
    socket_data = read_document(ROOT / 'assets/manifests/socket-volumes.json')
    if (ROOT / 'src/shared/world/SocketVolumeRegistry.luau').read_text(encoding='utf-8') != SocketVolumeStore._compiled(socket_data):
        err('SocketVolumeRegistry does not match socket-volumes.json; restart Control Center to regenerate')
except (OSError, ValueError, KeyError) as exc:
    err(f'Socket volume registry verification failed: {exc}')
finally:
    sys.path.pop(0)

# M679: the atlas is compiled into the already-used client icon data module.
try:
    import re
    client_path = json.loads((ROOT / 'default.project.json').read_text(encoding='utf-8'))['tree']['StarterPlayer']['StarterPlayerScripts']['Game1Client']['$path']
    sys.path.insert(0, str(ROOT / 'system/control-center'))
    from services.gameplay_icon_runtime import render
    registry = (ROOT / client_path / 'HudIconArt.luau').read_text(encoding='utf-8')
    match = re.search(r'Image = "(?:rbxassetid://([1-9][0-9]*))?"', registry)
    if not match or registry != render(ROOT, match.group(1) or ''):
        err('HudIconArt atlas projection mismatch; restart Control Center to regenerate')
    if (ROOT / 'src/shared/interface/GameplayIconRegistry.luau').exists():
        err('Obsolete standalone GameplayIconRegistry source')
except (OSError, ValueError, KeyError, TypeError) as exc:
    err(f'Gameplay atlas Rojo mapping verification failed: {exc}')
finally:
    if sys.path[0] == str(ROOT / 'system/control-center'):
        sys.path.pop(0)

# M667: permit Edit capture even if an identity is missing; compiled Runtime blocks it.
sys.path.insert(0, str(ROOT / 'system/control-center'))
try:
    from services.hitbox_asset_registry import inventory
    hitbox_inventory = inventory(ROOT)
    print('hitbox identity inventory:', hitbox_inventory)
    if hitbox_inventory['missing']:
        print('Studio Edit capture required before Runtime build:', ', '.join(hitbox_inventory['missing']))
except (OSError, ValueError, KeyError) as exc:
    err(f'Hitbox registry verification failed: {exc}')
finally:
    sys.path.pop(0)

# M165: project identity is checked before archetype data for stable diagnostics.
check_project_identity(ROOT, err)

archetypes, active_id = check_character_manifest(ROOT, err)

# M165: project layout, forbidden legacy references, and runtime inventory.
check_project_layout(ROOT, err)

# Detect missing Rojo modules during ordinary verify, before running install.ps1.
check_studio_plugin_manifest(ROOT, err)

(attack_text, damage_resolver_text, attack_timeline_text, attack_timeline_data_text) = check_combat_foundation(ROOT, err)

character_service_text, rig_text = check_character_rig(ROOT, err)

hitbox_implementation_text = check_hitbox_runtime(ROOT, err)

plugin_text, host_agent_text = check_studio_character_bridge(ROOT, err)

schema_text, ui, js, character_js_text = check_character_publication(
    ROOT, err, host_agent_text=host_agent_text, plugin_text=plugin_text, archetypes=archetypes,
)


(
    animation_store_text, animation_registry_text, controller_runtime,
    client_init_text, attack_controller_text, movement_runtime, js_text,
) = check_character_animation(
    ROOT, err, schema_text=schema_text, ui=ui, js=js, character_service_text=character_service_text,
)

check_character_identity(ROOT, err, schema_text=schema_text, ui=ui, host_agent_text=host_agent_text, js_text=js_text)

stats_config_text, stats_service_text, movement_config_text = check_weapon_registration(
    ROOT, err, schema_text=schema_text, ui=ui, host_agent_text=host_agent_text,
    plugin_text=plugin_text, rig_text=rig_text, character_service_text=character_service_text,
    attack_text=attack_text, controller_runtime=controller_runtime,
    attack_controller_text=attack_controller_text, client_init_text=client_init_text,
)

server_init_text = check_studio_debug(
    ROOT, err, plugin_text=plugin_text,
    stats_service_text=stats_service_text, client_init_text=client_init_text,
)


# m12 shared animation-speed scaling: gameplay stat -> playback percentage
check_animation_scaling(
    ROOT, err, ui=ui, host_agent_text=host_agent_text, character_js_text=character_js_text,
    animation_registry_text=animation_registry_text, attack_timeline_text=attack_timeline_text,
)


monster_sources = check_monster_contracts(
    ROOT, err, schema_text=schema_text, host_agent_text=host_agent_text,
    plugin_text=plugin_text, ui=ui, server_init_text=server_init_text,
    stats_config_text=stats_config_text, stats_service_text=stats_service_text,
    animation_store_text=animation_store_text,
)

character_service_text = check_death_runtime(
    ROOT, err, animation_store_text=animation_store_text,
    monster_sources=monster_sources, damage_resolver_text=damage_resolver_text,
)

check_registered_attack_clips(ROOT, err, attack_timeline_data_text=attack_timeline_data_text)

check_character_starting_stats(ROOT, err, character_service_text=character_service_text, stats_service_text=stats_service_text)

studio_plugin_text = check_manual_animation_reimport(
    ROOT, err, animation_store_text=animation_store_text,
    character_js_text=character_js_text, host_agent_text=host_agent_text,
)

check_weapon_attack_movement(ROOT, err, host_agent_text=host_agent_text)

check_actor_runtime_contracts(
    ROOT, err, monster_attributes_text=monster_sources.attributes_text,
    monster_runtime_text=monster_sources.runtime_text,
)

check_combat_contact_contracts(
    ROOT, err, damage_resolver_text=damage_resolver_text,
    hitbox_implementation_text=hitbox_implementation_text,
)

index_m35_text, studio_bridge_m35_text = check_attack_timelines(
    ROOT, err, attack_timeline_text=attack_timeline_text,
    attack_timeline_data_text=attack_timeline_data_text,
    studio_plugin_text=studio_plugin_text, host_agent_text=host_agent_text,
)


check_authoring_tooling(ROOT, err)


check_location_authoring(
    ROOT, err, index_text=index_m35_text, host_agent_text=host_agent_text,
    studio_bridge_text=studio_bridge_m35_text, studio_plugin_text=studio_plugin_text,
)

location_assets = check_location_assets_core(
    ROOT, err, host_agent_text=host_agent_text, studio_plugin_text=studio_plugin_text,
)

check_deco_studio(
    ROOT, err, sources=location_assets, host_agent_text=host_agent_text,
    studio_plugin_text=studio_plugin_text,
)

check_location_asset_variants(
    ROOT, err, sources=location_assets, host_agent_text=host_agent_text,
    studio_plugin_text=studio_plugin_text,
)

environment_asset_service_text, install_plugin_text = check_environment_bounce(
    ROOT, err, sources=location_assets, host_agent_text=host_agent_text,
    studio_plugin_text=studio_plugin_text,
)

check_atlas_independence(ROOT, err)

check_location_texture_sync(
    ROOT, err, sources=location_assets,
    environment_asset_service_text=environment_asset_service_text,
)

# M164: M52/M53 source-only invariants now live in one read-only validator.
check_source_only_contract(
    ROOT, err,
    location_asset_store_text=location_assets.store_text,
    deco_assets_js_text=location_assets.assets_js,
    host_agent_text=host_agent_text,
    character_js_text=character_js_text,
    ui_html=ui,
)

# M171: collect M54/M55/M128 diagnostics before the single CLI exit boundary.
check_location_asset_categories(
    ROOT, err, sources=location_assets, character_js_text=character_js_text,
    studio_plugin_text=studio_plugin_text, install_plugin_text=install_plugin_text,
)

# Keep the Kanban documentation visible to the normal verify.py gate.
# A single stale spec SHA otherwise breaks the entire Kanban web/API list.
check_kanban_integrity(ROOT, err)

if errors:
    print("verify failed")
    for item in errors:
        print(" -", item)
    sys.exit(1)

print("verify ok · game1 m55 Buildings + synchronized Location Asset category context passed")
print("registered character archetypes:", len(archetypes))
print("active character archetype:", active_id or "none")
print("race pool: human")
print("gender pool: male, female")
print("canonical place: place/game1.rbxl")
