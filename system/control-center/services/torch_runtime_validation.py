"""M713 authored torch FX contract: saved native emitters, not local preview assets."""
from xml.etree import ElementTree as ET
import re

ANCHOR = 'Game1FireDirectionBlock'
EMITTER = 'Game1BlockFire'
PREVIEWS = {'TorchBlockPreview', 'TorchFlipbookPreview'}
# Concrete BasePart classes serialized by Studio (including imported meshes/CSG).
FIRE_OWNERS = {'Bone', 'Part', 'MeshPart', 'WedgePart', 'CornerWedgePart',
               'TrussPart', 'UnionOperation', 'IntersectOperation', 'NegateOperation',
               'Seat', 'VehicleSeat', 'SpawnLocation', 'SkateboardPlatform', 'FlagStand'}


def name(node):
    return node.findtext('./Properties/string[@name="Name"]') or node.get('class', '')


def image_id(emitter):
    values = [p for p in emitter.findall('./Properties/*')
              if p.get('name') in ('Texture', 'TextureContent')]
    result = set()
    for prop in values:
        if prop.tag == 'Content' and len(prop) == 1 and prop[0].tag in ('uri', 'url', 'Url'):
            raw = prop[0].text or ''
        elif prop.tag == 'string':
            raw = prop.text or ''
        else:
            raise ValueError('Block Fire requires a published Image Asset ID (no object/local content)')
        match = re.fullmatch(r'(?:rbxassetid://|https?://(?:www\.)?roblox\.com/asset/?\?id=|https?://assetdelivery\.roblox\.com/v1/asset/?\?id=)([1-9][0-9]*)', raw.strip())
        if not match:
            raise ValueError('Block Fire requires a published Image Asset ID (no rbxtemp/local content)')
        result.add(match.group(1))
    if len(result) != 1:
        raise ValueError('Block Fire missing or conflicting published image IDs')
    return next(iter(result))


def inventory(tree):
    """Return exact saved emitter properties by referent, before and after compilation.

    This is an offline structure/URI check, not cloud moderation validation.
    No mutations, no scan of Roblox runtime or requests to Roblox.
    """
    result = {}
    def walk(node, parent=None, grandparent=None):
        cls, label = node.get('class'), name(node)
        if cls == 'Attachment' and label in PREVIEWS and parent is not None and parent.get('class') in FIRE_OWNERS:
            raise ValueError(f'Temporary torch preview {label} must be replaced in Fire Tuner before Runtime build')
        if cls == 'ParticleEmitter' and label == EMITTER:
            if (parent is None or parent.get('class') != 'Attachment' or name(parent) != ANCHOR
                    or grandparent is None or grandparent.get('class') not in FIRE_OWNERS):
                raise ValueError('Block Fire must be mounted under the canonical Bone / Part Attachment')
            ref = node.get('referent')
            if not ref or ref in result:
                raise ValueError('Block Fire requires a unique saved XML referent')
            result[ref] = (image_id(node), ET.tostring(node.find('Properties'), encoding='unicode'))
        if cls in FIRE_OWNERS:
            anchors = [n for n in node.findall('Item') if n.get('class') == 'Attachment' and name(n) == ANCHOR]
            if anchors:
                effects = [n for anchor in anchors for n in anchor.findall('Item')
                           if n.get('class') == 'ParticleEmitter' and name(n) == EMITTER]
                if len(anchors) != 1 or len(effects) != 1:
                    raise ValueError(f'{label}: duplicate or incomplete Block Fire')
                legacy = [n for n in node.findall('Item') if n.get('class') == 'Fire']
                legacy += [n for anchor in node.findall('Item') if anchor.get('class') == 'Attachment'
                           for n in anchor.findall('Item') if n.get('class') == 'Fire']
                if legacy:
                    raise ValueError(f'{label}: Block Fire and legacy Fire coexist; replace in Fire Tuner')
        for child in node.findall('Item'):
            if cls == 'Folder' and label == 'system' and parent is not None and parent.get('class') == 'Workspace' and name(child) == 'Game1Authoring':
                continue
            walk(child, node, parent)
    for workspace in tree.getroot().findall('Item'):
        if workspace.get('class') == 'Workspace':
            walk(workspace)
    return result
