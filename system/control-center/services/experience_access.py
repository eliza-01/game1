"""One read-only inventory of Roblox content references, sharing the existing Use receipts.
No ACL-read inference: a receipt is evidence of a successful grant, not proof of loading.
"""
from __future__ import annotations

from collections import defaultdict
from functools import lru_cache
import json
from pathlib import Path
import re
import xml.etree.ElementTree as ET

from services.asset_permissions import numeric_id

# Explicit exported asset fields, never arbitrary numeric IDs (creator, items, balances).
MANIFESTS = {
    'armor-equipment': 'Models', 'arrows': 'Models', 'character-archetypes': 'Models',
    'character-components': 'Models', 'character-creation-appearance': 'Models',
    'character-animations': 'Animations', 'monster-animations': 'Animations',
    'npc-animations': 'Animations', 'animation-speed-scaling': 'Animations',
    'location-assets': 'Models', 'real-estate': 'Models', 'monsters': 'Models',
    'npcs': 'Models', 'weapons': 'Models', 'sound-timelines': 'Animations',
}
FIELDS = {'atlas_image_id': 'Images / atlases', 'texture_asset_id': 'Images / atlases',
          'textureId': 'Images / atlases', 'imageId': 'Images / atlases',
          'meshId': 'Meshes', 'mesh_id': 'Meshes', 'modelAssetId': 'Models',
          'model_asset_id': 'Models', 'animationAssetId': 'Animations'}
URI = re.compile(r'rbxassetid://([1-9][0-9]*)\b')
XML_TYPES = {'MeshId':'Meshes','MeshID':'Meshes','MeshContent':'Meshes',
             'TextureID':'Images / atlases','TextureId':'Images / atlases',
             'Texture':'Images / atlases','TextureContent':'Images / atlases',
             'Image':'Images / atlases','ImageContent':'Images / atlases',
             'ColorMap':'Images / atlases','NormalMap':'Images / atlases',
             'RoughnessMap':'Images / atlases','MetalnessMap':'Images / atlases',
             'AnimationId':'Animations','SoundId':'Audio','Video':'Videos',
             **{k:'Images / atlases' for k in ('SkyboxBk','SkyboxDn','SkyboxFt','SkyboxLf','SkyboxRt','SkyboxUp','SunTextureId','MoonTextureId')}}


def as_id(value):
    if isinstance(value, bool) or not isinstance(value, (str, int)):
        return None
    value = str(value).removeprefix('rbxassetid://')
    try:
        return numeric_id(value)
    except ValueError:
        return None


def manifest_refs(value, default, source, result, path=()):
    if isinstance(value, list):
        for entry in value:
            manifest_refs(entry, default, source, result, path)
    elif isinstance(value, dict):
        for k, v in value.items():
            category = FIELDS.get(k)
            if k in ('assetId', 'asset_id'):
                category = default
                if any(x in path for x in ('textureReferences','atlases','atlasCatalog','textures','atlas')):
                    category = 'Images / atlases'
                elif source == 'real-estate.json' and any(x in path for x in ('parts','meshes','meshParts')):
                    category = 'Meshes'
            if k == 'published_id' and any(x in path for x in ('textureReferences','atlases','atlasCatalog','textures','atlas')):
                category = 'Images / atlases'
            if category and (asset := as_id(v)):
                result(asset, category, source)
            if isinstance(v, (list, dict)):
                manifest_refs(v, default, source, result, (*path, k))


@lru_cache(maxsize=2)
def runtime_refs(path, size, modified_ns):
    found = set()
    # The snapshot is a completed build, not a read of live Studio or of an ACL.
    for _, element in ET.iterparse(path, events=('end',)):
        if element.tag == 'Properties':
            for prop in element:
                name = prop.attrib.get('name')
                if name in XML_TYPES:
                    for raw in prop.itertext():
                        for asset in URI.findall(raw):
                            found.add((asset, XML_TYPES[name]))
            element.clear()
        elif element.tag == 'Item':
            element.clear()
    return tuple(sorted(found))


