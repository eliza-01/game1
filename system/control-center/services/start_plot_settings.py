"""Start Plot authoring: independent picker and Studio-only preview preferences."""

import json
import re


_FIELDS = {'selectionEnabled', 'debugEnabled', 'debugPlotIndex', 'debugHouseSlug'}
LEGACY_DEBUG_HOUSE = 'house_level2_01'
_STARTER_BIND = 'house_level1_01'
_SLUG = re.compile(r'[a-z0-9][a-z0-9_]{0,63}')


def normalize_start_plot(value, base=None):
    if not isinstance(value, dict) or set(value) - _FIELDS:
        raise ValueError('Start Plot: неизвестные настройки.')
    result = {'selectionEnabled': False, 'debugEnabled': True, 'debugPlotIndex': 0,
              'debugHouseSlug': LEGACY_DEBUG_HOUSE, **(base or {}), **value}
    for key in ('selectionEnabled', 'debugEnabled'):
        if type(result[key]) is not bool:
            raise ValueError(f'Start Plot: {key} должен быть включён или выключен.')
    index = result['debugPlotIndex']
    if type(index) is not int or not 0 <= index <= 50:
        raise ValueError('Start Plot: номер участка должен быть целым от 0 (Авто) до 50.')
    slug = result['debugHouseSlug']
    if not isinstance(slug, str) or not _SLUG.fullmatch(slug):
        raise ValueError('Start Plot: выберите тестовый дом из Real Estate.')
    return result


def effective_start_plot(payload):
    inherited = {'selectionEnabled': payload.get('characterCreation', {}).get('enabled') is True}
    return normalize_start_plot(payload.get('startPlot', {}), inherited)


def _records(path):
    try:
        data = json.loads(path.read_text(encoding='utf-8'))
    except (OSError, ValueError):
        return ()
    rows = data.get('items') if isinstance(data, dict) else None
    return (row for row in rows if isinstance(row, dict)) if isinstance(rows, list) else ()


def start_plot_choices(root, selected=LEGACY_DEBUG_HOUSE):
    """Authoring choices from published Studio-syncable houses and starter binds."""
    base = root / 'assets/manifests'
    by_slug = {}
    for row in _records(base / 'real-estate-placements.json'):
        slug, index = row.get('houseSlug'), row.get('plotIndex')
        if isinstance(slug, str) and _SLUG.fullmatch(slug) and type(index) is int and 1 <= index <= 50:
            by_slug.setdefault(slug, set()).add(index)
    starter = by_slug.get(_STARTER_BIND, set())
    houses = []
    for row in _records(base / 'real-estate.json'):
        slug = row.get('slug')
        if not isinstance(slug, str) or row.get('status') != 'PUBLISHED':
            continue
        model_id = str(row.get('model_asset_id') or '').strip()
        plots = sorted(starter & by_slug.get(slug, set()))
        if not re.fullmatch(r'(?:rbxassetid://)?[1-9][0-9]*', model_id) or not plots:
            continue
        level = row.get('house_level')
        houses.append({'slug': slug, 'level': level if type(level) is int else 0,
                       'variant': str(row.get('variant') or ''), 'plots': plots})
    houses.sort(key=lambda row: (row['level'], row['slug']))
    by_house = {row['slug']: row['plots'] for row in houses}
    return {'starter': sorted(starter), 'debug': by_house.get(selected, []), 'houses': houses}


def update_start_plot(root, patch, base):
    updated = normalize_start_plot(patch, base)
    new_house = updated['debugHouseSlug'] != base['debugHouseSlug']
    index = updated['debugPlotIndex']
    new_index = index != base['debugPlotIndex']
    if new_house or (index and new_index):
        choices = start_plot_choices(root, updated['debugHouseSlug'])
        if new_house and not choices['debug']:
            raise ValueError('Start Plot: у тестового дома нет опубликованной модели и совместимого участка.')
        if index and (new_index or new_house and updated['debugEnabled']):
            kind = 'debug' if updated['debugEnabled'] else 'starter'
            if index not in choices[kind]:
                raise ValueError('Start Plot: выберите совместимый участок для этого дома или «Авто».')
    return updated
