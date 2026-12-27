"""Animation compatibility follows the published rig, never the outfit."""
import json
import math
import sqlite3
from character_core.part_names import skeleton_matches

BIND_TOLERANCE = 2e-5


def _published(row):
    return (row.get('kind') == 'rig' and row.get('revision') == row.get('published_revision')
            and str(row.get('model_asset_id') or '').isdigit() and int(row['model_asset_id']) > 0)


def _bones(record):
    bones = json.loads(record['metadata_json'])['bones']
    if not bones or any(len(b['matrix']) != 16 or not all(math.isfinite(x) for x in b['matrix']) for b in bones):
        raise ValueError('invalid published rig bind matrices')
    return bones


def may_sync_profile(db, character, previous):
    """Never bless an unknown or structurally changed skeleton on a read/save."""
    current = character.get('skeleton_signature') or ''
    if previous == current:
        return True
    if not previous or not current or character.get('visual_mode') != 'assembly':
        return False
    try:
        recipe = json.loads(character['assembly_json'])
        rig_id = recipe['rig_id']
        records = [dict(r) for r in db.execute("SELECT * FROM character_component_records WHERE kind='rig' AND id=?", (rig_id,))]
        records.extend(json.loads(r[0]) for r in db.execute("SELECT record_json FROM character_component_history WHERE kind='rig' AND component_id=?", (rig_id,)))
        candidates = [r for r in records if _published(r) and r.get('rig_id') == rig_id]
        old = next(r for r in candidates if r['content_sha256'] == previous)
        new = next(r for r in candidates if r['content_sha256'] == current and (recipe.get('rig_revision') is None or recipe['rig_revision'] == r['published_revision']))
        if character.get('armature_name') != rig_id + '_armature':
            return False
        skeleton_matches(_bones(old), _bones(new), tolerance=BIND_TOLERANCE)
        return True
    except (ValueError, KeyError, TypeError, StopIteration, sqlite3.Error):
        return False