def inventory(deps):
    store = deps['sounds']
    root = Path(store.root)
    rows = defaultdict(lambda: {'categories':set(), 'sources':set()})
    def add(asset, category, source):
        if (asset := as_id(asset)):
            rows[asset]['categories'].add(category)
            rows[asset]['sources'].add(source)
    for item in store.permissions.catalog_ids(store.snapshot(deps['publication_config']())['items']):
        add(item, 'Audio', 'Sound library')
    atlas = deps['location_assets'].atlases
    for family in atlas.catalog():
        for variant in family['variants']:
            if variant.get('published_id') and not variant.get('retired'):
                add(variant['published_id'], 'Images / atlases', 'Atlas: '+family['atlasKey']+' '+variant['resolution'])
    for filename, category in MANIFESTS.items():
        p = root/'assets'/'manifests'/(filename+'.json')
        if p.is_file():
            manifest_refs(json.loads(p.read_text(encoding='utf-8-sig')), category, p.name, add)
    # Native-layer entries include historical authored clips. Inspect only runtime-selected bindings.
    p = root/'assets/manifests/native-animation-layers.json'
    if p.is_file():
        native = json.loads(p.read_text(encoding='utf-8-sig'))
        if native.get('migrationApproved') is True:
            for entry in native.get('entries', {}).values():
                if isinstance(entry, dict) and entry.get('assetId'):
                    add(entry['assetId'], 'Animations', p.name)
    for p in (root/'src').rglob('*.luau'):
        for asset in URI.findall(p.read_text(encoding='utf-8-sig')):
            add(asset, 'Runtime reference', p.relative_to(root).as_posix())
    warning = ''
    snapshot = ''
    builds = root/'.control-center/runtime-builds'
    try:
        candidates = sorted(builds.glob('runtime_*/runtime_place.rbxlx'), reverse=True)
        if candidates:
            p = candidates[0]
            stat = p.stat()
            snapshot = p.parent.name
            for asset, category in runtime_refs(str(p), stat.st_size, stat.st_mtime_ns):
                add(asset, category, 'Runtime snapshot: '+snapshot)
        else:
            warning = 'No generated Runtime snapshot available; native Place references not scanned.'
    except (OSError, ET.ParseError) as exc:
        warning = 'Runtime snapshot unavailable: '+str(exc)
    return rows, snapshot, warning


def snapshot(deps):
    permissions = deps['sounds'].permissions
    rows, runtime, warning = inventory(deps)
    settings = permissions.settings()
    records = permissions.receipts(settings['universe'])
    entries = []
    for asset, data in sorted(rows.items(), key=lambda row: int(row[0])):
        cats = data['categories']
        if len(cats)>1:
            cats.discard('Runtime reference')
        entries.append({'assetId':asset, 'categories':sorted(cats), 'sources':sorted(data['sources']),
                        **records.get(asset, {'state':'unverified','detail':'','updated':None})})
    return {**settings, 'configured':bool(deps['publication_config']().get('configured')),
            'entries':entries, 'total':len(entries),
            'confirmed':sum(r['state']=='granted' for r in entries),
            'runtimeSnapshot':runtime, 'warning':warning}


def grant(deps, data):
    if not isinstance(data, dict) or set(data) != {'universe', 'assetIds'}:
        raise ValueError('Confirm target Universe and exact selected asset IDs')
    ids = data['assetIds']
    if not isinstance(ids, list) or not 1 <= len(ids) <= 1000:
        raise ValueError('Select 1–1000 asset IDs per request')
    ids = {numeric_id(i) for i in ids}
    rows, _, _ = inventory(deps)
    if not ids <= rows.keys():
        raise ValueError('Selection changed; refresh the inventory')
    deps['sounds'].permissions.grant(ids, deps['publication_credentials'](), expected_universe=data['universe'])
    return snapshot(deps)
