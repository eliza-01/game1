"""M740: validate opaque saved water tags/properties and reject session images."""
import base64
import binascii
from xml.etree import ElementTree as ET

TAG = b'Game1WaterSurface'
PREVIEWS = {'Game1WaterLiveBase', 'Game1WaterLivePattern', 'Game1WaterLiveRipples', 'Game1WaterPreview',
            'Game1WaterBase', 'Game1WaterRipples', 'Game1WaterRipplePreview'}


def inventory(tree):
    result = {}
    def walk(node):
        cls = node.get('class')
        name = node.findtext('./Properties/string[@name="Name"]') or cls
        if name in PREVIEWS and cls in ('Texture', 'Decal', 'SurfaceGui'):
            raise ValueError(f'Temporary water preview {name} must not be saved; close Water Tuner / clean old preview')
        tags = node.findtext('./Properties/BinaryString[@name="Tags"]') or ''
        # Roblox serializes CollectionService tags as NUL-separated binary strings.
        try:
            decoded = base64.b64decode(''.join(tags.split()), validate=True)
        except (ValueError, binascii.Error):
            decoded = b''  # unrelated tags are not owned by this validator
        if TAG in decoded.split(b'\0'):
            ref = node.get('referent')
            attrs = node.findtext('./Properties/BinaryString[@name="AttributesSerialize"]') or ''
            if cls != 'Part' or not ref or ref in result or not attrs.strip():
                raise ValueError(f'{name}: incomplete authored Water Tuner surface')
            try:
                serialized = base64.b64decode(''.join(attrs.split()), validate=True)
            except (ValueError, binascii.Error) as err:
                raise ValueError(f'{name}: invalid water attributes') from err
            # Attribute names are part of Roblox's serialized attribute stream.
            if b'Game1WaterGroup' not in serialized or b'Game1WaterProfile' not in serialized:
                raise ValueError(f'{name}: missing water group/profile attributes')
            result[ref] = ET.tostring(node.find('Properties'), encoding='unicode')
        for child in node.findall('Item'):
            walk(child)
    for workspace in tree.getroot().findall('Item'):
        if workspace.get('class') == 'Workspace':
            walk(workspace)
    return result
