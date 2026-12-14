"""Saved-Place guard: authoring migration must precede Runtime publication."""
import re
from real_estate.rig_features import legacy_plant_name

# Authoring archives and original cloud publication manifests are not modified.
HOUSE = re.compile(r'(?:Workspace\..+\.|ServerStorage\.real_estate\.house_level\d+_\d{2}\.model\.)house_level\d+_\d{2}\Z')


def assert_canonical_plants(paths):
    """Only actual house roots/templates; no per-frame validation or data repair."""
    issues = []
    for path, model in paths:
        if model.get('class') != 'Model' or not (HOUSE.fullmatch(path) or re.fullmatch(r'Workspace\.house_level\d+_\d{2}',path)):
            continue
        seen = set()
        for node in model.iter('Item'):
            if node.get('class') not in ('Bone','Attachment'):
                continue
            name = node.findtext('./Properties/string[@name="Name"]', '')
            target = legacy_plant_name(name)
            if target:
                issues.append(f'{path}: {name} → {target}')
            elif re.fullmatch(r'houseplant_[0-9]{2}_socket', name):
                if name in seen:
                    issues.append(f'{path}: duplicate {name}')
                seen.add(name)
    if issues:
        raise ValueError('House plant sockets not migrated. Studio → Sockets → Migrate plant socket names · all copies; save Place. '
                         + '; '.join(issues[:8]) + (f'; +{len(issues)-8} more' if len(issues)>8 else ''))
