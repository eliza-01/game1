"""Read-only world, authoring settings, runtime config and host status routes."""
from urllib.parse import parse_qs, unquote
from services.shared_asset_retirement import SharedAssetRetirement


def route(parsed, sources, info):
    path = parsed.path
    if path == '/api/interface-icons/library':
        try:
            from services.gameplay_icon_library import overview
            return 200, overview(sources['location_assets'].atlases)
        except (ValueError, OSError, KeyError, TypeError) as error:
            return 400, {'error': str(error)}
    if path == '/api/interface-icons/gameplay':
        try:
            from services.interface_icon_catalog import gameplay_catalog
            query = parse_qs(parsed.query)
            return 200, gameplay_catalog(sources['location_assets'].atlases, **({'name': query['atlas'][0]} if 'atlas' in query else {}))
        except (ValueError, OSError, KeyError, TypeError) as error:
            return 400, {'error': str(error)}
    if path == "/api/socket-volumes":
        return 200, sources["socket_volumes"].overview()
    if path == '/api/lod-manager/mnpc' or path.startswith('/api/lod-manager/mnpc/'):
        try:
            owner = sources['mnpc_lod']
            if path == '/api/lod-manager/mnpc':
                return 200, owner.overview()
            parts = unquote(path[len('/api/lod-manager/mnpc/'):]).split('/')
            if len(parts) == 3 and parts[2] == 'capture':
                from services.mnpc_lod_capture import summary
                owner._actor(parts[0], parts[1])
                return 200, summary(owner, parts[0], parts[1], sources[parts[0] + '_animations'])
            if len(parts) == 3 and parts[2] == 'history':
                return 200, {'items': owner.history(parts[0], parts[1])}
            return 404, {'error': 'Unknown MNPC LOD read operation'}
        except (ValueError, OSError, RuntimeError, KeyError, TypeError) as error:
            return 400, {'error': str(error)}

    if path == '/api/lod1-library':
        try:
            from services.lod_reuse_catalog import library
            return 200, {'items': library({'location': sources['location_assets'],
                                           'house': sources['real_estate'],
                                           'house_part': sources['real_estate']})}
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path == "/api/lod-manager/studio-preview":
        try:
            from services.lod_studio_preview import snapshot
            return 200, snapshot(sources["lod_manager"])
        except (ValueError, OSError, RuntimeError) as error:
            return 400, {"error": str(error)}

    if path == "/api/lod-manager":
        try:
            return 200, sources["lod_manager"].overview()
        except (ValueError, OSError, RuntimeError) as error:
            return 400, {"error": str(error)}

    if path == "/api/agent/info":
        return 200, info()

    if path == "/api/texture-atlases":
        search = str((parse_qs(parsed.query).get('search') or [''])[0])
        return 200, {'families': sources['location_assets'].atlases.catalog_with_consumers(search)}

    if path.startswith('/api/texture-atlases/variants/') and path.endswith('/revisions'):
        from services.atlas_revision_review import AtlasRevisionReview
        try:
            raw = path.rsplit('/', 2)[1]
            if not raw.isdigit():
                raise ValueError('invalid atlas variant ID')
            return 200, AtlasRevisionReview(sources['location_assets'].atlases).overview(int(raw))
        except (ValueError, OSError, RuntimeError, KeyError) as error:
            return 400, {'error':str(error)}

    if path.startswith('/api/texture-atlases/variants/') and path.endswith('/retirement'):
        try:
            raw = path[len('/api/texture-atlases/variants/'):-len('/retirement')].strip('/')
            if not raw.isdigit():
                raise ValueError('invalid atlas variant ID')
            return 200, sources['location_assets'].atlases.retirement_plan(int(raw))
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path == '/api/asset-replacements':
        try:
            query = parse_qs(parsed.query)
            domain = str((query.get('domain') or [''])[0])
            key = str((query.get('key') or [''])[0])
            event_kind = str((query.get('eventKind') or [''])[0])
            limit = int((query.get('limit') or ['200'])[0])
            raw_before = str((query.get('before') or [''])[0])
            page = sources['asset_replacement_audit'].page(
                domain=domain, key=key, event_kind=event_kind, limit=limit,
                before=int(raw_before) if raw_before else None)
            return 200, {'domain': domain, 'key': key, **page}
        except (ValueError, OSError, RuntimeError) as error:
            return 400, {'error': str(error)}

    if path == '/api/asset-retirement/impact':
        query = parse_qs(parsed.query)
        try:
            return 200, SharedAssetRetirement(
                sources['real_estate'], sources['location_assets'],
                sources.get('real_estate_publications')
            ).plan(str((query.get('kind') or [''])[0]), str((query.get('slug') or [''])[0]))
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path == '/api/location-place-registry/actions':
        try:
            limit = int((parse_qs(parsed.query).get('limit') or ['40'])[0])
            return 200, {'actions': sources['place_registry'].action_journal(limit)}
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path == '/api/location-place-registry/diff':
        try:
            query = parse_qs(parsed.query)
            before = int((query.get('before') or ['0'])[0])
            after = int((query.get('after') or ['0'])[0])
            return 200, sources['place_registry'].diff(before, after)
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path == "/api/location-place-registry/revisions":
        try:
            query = parse_qs(parsed.query)
            limit = int((query.get('limit') or ['20'])[0])
            return 200, {'revisions': sources['place_registry'].revisions_page(limit)}
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/location-place-registry/revisions/'):
        try:
            identifier = path.rsplit('/', 1)[-1]
            if not identifier.isdigit():
                raise ValueError('invalid revision ID')
            return 200, sources['place_registry'].revision(int(identifier))
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path == "/api/location-assets/studio-history":
        try:
            query = parse_qs(parsed.query)
            slug = str((query.get('slug') or [''])[0])
            limit = int((query.get('limit') or ['200'])[0])
            raw_before = str((query.get('before') or [''])[0])
            page = sources['location_asset_sync_history'].page(
                slug, limit=limit, before=int(raw_before) if raw_before else None)
            return 200, {'slug': slug, **page}
        except (ValueError, OSError, RuntimeError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/location-assets/') and path.endswith('/lod1-history'):
        try:
            slug = path[len('/api/location-assets/'):-len('/lod1-history')].strip('/')
            return 200, {'items': sources['location_assets'].lod1_history(slug)}
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/location-assets/') and path.endswith('/collision-history'):
        try:
            slug = path[len('/api/location-assets/'):-len('/collision-history')].strip('/')
            limit = int((parse_qs(parsed.query).get('limit') or ['25'])[0])
            return 200, {'history': sources['location_assets'].collision_blueprint_history(slug, limit)}
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path.startswith('/api/location-assets/') and path.endswith('/collision-blueprint'):
        try:
            slug = path[len('/api/location-assets/'):-len('/collision-blueprint')].strip('/')
            saved = sources['location_assets'].collision_blueprint(slug)
            return 200, saved if saved else {'revision': 0, 'blueprint': None}
        except (ValueError, OSError) as error:
            return 400, {'error': str(error)}

    if path == "/api/location-assets":
        snapshot = sources["location_assets"].snapshot()
        snapshot["publication"] = sources["publication_config"]()
        return 200, snapshot

    if path == "/api/options/languages":
        # Read-only localization inspector: game-owned catalog, no edit/publish
        # side effects and no duplication in options.json.
        try:
            if "localization" in sources:
                return 200, sources["localization"].snapshot()
            from localization.catalog import read_catalog
            return 200, read_catalog(sources["options"].root)
        except RuntimeError as error:
            return 503, {"error": str(error)}
        except (ValueError, OSError) as error:
            return 400, {"error": str(error)}

    if path == "/api/options/hud-controls":
        try:
            return 200, sources["options"].hud_controls_snapshot()
        except (ValueError, OSError) as error:
            return 400, {"error": str(error)}

    if path == "/api/options/starter-items":
        # Load the choices only when the editor opens, not with the existing
        # periodic camera / HUD draft snapshots.
        from services.starter_items import authoring_view
        return 200, authoring_view(sources["options"].root)

    if path == "/api/options":
        try:
            return 200, sources["options"].snapshot_with_debug()
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/rescue-routes":
        try:
            from rescue_route_store import snapshot
            return 200, snapshot(sources['options'].root)
        except (ValueError, OSError) as error:
            return 400, {"error": str(error)}

    if path == "/api/monster-spawns/catalog":
        try:
            return 200, sources["monster_spawns"].studio_catalog()
        except Exception as error:
            return 400, {"error": str(error)}

    # Historically these GET errors were encoded as 400 JSON, not a transport crash.
    simple = {
        "/api/npc-spawns": "npc_spawns",
        "/api/monster-spawns": "monster_spawns",
        "/api/animation-speed-scaling": "animation_speed_scaling",
        "/api/timelines": "timelines",
        "/api/locations": "locations",
    }
    resource_name = simple.get(path)
    if resource_name:
        try:
            return 200, sources[resource_name].snapshot()
        except Exception as error:
            return 400, {"error": str(error)}

    if path == "/api/timelines/editor-state":
        try:
            session = str((parse_qs(parsed.query).get("session") or [""])[0])
            return 200, sources["timelines"].editor_state(session)
        except Exception as error:
            return 400, {"error": str(error)}
    return None
