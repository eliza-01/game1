"""M778: reject an unsynchronized template hierarchy in a saved Runtime Place."""
import json
from mnpc_asset_naming import studio_template_parts


def _child(parent, name, cls):
    if parent is None:
        return None
    nodes = [node for node in parent.findall('Item')
             if (node.findtext('./Properties/string[@name="Name"]') or node.get('class')) == name]
    if len(nodes) > 1 or (nodes and nodes[0].get('class') != cls):
        raise ValueError(f'M778 invalid/duplicate template path segment: {name}')
    return nodes[0] if nodes else None


def _rarity_alpha_ids(root):
    registry=root/'src/server/monster/MonsterTintRegistry.luau'
    if not registry.is_file():return {}
    data=json.loads(registry.read_text(encoding='utf-8').split('JSONDecode([==[',1)[1].split(']==])',1)[0])
    return {slug:{opts['assetId'] for profile in tiers.values() for opts in profile['meshes'].values()
                  if opts.get('alphaEnabled') and opts.get('assetId')}
            for slug,tiers in data.get('meshProfiles',{}).items()}


def validate(root, tree):
    alpha_ids=_rarity_alpha_ids(root)
    for kind in ('monster', 'npc'):
        manifest = root / 'assets/manifests' / (kind + 's.json')
        if not manifest.is_file():
            continue
        rows = json.loads(manifest.read_text(encoding='utf-8'))['items']
        storage = _child(tree.getroot(), 'ServerStorage', 'ServerStorage')
        repo = _child(storage, kind + 's', 'Folder')
        paths = set()
        for row in rows:
            key = row['slug']
            _, species, _, model = studio_template_parts(kind, key)
            path = f'ServerStorage.{kind}s.{species}.model.{model}'
            if row['server_storage_path'] != path or path in paths:
                raise ValueError('M778 registry not updated or ambiguous: ' + path)
            paths.add(path)
            canonical = _child(_child(_child(repo, species, 'Folder'), 'model', 'Folder'), model, 'Model')
            if species != key or model != key:
                old = _child(_child(_child(repo, key, 'Folder'), 'model', 'Folder'), key, 'Model')
                if old is not None:
                    raise ValueError('M778 old template still in saved Place: ' + key + '; run Edit migration and save')
            if row.get('status') == 'PUBLISHED' and canonical is None:
                raise ValueError('M778 missing published template: ' + path + '; Sync and save Place')
            if kind=='monster' and alpha_ids.get(key):
                donors=_child(canonical,'Game1RaritySurfaces','Folder')
                for asset_id in sorted(alpha_ids[key]):
                    donor=_child(donors,'Image'+asset_id,'SurfaceAppearance')
                    if donor is None:
                        raise ValueError('Monster rarity alpha surface missing: '+key+' Image #'+asset_id+'; Sync Studio and save Place')

