"""Non-combat tool profile catalog, shared with Luau through one StringValue."""
from pathlib import Path
import json
import re
from . import equipment_grade_policy

MANIFEST = 'src/shared/balance/ToolProfileData.model.json'

def load(root):
    path = Path(root) / MANIFEST
    if not path.is_file():
        return {}
    model = json.loads(path.read_text(encoding='utf-8'))
    data = json.loads(model['properties']['Value'])
    if model['className'] != 'StringValue' or data['schemaVersion'] != 1:
        raise ValueError('Invalid tool profile catalog')
    result = {}
    for row in data['profiles']:
        if (set(row) != {'id','type','level'} or row['type'] != 'fishing_rod'
                or not re.fullmatch(r'tool_[a-z0-9_]+', row['id'])
                or row['id'] in result or type(row['level']) is not int or not 1 <= row['level'] <= 100):
            raise ValueError('Invalid tool profile')
        result[row['id']] = row
    return result


def equipment_grade(level):
    """Grade classification; the established item-level gate is independent."""
    return equipment_grade_policy.grade(level)
