"""M755a: preserve standalone authored Extra Range and opt-in resident landmarks.

The Roblox attribute binary is opaque to this compiler. Validate the marker
presence, allowed classes/ownership and exact XML evidence across compilation;
Luau validates numeric values before authoring and at consumption.
"""
import base64
import binascii
from xml.etree import ElementTree as ET
from .workspace_system_folders import AUTHORING, in_root

HIDE = b'Game1ExtraRangeHide'
FULL = b'Game1ExtraRangeFull'
TAG = b'Game1ExtraRangeVisual'
RESIDENT = b'Game1ExtraResidentPrevious'
WATER = b'Game1WaterSurface'
PARTS = {'Part', 'MeshPart', 'WedgePart', 'CornerWedgePart', 'TrussPart', 'UnionOperation', 'IntersectOperation', 'NegateOperation'}
EFFECTS = {'PointLight', 'SpotLight', 'SurfaceLight', 'Fire', 'ParticleEmitter'}
MANAGED = (b'Game1DecoAssetSlug', b'Game1DecoInstanceId', b'Game1RealEstateSlug', b'Game1MnpcKind', b'CharacterOwnerUserId', b'Game1LandscapePainter')


def _binary(node, prop):
    value = node.findtext(f'./Properties/BinaryString[@name="{prop}"]') or ''
    try:
        return base64.b64decode(''.join(value.split()), validate=True)
    except (ValueError, binascii.Error):
        return b''  # other modules validate their own opaque data


def inventory(tree, selected_paths=()):
    ranges, residents = {}, {}
    selected_paths = set(selected_paths)

    def walk(node, parent_path='', managed=False, folder_chain=True):
        cls = node.get('class')
        name = node.findtext('./Properties/string[@name="Name"]') or cls
        path = f'{parent_path}.{name}' if parent_path else name
        attrs = _binary(node, 'AttributesSerialize')
        tags = _binary(node, 'Tags').split(b'\0')
        managed = managed or path in selected_paths or any(a in attrs for a in MANAGED) or (in_root(path, AUTHORING) or path.startswith('Workspace.Plots.'))
        has_range = HIDE in attrs or FULL in attrs or TAG in tags
        resident = RESIDENT in attrs
        if has_range or resident:
            if managed:
                raise ValueError(f'{path}: Extra Range is supported only on standalone scenery; managed placement LOD is not ready')
            ref = node.get('referent')
            if not ref or ref in ranges or ref in residents:
                raise ValueError(f'{path}: missing/duplicate Extra Range referent')
            if resident:
                if has_range or cls != 'Model' or not folder_chain or node.findtext('./Properties/token[@name="ModelStreamingMode"]') != '2':
                    raise ValueError(f'{path}: invalid resident landmark Model/streaming mode')
                descendants = list(node.iter('Item'))[1:]
                parts = [d for d in descendants if d.get('class') in PARTS]
                if not 1 <= len(parts) <= 32 or any(d.findtext('./Properties/bool[@name="Anchored"]') != 'true' for d in parts):
                    raise ValueError(f'{path}: resident landmark must contain 1–32 anchored Parts')
                if any(d.get('class') in ('Script', 'LocalScript', 'ModuleScript', 'Humanoid', 'PackageLink') or any(a in _binary(d,'AttributesSerialize') for a in MANAGED) for d in descendants):
                    raise ValueError(f'{path}: resident landmark contains managed or dynamic objects')
                residents[ref] = (path, ET.tostring(node, encoding='unicode'))
            else:
                if HIDE not in attrs or (cls in PARTS) != (TAG in tags) or cls not in PARTS | EFFECTS:
                    raise ValueError(f'{path}: incomplete or unsupported Extra Range target')
                if FULL in attrs and (cls != 'Part' or WATER not in tags):
                    raise ValueError(f'{path}: FULL animation radius requires a Water Tuner Part')
                if cls == 'ParticleEmitter' and b'Game1BlockFire' not in attrs:
                    raise ValueError(f'{path}: Extra Range requires a Block Fire emitter')
                ranges[ref] = (path, cls, ET.tostring(node.find('Properties'), encoding='unicode'))
        for child in node.findall('Item'):
            walk(child, path, managed, folder_chain and cls in ('Workspace', 'Folder'))

    for node in tree.getroot().findall('Item'):
        if node.get('class') == 'Workspace':
            walk(node)
    return ranges, residents
