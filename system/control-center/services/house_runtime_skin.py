"""Reusable native skin prototypes and non-rendering runtime hinge carriers."""
import base64
import copy
import struct
from xml.etree import ElementTree as ET

from .runtime_visual_proxy import bool_property, name

FOLDER = 'Game1HouseSkinTemplates'
_HINGE_VISUAL = b'Game1HouseHingeVisual'


def validate_carrier(mesh, slug):
    encoded = mesh.findtext('./Properties/BinaryString[@name="AttributesSerialize"]', '')
    attributes = base64.b64decode(''.join(encoded.split()), validate=True)
    marker = struct.pack('<I', len(_HINGE_VISUAL)) + _HINGE_VISUAL + b'\x03\x01'
    if marker not in attributes or any(bool_property(mesh, flag) for flag in ('CanCollide', 'CanTouch', 'CanQuery')):
        raise ValueError(f'{slug}/{name(mesh)}: synchronize native hinge collision before Runtime build')


def write_prototype(source, parent, clone):
    visual = copy.deepcopy(source)
    for node in visual.iter('Item'):
        properties = node.find('Properties')
        for prop in list(properties):
            if prop.get('name') in ('Tags', 'AttributesSerialize'):
                properties.remove(prop)
        for child in node.findall('Item'):
            if child.get('class') not in ('Bone', 'SurfaceAppearance'):
                node.remove(child)
    prototype, _ = clone(visual)
    parent.append(prototype)


def folder(parent, label, referent):
    node = ET.SubElement(parent, 'Item', {'class':'Folder', 'referent':referent})
    ET.SubElement(ET.SubElement(node, 'Properties'), 'string', name='Name').text = label
    return node


def verify(tree, houses):
    expected = {
        slug: {part['name'] for part in profile['parts'] if part.get('skinned')}
        for slug, profile in houses['types'].items()
    }
    expected = {slug: parts for slug, parts in expected.items() if parts}
    if not expected:
        return
    storage = tree.find('./Item[@class="ReplicatedStorage"]')
    roots = [item for item in storage.findall('Item') if name(item) == FOLDER and item.get('class') == 'Folder']
    if len(roots) != 1:
        raise RuntimeError('Runtime house skin prototype folder missing or ambiguous')
    groups = roots[0].findall('Item')
    if len(groups) != len(expected):
        raise RuntimeError('Unexpected Runtime house skin prototype groups')
    for group in groups:
        parts = group.findall('Item')
        names = expected.pop(name(group), None)
        if (group.get('class') != 'Folder' or names is None or len(parts) != len(names)
                or {name(part) for part in parts if part.get('class') == 'MeshPart'} != names):
            raise RuntimeError(f'{name(group)}: invalid Runtime house skin prototypes')
