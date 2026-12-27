"""Remove only proven Studio animation editor data from the detached Runtime tree.

Authoring Place and published animation IDs are never modified. Reserved names,
expected data-only classes, the native draft marker and reciprocal editor links
form a fail-closed contract, not a broad ServerStorage cleanup.
"""
from collections import Counter
import base64
import struct

SAVES = "RBX_ANIMSAVES"
DRAFT = "__Game1NativeLayerPublicationDraft"
CLIP_DATA = {"KeyframeSequence", "Keyframe", "Pose", "KeyframeMarker", "AnimationRigData"}
ROOTS = {SAVES: ("Model", CLIP_DATA | {"ObjectValue"}),
         DRAFT: ("Folder", CLIP_DATA | {"Folder", "StringValue"})}


def _name(node):
    return node.findtext('./Properties/string[@name="Name"]', '')


def _children(node):
    return node.findall('Item')


def _value_ref(node):
    refs = node.findall('./Properties/Ref')
    if len(refs) != 1 or refs[0].get('name') != 'Value':
        return None
    return (refs[0].text or '').strip()


def _draft_marker(node):
    # StudioPublicationDraft.lua writes exactly these two attributes. Only the
    # explicitly unapproved authoring artifact can be removed under this name.
    def key(name):
        return struct.pack('<I', len(name)) + name
    approved = key(b'MigrationApproved') + b'\x03\x00'
    status = key(b'Status') + b'\x02' + key(b'AUTHORING_DRAFT_ONLY')
    try:
        raw = base64.b64decode(''.join((node.findtext('./Properties/BinaryString[@name="AttributesSerialize"]') or '').split()), validate=True)
    except ValueError:
        return False
    return raw in (struct.pack('<I', 2) + approved + status,
                   struct.pack('<I', 2) + status + approved)


def _plan(tree):
    storage = [node for node in _children(tree.getroot()) if node.get('class') == 'ServerStorage']
    if len(storage) > 1:
        raise ValueError('Animation authoring cleanup: duplicate ServerStorage')
    if not storage:
        return [], set(), {}, 0
    storage = storage[0]
    roots = {}
    for name, (cls, allowed) in ROOTS.items():
        matches = [node for node in _children(storage) if _name(node) == name]
        if not matches:
            continue
        if len(matches) != 1 or matches[0].get('class') != cls:
            raise ValueError('Animation authoring cleanup: unexpected or duplicate ' + name)
        folder = matches[0]
        if name == DRAFT and not _draft_marker(folder):
            raise ValueError('Animation authoring cleanup: missing authoring-only draft marker')
        if any(node.get('class') not in allowed for node in folder.iter('Item') if node is not folder):
            raise ValueError('Animation authoring cleanup: unexpected class inside ' + name)
        if name == SAVES and any(node.get('class') != 'ObjectValue' for node in _children(folder)):
            raise ValueError('Animation authoring cleanup: unexpected RBX_ANIMSAVES structure')
        roots[name] = folder
    if not roots:
        return [], set(), {}, 0
    removed = {node: name for name, folder in roots.items() for node in folder.iter('Item')}
    counts = dict(Counter(removed.values()))
    ref_nodes = {}
    for node in removed:
        ref = node.get('referent')
        if not ref or ref in ref_nodes:
            raise ValueError('Animation authoring cleanup: missing or duplicate XML referent')
        ref_nodes[ref] = node
    save_targets = set(_children(roots[SAVES])) if SAVES in roots else set()
    plan = [(storage, node) for node in roots.values()]
    link_refs = set()
    # Walk only retained nodes. Precisely recognize Animation Editor's two-way
    # ObjectValue links: Model.AnimSaves -> RBX_ANIMSAVES.<rig> -> same Model.
    # Any other retained reference (including a Content object) blocks release.
    def walk(parent):
        for node in _children(parent):
            if node in removed:
                continue
            ident = node.get('referent')
            if ident in ref_nodes:
                raise ValueError('Animation authoring cleanup: duplicate retained referent')
            props = node.findall('./Properties/Ref') + node.findall('./Properties/Content/object')
            incoming = [prop for prop in props if (prop.text or '').strip() in ref_nodes]
            if incoming:
                target = ref_nodes.get(_value_ref(node))
                if (len(incoming) != 1 or incoming[0].tag != 'Ref'
                        or node.get('class') != 'ObjectValue' or _name(node) != 'AnimSaves'
                        or _children(node) or parent.get('class') != 'Model'
                        or target not in save_targets or target.get('class') != 'ObjectValue'
                        or not parent.get('referent') or _value_ref(target) != parent.get('referent')
                        or not ident or ident in link_refs):
                    raise ValueError('Animation authoring cleanup: external reference into editor data from ' + _name(node))
                plan.append((parent, node))
                link_refs.add(ident)
            else:
                walk(node)
    walk(tree.getroot())
    if link_refs:
        # A third-party link to AnimSaves itself must also fail closed. Do not
        # infer that any other ObjectValue is editor-only from its name alone.
        for node in tree.getroot().iter('Item'):
            if node in removed or node.get('referent') in link_refs:
                continue
            if any((ref.text or '').strip() in link_refs for ref in
                   node.findall('./Properties/Ref') + node.findall('./Properties/Content/object')):
                raise ValueError('Animation authoring cleanup: external reference to an editor link')
    return plan, set(ref_nodes) | link_refs, counts, len(link_refs)


def strip(tree):
    """Validate all candidates before touching the in-memory tree; report removals."""
    plan, refs, counts, links = _plan(tree)
    for parent, node in plan:
        parent.remove(node)
    return refs, {"byRoot": counts, "editorLinks": links, "instances": len(refs)}


def assert_absent(tree):
    for storage in _children(tree.getroot()):
        if storage.get('class') == 'ServerStorage' and any(_name(node) in ROOTS for node in _children(storage)):
            raise RuntimeError('Editor-only animation data leaked into Runtime Place')
