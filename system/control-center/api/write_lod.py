"""Write routes for world builds and actor LOD authoring."""
from urllib.parse import unquote


def route(path, body, deps):
    if path.startswith('/api/lod-manager/mnpc/'):
        try:
            owner = deps['mnpc_lod']
            tail = unquote(path[len('/api/lod-manager/mnpc/'):]).split('/')
            payload = body()
            if tail == ['settings']:
                return 200, owner.save_settings(payload)
            if len(tail) == 3:
                kind, slug, action = tail
                if action == 'hitboxes':
                    from services.hitbox_asset_authoring import capture
                    return 200, capture(owner, kind, slug, payload)
                if action == 'stage':
                    return 200, owner.stage(kind, slug, payload)
                if action == 'capture':
                    from services.mnpc_lod_capture import capture
                    owner._actor(kind, slug)
                    return 200, capture(owner, kind, slug, payload, deps[kind + '_animations'])
                if action == 'bake':
                    from services.mnpc_lod_bake import bake
                    owner._actor(kind, slug)
                    return 200, bake(owner, kind, slug, payload, deps[kind + '_animations'])
                if action == 'align':
                    from services.mnpc_lod_alignment import verify
                    return 200, verify(owner, kind, slug, payload)
                if action == 'prepare':
                    return 200, owner.prepare(kind, slug, payload)
                if action == 'publish':
                    if not isinstance(payload, dict) or set(payload) != {'expectedRevision'}:
                        raise ValueError('MNPC publish requires expectedRevision only')
                    return 200, owner.publish(kind, slug, payload['expectedRevision'],
                        deps['publication_credentials']('game1 MNPC LOD1'), animations=deps.get(kind + '_animations'))
            return 404, {'error': 'Unknown MNPC LOD write operation'}
        except (ValueError, OSError, RuntimeError, KeyError, TypeError) as error:
            return 400, {'error': str(error)}

    if path == "/api/lod-manager/settings":
        try:
            return 200, deps["lod_manager"].save_settings(body())
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {"error": str(error)}

    if path == "/api/lod-manager/scan":
        try:
            return 200, deps["lod_manager"].scan(body())
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {"error": str(error)}

    if path == '/api/lod-manager/reveal-build':
        try:
            return 200, deps['lod_manager'].reveal_build(body())
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    if path in ('/api/lod-manager/preflight', '/api/lod-manager/prepare'):
        try:
            manager = deps['lod_manager']
            action = manager.preflight if path.endswith('/preflight') else manager.prepare
            audio_ids=set(); access=None; sound_warnings=[]
            if deps.get('sound_timelines'): sound_warnings.extend(deps['sound_timelines'].export(audio_ids=audio_ids))
            if deps.get('sounds') and deps.get('publication_config'):
                from api.sounds import environment
                from services.sound_mixer import SoundMixer
                store=deps['sounds']; SoundMixer(store.root,store.lock).export()
                sound_warnings.extend(environment(deps).export(audio_ids=audio_ids))
                access=deps['sounds'].permissions.require_runtime(audio_ids)
            result=action(body())
            if access is not None: result['audioPermissions']=access
            if sound_warnings: result['soundWarnings']=sound_warnings
            return 200, result
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error': str(error)}

    return None
