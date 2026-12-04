"""M757: saved Place must use the same paths as Studio Scan and Runtime.

Never modify the authored XML to repair paths behind the user's back: Scan
rows and backup must refer to the exact saved hierarchy.
"""
NAMES = ('Game1Authoring', 'Game1CharacterTestStands', 'Game1DecoAssets',
         'Game1LandscapeDecor', 'Game1RescueRoutes')
SYSTEM = 'Workspace.system'
AUTHORING = SYSTEM + '.Game1Authoring'
LANDSCAPE = SYSTEM + '.Game1LandscapeDecor'


def name(node):
    return node.findtext('./Properties/string[@name="Name"]') or node.get('class', '')


def named(parent, label):
    if parent is None:
        return None
    nodes = [node for node in parent.findall('Item') if name(node) == label]
    if len(nodes) > 1 or (nodes and nodes[0].get('class') != 'Folder'):
        raise ValueError(f'{label} must be one editor-owned Folder; resolve duplicates before migration')
    return nodes[0] if nodes else None


def system_folder(workspace):
    system = named(workspace, 'system')
    for label in NAMES:
        old = named(workspace, label)
        new = named(system, label)
        if old is not None:
            if new is not None:
                raise ValueError(f'Duplicate {label}: resolve legacy/canonical conflict in Studio')
            raise ValueError(f'Legacy Workspace.{label}: Migrate system in Edit Command Bar (M757 workflow), save Place and Scan again')
    return system


def in_root(path, root):
    return path == root or path.startswith(root + '.')
