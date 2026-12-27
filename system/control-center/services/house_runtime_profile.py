"""House-level streaming switch; per-MeshPart distances belong to LOD Manager.

The old SQLite lod1/hide/hysteresis columns are legacy migration inputs only.
The shared LocationWorldStreamer owns all runtime state changes.
"""
from __future__ import annotations
from real_estate.contracts import HOUSE_NAME
from real_estate.rig_features import house_moving_meshes
from services.house_part_distances import validate as validate_part

DEFAULT={'mode':'off'}
MODES=('off','full','lod1')


def validate(slug: str, value: dict) -> dict:
    if not isinstance(slug,str) or not HOUSE_NAME.fullmatch(slug):
        raise ValueError('invalid house type')
    if not isinstance(value,dict) or set(value) != {'mode'} or value['mode'] not in MODES:
        raise ValueError('expected house streaming mode')
    return {'mode':value['mode']}


def settlement_modes_source(rows: list[dict]) -> str:
    """Project the canonical streaming mode independently of geometric plot bindings.

    Off/unknown types remain valid explicitly owned/debug placements, but are never
    candidates for generated decorative houses on empty lots.
    """
    lines = ['-- Generated from Real Estate streaming profiles. Do not edit.', 'return table.freeze({']
    seen = set()
    for house in sorted(rows, key=lambda row: row['slug']):
        slug = house['slug']
        if slug in seen:
            raise ValueError(f'duplicate house streaming profile: {slug}')
        seen.add(slug)
        profile = house.get('runtimeProfile') or DEFAULT
        mode = validate(slug, {'mode': profile['mode']})['mode']
        lines.append(f'    ["{slug}"] = "{mode}",')
    lines.append('})')
    return '\n'.join(lines) + '\n'


def readiness(house:dict, settings:dict, part_lods:dict, *, include_skin=True) -> dict:
    warnings=[]
    if house['status']!='PUBLISHED':
        warnings.append('Publish all house meshes and atlases before Runtime build')
    mode=settings['mode']
    active=0
    native = house_moving_meshes(house)
    for part in house.get('meshParts',[]):
        if part in native and not include_skin: continue
        slot=(house.get('partStreaming') or {}).get(part)
        if not slot:
            warnings.append(f'{part}: missing LOD Manager distances')
        else:
            try: validate_part({'lod1':slot['lod1'],'hide':slot['hide']})
            except (ValueError,KeyError) as exc: warnings.append(f'{part}: {exc}')
        if mode=='lod1' and part not in native:
            status=(part_lods.get(part) or {}).get('status','NOT_REGISTERED')
            if status=='PUBLISHED': active+=1
            elif status!='NOT_REGISTERED':
                warnings.append(f'{part}: LOD1 is {status}; publish it or reset the stale slot')
    if mode=='lod1' and active==0:
        warnings.append('Publish or reuse a per-part LOD1 model for at least one house part')
    return {'readyForCompilation': not warnings and mode!='off',
            'runtimeVerified': False, 'warnings': warnings}
