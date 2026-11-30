"""Animation binding and publication write operations. No HTTP, persistence, or Studio ownership.

Dependencies are supplied by the composition root; unhandled paths return None.
"""
from urllib.parse import unquote

# Claim must negotiate the authoring evidence protocol before leasing a job.
NATIVE_LAYER_WORKER_PROTOCOL = 3


def route(path, body, deps):
    if not path.startswith(('/api/animation-speed-scaling', '/api/animations', '/api/monster-animations', '/api/npc-animations', '/api/npc-animation-bindings', '/api/monster-animation-bindings', '/api/animation-bindings',)):
        return None

    def out(status, payload):
        return status, payload

    if path.startswith("/api/animations/native-layers/"):
        try:
            action = path.rsplit('/', 1)[-1]
            service = deps["native_layers"]
            config = deps["publication_config"]()
            if action == "claim":
                payload = body()
                if not isinstance(payload, dict) or type(payload.get("workerProtocol")) is not int or payload["workerProtocol"] != NATIVE_LAYER_WORKER_PROTOCOL:
                    return out(409, {"error": f"Native Layers worker protocol mismatch; reinstall Game1Bridge and reopen Studio (requires protocol {NATIVE_LAYER_WORKER_PROTOCOL})"})
                return out(200, service.claim(config))
            payload = body()
            if action == "settings":
                return out(200, service.configure(payload, config))
            if action == "publish":
                return out(200, service.publish(payload, deps["publication_credentials"]()))
            if action == "verify":
                return out(200, service.verify(payload, config))
            if action == "release":
                return out(200, service.release(payload, config))
            return out(404, {"error": "unknown native layer action"})
        except Exception as error:
            return out(400, {"error": str(error)})
    if path == "/api/animations/native-layer-pilot":
        return out(410, {"error": "Layer Pilot retired; use Animations / Native Layers"})

    animation_speed_scaling = deps["animation_speed_scaling"]
    animations = deps["animations"]
    monster_animations = deps["monster_animations"]
    npc_animations = deps["npc_animations"]
    publication_credentials = deps["publication_credentials"]

    if path == "/api/animation-speed-scaling/custom":
        try:
            return out(200, animation_speed_scaling.save_custom(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/animation-speed-scaling":
        try:
            return out(200, animation_speed_scaling.update(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/animations/check-roblox-assets":
        try:
            credentials = publication_credentials()
            character = animations.check_manual_reimports(credentials)
            monster = monster_animations.check_manual_reimports(credentials)
            npc = npc_animations.check_manual_reimports(credentials)
            return out(200, {
                "schemaVersion": 1,
                "project": "game1",
                "requested": int(character.get("requested") or 0) + int(monster.get("requested") or 0) + int(npc.get("requested") or 0),
                "confirmed": int(character.get("confirmed") or 0) + int(monster.get("confirmed") or 0) + int(npc.get("confirmed") or 0),
                "pending": int(character.get("pending") or 0) + int(monster.get("pending") or 0) + int(npc.get("pending") or 0),
                "failed": int(character.get("failed") or 0) + int(monster.get("failed") or 0) + int(npc.get("failed") or 0),
                "character": character,
                "monster": monster,
                "npc": npc,
            })
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/monster-animations/scan":
        try:
            payload = body()
            return out(200, monster_animations.scan_folder(str(payload.get("monsterSlug") or ""), str(payload.get("rootPath") or "")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/monster-animations/assign":
        try:
            payload = body()
            return out(200, monster_animations.assign_file(
                str(payload.get("monsterSlug") or ""), str(payload.get("sourcePath") or ""),
                str(payload.get("slot") or ""), int(payload.get("variant") or 0),
            ))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/npc-animations/connect":
        try:
            payload = body()
            if not isinstance(payload, dict):
                raise ValueError('expected an animation connection object')
            return out(200, npc_animations.connect_existing(
                payload.get('targetNpc'), payload.get('sourceNpc'), payload.get('bindingIds')))
        except (ValueError, TypeError) as error:
            return out(400, {"error": str(error)})

    if path == "/api/npc-animations/scan":
        try:
            payload = body()
            return out(200, npc_animations.scan_folder(str(payload.get("npcSlug") or ""), str(payload.get("rootPath") or "")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/npc-animations/assign":
        try:
            payload = body()
            return out(200, npc_animations.assign_file(
                str(payload.get("npcSlug") or ""), str(payload.get("sourcePath") or ""),
                str(payload.get("slot") or ""), int(payload.get("variant") or 0),
                str(payload.get("weaponSet") or "1hs")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/animations/shared":
        try:
            payload = body()
            if not isinstance(payload, dict) or not isinstance(payload.get('enabled'), bool):
                raise ValueError('expected bindingId and boolean enabled')
            return out(200, animations.set_shared(str(payload.get('bindingId') or ''), payload['enabled']))
        except (ValueError, TypeError) as error:
            return out(400, {'error': str(error)})

    if path == "/api/animations/preview":
        try:
            payload = body()
            return out(200, animations.preview_folder(str(payload.get("characterId") or ""), str(payload.get("rootPath") or "")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/animations/register-selected":
        try:
            payload = body()
            return out(200, animations.register_selected(str(payload.get("characterId") or ""), str(payload.get("rootPath") or ""), payload.get("items")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/animations/prepare-studio-sync":
        try:
            manifest = animations.export()  # Regenerate the Rojo-owned source of truth.
            clips = manifest.get('clips') or []
            return out(200, {'schemaVersion':1, 'exported':True,
                             'registryPath':'src/shared/character/CharacterAnimationRegistry.luau',
                             'clips':len(clips),
                             'publishedClips':sum(bool(c.get('assetId')) for c in clips),
                             'changedClips':sum(c.get('status')=='CHANGED' for c in clips),
                             'studioSynced':False, 'nextStep':'Connect or Sync Rojo in Roblox Studio, then restart Play'})
        except Exception as error:
            return out(400, {'error':str(error)})

    if path.startswith("/api/animations/") and path.endswith("/confirm-studio-replacement"):
        clip_id = unquote(path[len("/api/animations/"):-len("/confirm-studio-replacement")].strip("/"))
        try:
            payload = body()
            return out(200, animations.confirm_studio_replacement(
                clip_id,asset_id=str(payload.get('assetId') or ''),
                sha256=str(payload.get('sha256') or ''),
                attestation=payload.get('attested') is True))
        except Exception as error:
            return out(400, {'error':str(error)})

    if path.startswith("/api/animations/") and path.endswith("/stage-replacement"):
        clip_id = unquote(path[len("/api/animations/"):-len("/stage-replacement")].strip("/"))
        try:
            return out(200, animations.stage_manual_replacement(clip_id, str(body().get("sourcePath") or "")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith("/api/animations/") and path.endswith("/check-replacement"):
        clip_id = unquote(path[len("/api/animations/"):-len("/check-replacement")].strip("/"))
        try:
            return out(200, animations.check_manual_reimports(publication_credentials(), clip_id))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/animations/scan":
        try:
            payload = body()
            return out(200, animations.scan_folder(str(payload.get("characterId") or ""), str(payload.get("rootPath") or "")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/animations/assign":
        try:
            payload = body()
            return out(200, animations.assign_file(
                str(payload.get("characterId") or ""),
                str(payload.get("sourcePath") or ""),
                str(payload.get("scope") or ""),
                str(payload.get("weaponSet") or ""),
                str(payload.get("slot") or ""),
                int(payload.get("variant") or 0),
            ))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith("/api/npc-animations/"):
        clip_id, _, action = unquote(path[len("/api/npc-animations/"):]).rpartition("/")
        try:
            payload = body()
            if action == "rename":
                return out(200, npc_animations.rename_npc_binding(
                    clip_id, str(payload.get("weaponSet") or ""), str(payload.get("filename") or "")))
            if action == "publish-missing":
                return out(200, npc_animations.publish_missing(clip_id, publication_credentials(str(payload.get("description") or "game1 npc animation"))))
            if action == "publish":
                return out(200, npc_animations.publish_clip(clip_id, publication_credentials(str(payload.get("description") or "game1 npc animation"))))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith("/api/npc-animation-bindings/") and path.endswith("/options"):
        try:
            key = unquote(path[len("/api/npc-animation-bindings/"):-len("/options")].strip("/"))
            payload = body()
            return out(200, npc_animations.set_animation_options(
                key, payload.get("compatibleWith"), payload.get("weight"), payload.get("disarm")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith("/api/npc-animation-bindings/") and path.endswith("/compatibility"):
        try:
            key = unquote(path[len("/api/npc-animation-bindings/"):-len("/compatibility")].strip("/"))
            return out(200, npc_animations.set_compatibility(key, body().get("compatibleWith")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith("/api/npc-animation-bindings/") and path.endswith("/disarm"):
        try:
            key = unquote(path[len("/api/npc-animation-bindings/"):-len("/disarm")].strip("/"))
            return out(200, npc_animations.set_disarm(key, bool(body().get("enabled"))))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith("/api/npc-animation-bindings/") and path.endswith("/weight"):
        try:
            key = unquote(path[len("/api/npc-animation-bindings/"):-len("/weight")].strip("/"))
            payload = body()
            return out(200, npc_animations.set_weight(key, int(payload.get("weight", 100))))
        except Exception as error:
            return out(400, {"error": str(error)})

    monster_publish_missing_suffix = "/publish-missing"
    monster_animation_prefix = "/api/monster-animations/"

    monster_publish_animation_suffix = "/publish"

    if path.startswith(monster_animation_prefix) and path.endswith(monster_publish_missing_suffix):
        slug = unquote(path[len(monster_animation_prefix):-len(monster_publish_missing_suffix)].strip("/"))
        try:
            payload = body()
            credentials = publication_credentials(str(payload.get("description") or "game1 monster animation"))
            return out(200, monster_animations.publish_missing(slug, credentials))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith(monster_animation_prefix) and path.endswith(monster_publish_animation_suffix):
        clip_id = unquote(path[len(monster_animation_prefix):-len(monster_publish_animation_suffix)].strip("/"))
        try:
            payload = body()
            credentials = publication_credentials(str(payload.get("description") or "game1 monster animation"))
            return out(200, monster_animations.publish_clip(clip_id, credentials))
        except Exception as error:
            return out(400, {"error": str(error)})

    monster_binding_prefix = "/api/monster-animation-bindings/"

    if path.startswith(monster_binding_prefix) and path.endswith("/weight"):
        binding_id = unquote(path[len(monster_binding_prefix):-len("/weight")].strip("/"))
        try:
            payload = body()
            return out(200, monster_animations.set_weight(binding_id, int(payload.get("weight") or 100)))
        except Exception as error:
            return out(400, {"error": str(error)})

    publish_missing_suffix = "/publish-missing"
    animation_prefix = "/api/animations/"

    publish_animation_suffix = "/publish"

    if path.startswith(animation_prefix) and path.endswith(publish_missing_suffix):
        character_id = unquote(path[len(animation_prefix):-len(publish_missing_suffix)].strip("/"))
        try:
            payload = body()
            credentials = publication_credentials(str(payload.get("description") or "game1 character animation"))
            return out(200, animations.publish_missing(character_id, credentials))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith(animation_prefix) and path.endswith(publish_animation_suffix):
        clip_id = unquote(path[len(animation_prefix):-len(publish_animation_suffix)].strip("/"))
        try:
            payload = body()
            credentials = publication_credentials(str(payload.get("description") or "game1 character animation"))
            return out(200, animations.publish_clip(clip_id, credentials))
        except Exception as error:
            return out(400, {"error": str(error)})

    binding_prefix = "/api/animation-bindings/"

    weight_suffix = "/weight"

    if path.startswith(binding_prefix) and path.endswith(weight_suffix):
        binding_id = unquote(path[len(binding_prefix):-len(weight_suffix)].strip("/"))
        try:
            payload = body()
            return out(200, animations.set_weight(binding_id, int(payload.get("weight") or 100)))
        except Exception as error:
            return out(400, {"error": str(error)})
    return None
