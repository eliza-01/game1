"""Compile saved, textureless Extra appearance without new geometry resources.

Unsupported texture/SurfaceAppearance stays verbatim in Workspace, never
silently falls through to the catalogue. XML is the source of exact values.
"""
import base64
import math
import struct

# Roblox Enum.Material serialized token values, Creator Hub enum reference.
# Explicit keys prevent catalogue UI ordering from changing token identity.
_MATERIALS = {
    'Plastic':256, 'SmoothPlastic':272, 'Neon':288, 'Wood':512, 'WoodPlanks':528,
    'Marble':784, 'Basalt':788, 'Slate':800, 'CrackedLava':804, 'Concrete':816,
    'Limestone':820, 'Granite':832, 'Pavement':836, 'Brick':848, 'Pebble':864,
    'Cobblestone':880, 'Rock':896, 'Sandstone':912, 'CorrodedMetal':1040,
    'DiamondPlate':1056, 'Foil':1072, 'Metal':1088, 'Grass':1280, 'LeafyGrass':1284,
    'Sand':1296, 'Fabric':1312, 'Snow':1328, 'Mud':1344, 'Ground':1360,
    'Asphalt':1376, 'Salt':1392, 'Ice':1536, 'Glacier':1552, 'Glass':1568,
    'ForceField':1584, 'Cardboard':2304, 'Carpet':2305, 'CeramicTiles':2306,
    'ClayRoofTiles':2307, 'RoofShingles':2308, 'Leather':2309, 'Plaster':2310, 'Rubber':2311,
}
_ATTR = b'Game1AppearanceOverride'


def verify_flag(row, model):
    value = model.findtext('./Properties/BinaryString[@name="AttributesSerialize"]') or ''
    try:
        raw = base64.b64decode(''.join(value.split()), validate=True)
    except ValueError as exc:
        raise ValueError(f"{row['path']}: invalid serialized attributes") from exc
    # Roblox attribute name length + name + Bool type byte + bool value.
    key = struct.pack('<I', len(_ATTR)) + _ATTR
    present = key in raw
    if _ATTR in raw and not present:
        raise ValueError(f"{row['path']}: invalid Extra attribute; rescan")
    enabled = False
    if present:
        offset = raw.index(key) + len(key)
        if raw.count(key) != 1 or raw[offset:offset+2] not in (b'\x03\x00', b'\x03\x01'):
            raise ValueError(f"{row['path']}: invalid Extra attribute; rescan")
        enabled = raw[offset+1] == 1
    if enabled != (row.get('appearanceOverride') is True):
        raise ValueError(f"{row['path']}: Extra flag differs from Scan; save and rescan")
    return enabled


def _property(mesh, names):
    if isinstance(names, str):
        names = (names,)
    values = [p for p in mesh.findall('./Properties/*') if p.get('name') in names]
    if len(values) != 1:
        raise ValueError('missing or duplicate ' + '/'.join(names))
    return values[0]


def _textureless(mesh):
    values = [p for p in mesh.findall('./Properties/*') if p.get('name') in ('TextureID', 'TextureId', 'TextureContent')]
    # Missing XML property is not evidence that TextureContent is empty.
    if not values:
        return False
    for p in values:
        if p.tag == 'Content' and len(p) == 1 and p[0].tag in ('null', 'uri', 'url') and not (p[0].text or '').strip() and not len(p[0]):
            continue
        if p.tag == 'string' and not (p.text or '').strip():
            continue
        return False
    return True


def _solid(mesh, evidence):
    if mesh.findall('./Item[@class="SurfaceAppearance"]') or evidence.get('surfaceAppearance') or evidence.get('texture') or not _textureless(mesh):
        raise ValueError('texture / SurfaceAppearance / opaque TextureContent')
    material = evidence['material']
    if material == 'ForceField' or material not in _MATERIALS:
        raise ValueError('unsupported solid material')
    token = _property(mesh, 'Material')
    if token.tag != 'token' or int(token.text) != _MATERIALS[material]:
        raise ValueError('Material differs from Scan')
    prop = _property(mesh, ('Color', 'Color3uint8'))
    if prop.tag == 'Color3uint8':
        packed = int(prop.text)
        if not 0 <= packed <= 0xffffffff:
            raise ValueError('invalid packed Color')
        rgb = [(packed >> shift & 255) / 255 for shift in (16,8,0)]
    elif prop.tag == 'Color3':
        rgb = [float(prop.findtext(axis)) for axis in ('R','G','B')]
    else:
        raise ValueError('unsupported Color format')
    if any(not math.isfinite(v) or not 0 <= v <= 1 for v in rgb):
        raise ValueError('invalid Color')
    hex_color = '#' + ''.join(f'{int(v*255+0.5):02X}' for v in rgb)
    if hex_color != evidence['color'].upper():
        raise ValueError('Color differs from Scan')
    # BasePart.MaterialVariant is the public API name; Roblox saves it under
    # MaterialVariantSerialized. Accept the API spelling in older XML fixtures,
    # but never select arbitrarily between duplicate/conflicting properties.
    variant = _property(mesh, ('MaterialVariantSerialized', 'MaterialVariant'))
    if variant.tag != 'string' or (variant.text or '') != evidence['materialVariant']:
        raise ValueError('MaterialVariant differs from Scan')
    result = {'material':material, 'color':rgb, 'materialVariant':variant.text or ''}
    for key in ('Transparency','Reflectance'):
        prop = _property(mesh, key)
        value = float(prop.text)
        if prop.tag != 'float' or not math.isfinite(value) or not 0 <= value <= 1:
            raise ValueError('invalid ' + key)
        result[key[0].lower()+key[1:]] = value
    for key in ('DoubleSided','CastShadow'):
        prop = _property(mesh, key)
        if prop.tag != 'bool' or prop.text not in ('true','false'):
            raise ValueError('invalid ' + key)
        result[key[0].lower()+key[1:]] = prop.text == 'true'
    return result


def compile_appearance(row, meshes, name):
    """Return solid profile or a clear per-instance resident reason.

    Never mutate the source row or XML. A fallback retains all original XML.
    """
    evidence = row.get('extraAppearance') or []
    by_name = {part['name']: part for part in evidence}
    if len(by_name) != len(evidence) or set(by_name) != {name(mesh) for mesh in meshes} or len(by_name) != len(meshes):
        return None, 'incomplete / ambiguous Extra mesh evidence'
    try:
        profiles = {name(mesh): _solid(mesh, by_name[name(mesh)]) for mesh in meshes}
    except (ValueError, TypeError, KeyError) as exc:
        return None, str(exc)
    first = next(iter(profiles.values()))
    if all(p == first for p in profiles.values()):
        return {'uniform': first}, None
    return {'parts': profiles}, None
