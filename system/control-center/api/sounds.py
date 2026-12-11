"""Transport-neutral Sound Registry and independent sound timeline routes."""
from urllib.parse import parse_qs
from opencloud_assets import OpenCloudAssetError
from services.sound_mixer import SoundMixer
from services.sound_environment import SoundEnvironment
from services.sound_catalog import publication_approved

def environment(deps):
    store=deps['sounds']
    return SoundEnvironment(store.root,store,deps['publication_config'])


def refresh_environment(deps):
    env=environment(deps)
    try: return env.export()
    except Exception as exc:
        env.write_runtime({'zones':{},'events':{},'cues':{},'sourceDigest':''})
        return ['Environment export disabled: '+str(exc)]


def refresh_export(deps):
    timeline=deps.get('sound_timelines')
    if timeline is None: return []
    try: return timeline.export()
    except Exception as exc:
        timeline.write_runtime({})
        return ['Runtime sound export disabled: '+str(exc)]


def read(parsed,deps):
    if parsed.path not in ('/api/sounds','/api/sounds/preview','/api/sounds/timelines','/api/sounds/mixer','/api/sounds/environment'): return None
    try:
        store=deps['sounds']
        if parsed.path == '/api/sounds/environment': return 200,environment(deps).snapshot()
        if parsed.path == '/api/sounds/mixer': return 200,SoundMixer(store.root,store.lock).snapshot()
        if parsed.path == '/api/sounds/timelines': return 200,deps['sound_timelines'].snapshot()
        if parsed.path.endswith('/preview'):
            return 200,store.preview(parse_qs(parsed.query).get('id',[''])[0])
        catalog=store.snapshot(deps['publication_config']())
        catalog['permissions']=store.permissions.snapshot(catalog['items'])
        return 200,catalog
    except (ValueError,TypeError,KeyError,OSError) as exc: return 400,{'error':str(exc)}


def write(path,body,deps):
    action=path.removeprefix('/api/sounds/')
    if not path.startswith('/api/sounds/') or action not in ('register','save','reassign','publish','refresh','timeline-save','event-save','timeline-open','export','mixer','environment','permission-settings','permission-grant'): return None
    try:
        data=body(); store=deps['sounds']
        if action in ('permission-settings','permission-grant'):
            permissions=store.permissions
            if action=='permission-settings': permissions.save(data)
            else:
                if not isinstance(data,dict) or set(data)!={'universe'}: raise ValueError('Confirm target Universe ID')
                items=store.snapshot(deps['publication_config']())['items']
                permissions.grant(permissions.catalog_ids(items),deps['publication_credentials'](),expected_universe=data['universe'])
            return 200,permissions.snapshot(store.snapshot(deps['publication_config']())['items'])
        if action=='environment': return 200,environment(deps).save(data)
        if action=='mixer': return 200,SoundMixer(store.root,store.lock).save(data)
        timeline=deps.get('sound_timelines')
        if action=='timeline-save': return 200,timeline.save_clip(data)
        if action=='event-save': return 200,timeline.save_events(data)
        if action=='timeline-open': return 200,timeline.open(data,deps['run_timeline_editor_bridge'])
        if action=='export': return 200,{'warnings':timeline.export()+environment(deps).export()}
        if action=='register': result=store.register_batch(data) if 'files' in data else store.register(data)
        elif action=='save': result=store.save(data)
        elif action=='reassign':
            if timeline is None: raise ValueError('Sound binding registry unavailable')
            with store.lock:
                environment(deps).assert_reassign(store.row(data['id']))
                result=timeline.reassign(data)
        else:
            result=store.publish(data['id'],deps['publication_credentials'](),action)
            result['replaceable']=store.replaceable(result['sha'])
            permissions=store.permissions
            settings=permissions.settings()
            if settings['automatic'] and publication_approved(result):
                # Moderation is independent; a permission failure must not corrupt publication state.
                try:
                    permissions.grant({result['asset_id']},deps['publication_credentials'](),
                                      expected_universe=settings['universe'],automatic=True)
                except (ValueError,RuntimeError) as exc:
                    result['permissionWarning']=str(exc)
            catalog=store.snapshot(deps['publication_config']())
            result['permissions']=permissions.snapshot(catalog['items'])
        if timeline is not None: result['exportWarnings']=refresh_export(deps)
        result.setdefault('exportWarnings',[]).extend(refresh_environment(deps))
        return 200,result
    except (ValueError,TypeError,KeyError,OSError,RuntimeError,OpenCloudAssetError) as exc: return 400,{'error':str(exc)}
