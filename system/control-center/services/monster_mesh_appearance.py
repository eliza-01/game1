"""Per-FBX-mesh monster overrides. Unset meshes retain the existing import policy."""
from . import mesh_visual_appearance as appearance
from pathlib import Path
from .texture_atlas_registry import parse_filename


def mesh_names(analysis):
    return [str(m['name']) for m in analysis.get('meshes', [])
            if m.get('name') and str(m['name']).casefold() != 'rig_carrier']


def validated(analysis, raw, slots):
    if not isinstance(raw, dict):
        raise ValueError('meshAppearance must be an object')
    names = mesh_names(analysis)
    result = {}
    for name, entry in raw.items():
        if names.count(name) != 1:
            raise ValueError(f'{name}: expected one authored visual MeshPart')
        if not isinstance(entry, dict):
            raise ValueError(f'{name}: expected mesh appearance settings')
        sided = entry.get('doubleSided')
        if 'doubleSided' in entry and type(sided) is not bool:
            raise ValueError(f'{name}: doubleSided must be boolean')
        if entry.get('appearanceMode') == 'imported':
            if type(sided) is not bool:
                raise ValueError(f'{name}: imported appearance override requires doubleSided')
            result[name] = dict(appearanceMode='imported', doubleSided=sided)
            continue
        mode, material, color = appearance.validated(entry.get('appearanceMode'),
            entry.get('visualMaterial'), entry.get('visualColor'))
        alpha = entry.get('alphaEnabled', False)
        if type(alpha) is not bool:
            raise ValueError(f'{name}: alphaEnabled must be boolean')
        slot = str(entry.get('textureSlot') or '')
        if appearance.uses_atlas(mode):
            if slot not in slots:
                raise ValueError(f'{name}: choose a registered monster texture for Atlas mode')
        else:
            if alpha:
                raise ValueError(f'{name}: alpha transparency requires an atlas')
            slot = ''
        result[name] = dict(appearanceMode=mode, visualMaterial=material,
                            visualColor=color, alphaEnabled=alpha, textureSlot=slot)
        if type(sided) is bool:
            result[name]['doubleSided'] = sided
    return result


def active_textures(row):
    """Retain legacy slots for inherited meshes; explicit-only rigs need only selected slots."""
    import json
    textures = row.get('textures') or []
    overrides = row.get('meshAppearance') or {}
    names = row.get('meshParts') or []
    if not names and overrides:
        names = mesh_names(json.loads(row.get('skeleton_json') or '{}'))
    if not names or any(name not in overrides or overrides[name].get('appearanceMode') == 'imported' for name in names):
        # One visual mesh can have only one inherited colour atlas. Resolution
        # variants of its own named atlas are alternatives, not extra meshes.
        # The last registered/updated variant is the user's choice. Preserve
        # older files and IDs; never infer a choice across unrelated families.
        if len(names) == 1 and len(textures) > 1 and not any(t.get('sharedAtlasVariantId') for t in textures):
            try:
                parsed = [parse_filename(Path(t.get('source_path') or '').name) for t in textures]
            except ValueError:
                return textures
            if all(p and p['atlasKey'] == row.get('slug') for p in parsed):
                latest = max(t.get('updated_at') or 0 for t in textures)
                candidates = [t for t in textures if (t.get('updated_at') or 0) == latest]
                if latest and len(candidates) == 1:
                    return candidates
        return textures
    slots = {v['textureSlot'] for v in overrides.values() if appearance.uses_atlas(v['appearanceMode'])}
    return [t for t in textures if t['slot'] in slots]
