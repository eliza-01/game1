"""Dispatch world writes and handle local world settings and state."""
from . import write_atlases, write_location_assets, write_location_studio, write_lod


def route(path, body, deps):
    for handler in (write_lod.route, write_location_studio.route, write_atlases.route, write_location_assets.route):
        result = handler(path, body, deps)
        if result is not None:
            return result

    if path == '/api/options/hud-controls':
        from services.hud_control_settings import HudControlsConflict
        try:
            return 200, deps['options_store'].update_hud_controls(body())
        except HudControlsConflict as error:
            return 409, {'error': str(error)}
        except (ValueError, OSError, TypeError) as error:
            return 400, {'error': str(error)}

    if not path.startswith(('/api/npc-spawns', '/api/monster-spawns', '/api/options', '/api/locations', '/api/timelines')):
        return None

    locations = deps["locations"]
    monster_spawns = deps["monster_spawns"]
    npc_place_spawn = deps["npc_place_spawn"]
    npc_register_spawn = deps["npc_register_spawn"]
    npc_spawns = deps["npc_spawns"]
    options_store = deps["options_store"]
    run_timeline_editor_bridge = deps["run_timeline_editor_bridge"]
    timelines = deps["timelines"]

    npc_spawn_actions = {
        "/api/npc-spawns/identity": lambda body: npc_spawns.save_npc_identity(body),
        "/api/npc-spawns/place": lambda body: npc_place_spawn(body),
        "/api/npc-spawns/register": lambda body: npc_register_spawn(body),
        "/api/npc-spawns/select": lambda body: npc_spawns.select(body),
        "/api/npc-spawns/delete": lambda body: npc_spawns.delete(body),
        "/api/npc-spawns/restore": lambda body: npc_spawns.restore(),
        "/api/npc-spawns/validate": lambda body: npc_spawns.validate(),
    }

    if path in npc_spawn_actions:
        try:
            return 200, npc_spawn_actions[path](body())
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/monster-spawns/select":
        try:
            return 200, monster_spawns.select(body())
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/monster-spawns/database-delete":
        try:
            return 200, monster_spawns.database_delete(body())
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/monster-spawns/database-update":
        try:
            return 200, monster_spawns.database_update(body())
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/monster-spawns/studio-apply":
        try:
            return 200, monster_spawns.studio_apply(body())
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/options/camera-draft":
        try:
            return 200, options_store.preview_camera(body())
        except (ValueError, OSError, TypeError) as error:
            return 400, {"error": str(error)}

    if path == "/api/options/ui-presentation-draft":
        try:
            return 200, options_store.preview_ui(body())
        except (ValueError, OSError, TypeError) as error:
            return 400, {"error": str(error)}

    if path == "/api/options/health-ui-draft":
        try:
            return 200, options_store.preview_health_ui(body())
        except (ValueError, OSError, TypeError) as error:
            return 400, {"error": str(error)}

    if path == "/api/options":
        try:
            return 200, options_store.authoring_options(options_store.update(body()))
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/locations/capture":
        try:
            return 200, locations.capture(body())
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/locations/register":
        try:
            result = locations.register(body())
            if deps.get("sounds") and deps.get("publication_config"):
                from api.sounds import refresh_environment
                result["soundWarnings"] = refresh_environment(deps)
            return 200, result
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/locations/select":
        try:
            return 200, locations.select(body())
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/locations/restore":
        try:
            return 200, locations.restore()
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/locations/delete":
        try:
            result = locations.delete(body())
            if deps.get("sounds") and deps.get("publication_config"):
                from api.sounds import refresh_environment
                result["soundWarnings"] = refresh_environment(deps)
            return 200, result
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/locations/validate":
        try:
            return 200, locations.validate()
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/timelines/open":
        try:
            payload = body()
            session = timelines.begin_editor_session(str(payload.get("clipId") or ""))
            studio = run_timeline_editor_bridge(session, session["eventCatalog"])
            duration = float(studio.get("duration") or 0)
            if duration > 0:
                timelines.update_editor_state({"sessionId": session["sessionId"], "action": "ready", "duration": duration})
            return 200, {"session": timelines.editor_state(session["sessionId"]), "studio": studio}
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/timelines/editor-event":
        try:
            return 200, timelines.update_editor_state(body())
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/timelines/save":
        try:
            return 200, timelines.save(body())
        except Exception as error:
            return 400, {"error": str(error)}

    return None
