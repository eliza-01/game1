"""Remove authoring-only Plot house previews before static Runtime LOD planning.

ProceduralSettlement owns the actual houses at runtime. ServerStorage templates,
Plot folders, placement bindings and non-preview houses are not modified.
"""
from collections import Counter
import base64
import math
import re
import struct

MARKER = 'Game1PlotHousePreview'
HOUSE = re.compile(r'house_level[1-9]\d*_\d{2}\Z')


def _name(node):
    return node.findtext('./Properties/string[@name="Name"]', '')


def _children(node):
    return node.findall('Item')


def _attributes_if_preview(node):
    # The canonical preview writer stores scalar attributes (strings, bools,
    # numbers). Parse these explicitly rather than matching a byte substring
    # inside an unrelated string attribute; unknown shape fails closed.
    raw_text = node.findtext('./Properties/BinaryString[@name="AttributesSerialize"]') or ''
    try:
        raw = base64.b64decode(''.join(raw_text.split()), validate=True)
    except ValueError as exc:
        raise ValueError('Plot preview: invalid serialized attributes') from exc
    if MARKER.encode() not in raw:
        return None
    offset = 0
    def take(size):
        nonlocal offset
        if offset + size > len(raw):
            raise ValueError('Plot preview: truncated serialized attributes')
        value = raw[offset:offset+size]
        offset += size
        return value
    def uint(): return struct.unpack('<I', take(4))[0]
    def text():
        return take(uint()).decode('utf-8')
    result = {}
    count = uint()
    if count > 1000:
        raise ValueError('Plot preview: invalid serialized attribute count')
    for _ in range(count):
        key = text(); kind = take(1)
        if key in result:
            raise ValueError('Plot preview: duplicate attribute ' + key)
        if kind == b'\x02': value = text()
        elif kind == b'\x03':
            encoded = take(1)
            if encoded not in (b'\x00', b'\x01'):
                raise ValueError('Plot preview: invalid boolean attribute')
            value = encoded == b'\x01'
        elif kind == b'\x06': value = struct.unpack('<d', take(8))[0]
        elif kind == b'\x05': value = struct.unpack('<f', take(4))[0]
        else: raise ValueError('Plot preview: unsupported serialized attribute type; verify in Studio')
        result[key] = value
    if offset != len(raw):
        raise ValueError('Plot preview: invalid trailing attribute data')
    if MARKER not in result:
        return None
    if type(result[MARKER]) is not bool:
        raise ValueError('Plot preview: invalid preview flag')
    return result if result[MARKER] else None


def _previews(tree):
    workspaces = [node for node in _children(tree.getroot()) if node.get('class') == 'Workspace']
    if len(workspaces) != 1:
        raise ValueError('Plot preview: expected one Workspace')
    plan = []
    seen = set()
    def walk(parent, path):
        for node in _children(parent):
            name = _name(node)
            here = path + (name,)
            if node.get('class') == 'Model':
                attrs = _attributes_if_preview(node)
                if attrs is not None:
                    index = attrs.get('Game1PlotIndex')
                    if (len(here) != 5 or here[:2] != ('Workspace', 'Plots')
                            or here[3] != 'Houses' or parent.get('class') != 'Folder'
                            or type(index) not in (int,float) or not math.isfinite(index)
                            or not 1 <= index <= 50 or index != int(index)
                            or here[2] != f'{int(index):02d}' or not HOUSE.fullmatch(name)
                            or attrs.get('Game1RealEstateSlug') != name
                            or attrs.get('Game1RealEstateTemplate') is True
                            or int(index) in seen):
                        raise ValueError('Plot preview: unexpected or duplicate managed identity ' + '.'.join(here))
                    seen.add(int(index))
                    plan.append((parent, node, name))
                    continue
            walk(node, here)
    walk(workspaces[0], ('Workspace',))
    return plan


def strip(tree):
    plan = _previews(tree)
    removed = {node for _, root, _ in plan for node in root.iter('Item')}
    refs = {node.get('referent') for node in removed}
    if None in refs or '' in refs or len(refs) != len(removed):
        raise ValueError('Plot preview: missing or duplicate XML referent')
    if refs:
        for node in tree.getroot().iter('Item'):
            if node in removed:
                continue
            if node.get('referent') in refs:
                raise ValueError('Plot preview: duplicate retained referent')
            if any((ref.text or '').strip() in refs for ref in
                   node.findall('./Properties/Ref') + node.findall('./Properties/Content/object')):
                raise ValueError('Plot preview: external reference into preview from ' + _name(node))
    for parent, node, _ in plan:
        parent.remove(node)
    return refs, {'houses': len(plan), 'instances': len(refs),
                  'byType': dict(Counter(slug for _, _, slug in plan))}


def assert_absent(tree):
    if _previews(tree):
        raise RuntimeError('Editor-only Plot house preview leaked into Runtime Place')
