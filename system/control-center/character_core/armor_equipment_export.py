"""Published armor set projection, resolved against each playable rig."""
import json
from services.projection_io import atomic_text
from character_core.assemblies import lua_table
from character_core.armor import ARMOR_SLOTS, complete_equipment_slots


def write_catalog(root, assemblies, characters):
    sets={}
    if assemblies is not None:
        from sqlite_connection import connect
        with connect(assemblies.db) as db:
            entries=[dict(row) for row in db.execute('SELECT id,display_name,armor_type FROM armor_sets ORDER BY id')]
        for entry in entries:
            variants={}
            for char in characters:
                base=char.get('assembly_resolved') or {}
                recipe=char.get('assembly') or {}
                if not base.get('ready') or not recipe: continue
                resolved=assemblies.resolve(dict(recipe, armor_set_id=entry['id'], part_materials={k:v for k,v in (recipe.get('part_materials') or {}).items() if k not in ARMOR_SLOTS}))
                parts={k:v for k,v in resolved.get('parts',{}).items() if k in ARMOR_SLOTS}
                if resolved.get('ready') and resolved.get('rig')==base.get('rig') and complete_equipment_slots(parts) and all(not p.get('attachment') for p in parts.values()):
                    variants[char['id']]=dict(rig=resolved['rig'],parts=parts)
            sets[entry['id']]=dict(name=entry['display_name'],type=entry['armor_type'],archetypes=variants)
    payload=dict(schemaVersion=1,sets=sets)
    atomic_text(root/'assets/manifests/armor-equipment.json',json.dumps(payload,ensure_ascii=False,indent=2)+'\n')
    atomic_text(root/'src/shared/character/ArmorSetRegistry.luau','-- Generated from published armor sets; do not edit.\nreturn table.freeze('+lua_table(payload)+')\n')
    return payload


def verify_catalog(root):
    payload=json.loads((root/'assets/manifests/armor-equipment.json').read_text(encoding='utf8'))
    expected='-- Generated from published armor sets; do not edit.\nreturn table.freeze('+lua_table(payload)+')\n'
    if (root/'src/shared/character/ArmorSetRegistry.luau').read_text(encoding='utf8')!=expected:
        raise ValueError('Armor equipment Runtime projection is stale')
    characters={r['id']:r for r in json.loads((root/'assets/manifests/character-archetypes.json').read_text(encoding='utf8'))['archetypes']}
    for key,row in payload['sets'].items():
        for identity,variant in row['archetypes'].items():
            if identity not in characters or variant['rig']!=characters[identity]['assembly']['rig'] or not complete_equipment_slots(variant['parts']):
                raise ValueError('Armor set rig/part projection mismatch: '+key+' / '+identity)
