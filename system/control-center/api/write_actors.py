"""Actor, equipment and publication write operations. No HTTP, persistence, or Studio ownership.

Dependencies are supplied by the composition root; unhandled paths return None.
"""
from urllib.parse import unquote
from . import character_components
from services.character_registration_flow import run as run_character_registration_flow


def route(path, body, deps):
    if path == '/api/monster-evolution/mesh':
        from services import monster_evolution
        try:return 200,monster_evolution.save_mesh_profile(deps['monsters'],body())
        except (ValueError,TypeError,KeyError,OSError) as error:return 400,{'error':str(error)}
    if path.startswith('/api/monster-evolution/atlas/'):
        from services import monster_evolution
        try:
            operation=path.rsplit('/',1)[1]
            if operation not in ('mode','import','publish','remove'):return 404,{'error':'unknown rarity atlas operation'}
            return 200,monster_evolution.edit_rarity_atlas(deps['monsters'],operation,body(),deps.get('publication_credentials'))
        except (ValueError,TypeError,KeyError,OSError,RuntimeError) as error:
            return 400,{'error':str(error)}
    if path in ('/api/monster-evolution', '/api/monster-evolution/remove', '/api/monster-evolution/enabled'):
        from services import monster_evolution
        try:
            operation = {'/api/monster-evolution/remove': monster_evolution.remove,
                         '/api/monster-evolution/enabled': monster_evolution.set_enabled}.get(path, monster_evolution.save)
            return 200, operation(deps['monsters'], body())
        except (ValueError, TypeError, KeyError) as error:
            return 400, {'error': str(error)}

    if not path.startswith(('/api/arrows', '/api/armor', '/api/characters', '/api/weapons', '/api/npcs', '/api/monsters', '/api/npc-equipment', '/api/npc-atlas-choice',)):
        return None

    if path.startswith('/api/armor/'):
        try:
            payload=body()
            armor=deps['armor']
            actions={
                '/api/armor/sets': armor.save_set,
                '/api/armor/pieces': armor.add_piece,
                '/api/armor/pieces/remove': armor.remove_piece,
                '/api/armor/variants': armor.set_variant,
            }
            handler=actions.get(path)
            if not handler:return 404,{'error':'unknown armor operation'}
            result=handler(payload)
            deps['character_assemblies'].characters.export()
            return 200,result
        except (ValueError,TypeError,KeyError) as error:
            return 400,{'error':str(error),'schema_version':2}

    if path == '/api/characters/hitboxes':
        try:
            payload = body()
            if not isinstance(payload, dict) or set(payload) != {'id'}:
                raise ValueError('Character hitbox capture requires archetype id')
            from services.character_hitbox_authoring import capture
            return 200, capture(payload['id'])
        except (ValueError, OSError, RuntimeError, KeyError, TypeError) as error:
            return 400, {'error': str(error)}

    response = character_components.write(path, body, deps)
    if response is not None:
        return response
    if path == '/api/characters/assemblies/profile':
        try:
            payload = body()
            return 200, deps['character_assemblies'].select_profile(payload.get('id'), payload.get('purpose'))
        except (ValueError, TypeError) as error:
            return 400, {'error': str(error), 'schema_version': 2}
    if path == '/api/characters/assemblies':
        try:
            return 200, deps['character_assemblies'].save(body())
        except ValueError as error:
            return 400, {'error': str(error)}

    def out(status, payload):
        return status, payload

    character_identity = deps["character_identity"]
    monsters = deps["monsters"]
    npc_equipment = deps["npc_equipment"]
    npcs = deps["npcs"]
    publication_credentials = deps["publication_credentials"]
    store = deps["store"]
    sync_character_to_studio = deps["sync_character_to_studio"]
    sync_monster_to_studio = deps["sync_monster_to_studio"]
    sync_weapon_to_studio = deps["sync_weapon_to_studio"]
    weapons = deps["weapons"]
    arrows = deps.get("arrows")

    if path == '/api/arrows':
        try:
            return out(200, arrows.register(body()))
        except Exception as error:
            return out(400, {'error':str(error)})

    if path.startswith('/api/arrows/'):
        tail = unquote(path[len('/api/arrows/'):].strip('/'))
        slug, _, action = tail.rpartition('/')
        try:
            if action == 'publish':
                payload = body()
                return out(200, arrows.publish(slug, publication_credentials(
                    str(payload.get('description') or 'Game1 arrow')),
                    include_legacy_textures=payload.get('includeLegacyTextures', True) is True))
            if action == 'sync':
                return out(200, deps['sync_arrow_to_studio'](slug))
            if action == 'activate':
                return out(200, arrows.activate(slug))
        except Exception as error:
            return out(400, {'error':str(error)})
        return out(404, {'error':'unknown arrow operation'})

    if path in ('/api/characters/workflow', '/api/characters'):
        return out(410, {'error': 'whole-model Character registration is retired; use Character Components and Assemblies v2'})

    if path == "/api/weapons":
        try:
            payload = body()
            if any(key in payload for key in ("statModifiers", "attackRadiusStuds", "meleeArcAngleDegrees", "rarity")):
                return out(400, {"error": "Gameplay attributes are edited in Database → Balance"})
            return out(200, weapons.register(payload))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/weapons/attack-movement":
        try:
            return out(200, weapons.update_attack_movement(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == '/api/npc-atlas-choice':
        try:
            payload = body()
            service = deps['npc_atlas_sources']
            if payload.get('action') == 'connect':
                return out(200, service.connect(payload))
            if payload.get('action') == 'clear':
                return out(200, service.clear(payload))
            return out(400, {'error':'unsupported NPC atlas action'})
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return out(400, {'error':str(error)})

    if path == "/api/npcs":
        try:
            return out(200, npcs.register(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/monsters/inspect-fbx":
        try:
            return out(200, monsters.inspect_fbx(body().get("sourcePath")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/monsters":
        try:
            from services.monster_evolution import mutation_lock
            with mutation_lock:
                return out(200, monsters.register(body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/npc-equipment":
        try:
            payload = body()
            return out(200, npc_equipment.set_loadout(
                str(payload.get("npcSlug") or ""),str(payload.get("right") or ""),str(payload.get("left") or "")))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/npc-equipment/sync":
        try:
            slug = str(body().get("npcSlug") or "").strip().lower()
            if not npcs.get(slug):
                raise ValueError("unknown NPC: " + slug)
            loadout = npc_equipment.snapshot(slug)["loadout"]
            synced = []
            for weapon_slug in sorted({loadout["right"], loadout["left"]} - {""}):
                sync_weapon_to_studio(weapon_slug)
                synced.append(weapon_slug)
            return out(200, {"ok": True, "weapons": synced})
        except Exception as error:
            return out(400, {"error": str(error)})

    prefix = "/api/characters/"
    if path.startswith(prefix) and path.endswith((
        '/identity', '/replace-model', '/model', '/activate', '/publish', '/sync', '/stats')):
        return out(410, {'error': 'whole-model Character workflow retired; use Armor Catalog and Assemblies v2'})

    identity_suffix = "/identity"

    replace_model_suffix = "/replace-model"

    model_suffix = "/model"

    activate_suffix = "/activate"

    publish_suffix = "/publish"

    sync_suffix = "/sync"

    if path.startswith(prefix) and path.endswith(identity_suffix):
        character_id = unquote(path[len(prefix):-len(identity_suffix)].strip("/"))
        try:
            return out(200, character_identity.update(character_id, body()))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith(prefix) and path.endswith(replace_model_suffix):
        character_id = unquote(path[len(prefix):-len(replace_model_suffix)].strip("/"))
        try:
            payload = body()
            source_path = str(payload.get("sourcePath") or "").strip()
            if not source_path:
                raise ValueError("choose a replacement FBX first")
            before = store.get(character_id)
            if not before:
                raise ValueError(f"unknown character archetype: {character_id}")
            previous_asset_id = str(before.get("model_asset_id") or "").strip()

            # Stage/analyze the new canonical FBX while the old Roblox asset
            # remains assigned. publish() creates a NEW asset for changed
            # character content and switches the archetype id only on success.
            store.register({
                "existingId": character_id,
                "id": character_id,
                "displayName": before.get("display_name") or "",
                "race": before.get("race") or "",
                "gender": before.get("gender") or "",
                "sourcePath": source_path,
                # Replace is explicit user intent. Never collapse it into the
                # unchanged-content no-op used by ordinary Publish.
                "forceReplacement": True,
            })
            credentials = publication_credentials(str(payload.get("description") or "game1 character model"))
            published = store.publish(character_id, credentials)
            result = {"character": published, "studio": None, "studioError": ""}
            try:
                synced = sync_character_to_studio(character_id)
                result["studio"] = synced.get("studio")
            except Exception as studio_error:
                # Publication already succeeded and the new asset id is now
                # canonical. Do not report the whole replacement as failed
                # merely because Studio refresh needs a retry.
                result["studioError"] = str(studio_error)
            result["previousAssetId"] = previous_asset_id
            result["newAssetId"] = str(published.get("model_asset_id") or "")
            result["assetReplaced"] = bool(
                result["newAssetId"] and result["newAssetId"] != previous_asset_id
            )
            if previous_asset_id and not result["assetReplaced"]:
                raise RuntimeError(
                    "replace model did not create a new Roblox asset id; old asset remains assigned"
                )
            return out(200, result)
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith(prefix) and path.endswith(model_suffix):
        character_id = unquote(path[len(prefix):-len(model_suffix)].strip("/"))
        try:
            payload = body()
            source_character_id = str(payload.get("sourceCharacterId") or "").strip().lower()
            return out(200, store.assign_model(character_id, source_character_id))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith(prefix) and path.endswith(activate_suffix):
        character_id = unquote(path[len(prefix):-len(activate_suffix)].strip("/"))
        try:
            return out(200, store.set_active(character_id))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith(prefix) and path.endswith(publish_suffix):
        character_id = unquote(path[len(prefix):-len(publish_suffix)].strip("/"))
        try:
            payload = body()
            credentials = publication_credentials(str(payload.get("description") or ""))
            row = store.publish(character_id, credentials)
            return out(200, sync_character_to_studio(str(row["id"])))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith(prefix) and path.endswith(sync_suffix):
        character_id = unquote(path[len(prefix):-len(sync_suffix)].strip("/"))
        try:
            return out(200, sync_character_to_studio(character_id))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/characters/active/clear":
        return out(200, store.clear_active())

    if path.startswith("/api/npcs/"):
        slug, _, action = unquote(path[len("/api/npcs/"):]).rpartition("/")
        try:
            if action == "publish":
                credentials = publication_credentials(str(body().get("description") or "game1 npc"))
                return out(200, npcs.publish(slug, credentials))
            if action == "sync":
                return out(200, sync_monster_to_studio(slug, kind="npc"))
        except Exception as error:
            return out(400, {"error": str(error)})

    monster_prefix = "/api/monsters/"

    monster_publish_suffix = "/publish"

    monster_sync_suffix = "/sync"

    if path.startswith(monster_prefix) and path.endswith(monster_publish_suffix):
        slug = unquote(path[len(monster_prefix):-len(monster_publish_suffix)].strip("/"))
        try:
            payload = body()
            credentials = publication_credentials(str(payload.get("description") or "game1 monster"))
            return out(200, monsters.publish(slug, credentials))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith(monster_prefix) and path.endswith(monster_sync_suffix):
        slug = unquote(path[len(monster_prefix):-len(monster_sync_suffix)].strip("/"))
        try:
            return out(200, sync_monster_to_studio(slug))
        except Exception as error:
            return out(400, {"error": str(error)})

    weapon_prefix = "/api/weapons/"

    weapon_publish_suffix = "/publish"

    weapon_sync_suffix = "/sync"

    weapon_activate_suffix = "/activate"

    if path.startswith(weapon_prefix) and path.endswith(weapon_publish_suffix):
        slug = unquote(path[len(weapon_prefix):-len(weapon_publish_suffix)].strip("/"))
        try:
            payload = body()
            credentials = publication_credentials(str(payload.get("description") or "game1 weapon"))
            return out(200, weapons.publish(slug, credentials,
                include_legacy_textures=payload.get('includeLegacyTextures', True) is True))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith(weapon_prefix) and path.endswith(weapon_sync_suffix):
        slug = unquote(path[len(weapon_prefix):-len(weapon_sync_suffix)].strip("/"))
        try:
            return out(200, sync_weapon_to_studio(slug))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path.startswith(weapon_prefix) and path.endswith(weapon_activate_suffix):
        slug = unquote(path[len(weapon_prefix):-len(weapon_activate_suffix)].strip("/"))
        try:
            return out(200, weapons.set_active(slug))
        except Exception as error:
            return out(400, {"error": str(error)})

    if path == "/api/weapons/active/clear":
        return out(200, weapons.clear_active())
    return None
