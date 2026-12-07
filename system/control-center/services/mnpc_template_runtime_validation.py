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


def validate(root, tree):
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
