"""Validated, atomic authoring for shared heat-source tuning.

One JSON source generates an immutable shared Luau value module. Control Center
never evaluates user-provided Luau or writes arbitrary project paths.
"""
from __future__ import annotations

import json
import math
import os
from pathlib import Path
from tempfile import NamedTemporaryFile
from threading import RLock

from real_estate.contracts import HOUSE_NAME, SLUG

ROOT = Path(__file__).resolve().parents[3]
SOURCE = ROOT / 'config/mechanics/fireplace.json'
OUTPUT = ROOT / 'src/shared/world/FireplaceMechanicsTuning.luau'
FIELD_LIMITS = {
    'FuelDurationSeconds': (5, 7200),
    'EmbersDurationSeconds': (5, 7200),
    'CampfireDurationSeconds': (5, 7200),
    'CookingSecondsOnFire': (1, 3600),
    'CookingSecondsOnEmbers': (1, 3600),
}
# Per-house factors multiply the canonical published model scale; absent = 1.
SCALE_KEY = 'HouseAttachmentScales'
SCALE_LIMITS = (0.05, 10)
SCALE_FIELDS = ('FuelScale', 'PotScale')
LOCK = RLock()


def validate(data: dict) -> dict:
    if not isinstance(data, dict) or set(data) != set(FIELD_LIMITS) | {SCALE_KEY}:
        raise ValueError('complete Fireplace settings object required')
    result = {}
    for field, (minimum, maximum) in FIELD_LIMITS.items():
        value = data[field]
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            raise ValueError(f'{field} must be a number')
        if not math.isfinite(value) or int(value) != value or not minimum <= value <= maximum:
            raise ValueError(f'{field} must be an integer between {minimum} and {maximum}')
        result[field] = int(value)
    scales = data[SCALE_KEY]
    if not isinstance(scales, dict):
        raise ValueError(f'{SCALE_KEY} must be an object')
    result[SCALE_KEY] = {}
    for slug, factors in scales.items():
        if not isinstance(slug, str) or not SLUG.fullmatch(slug) or not HOUSE_NAME.fullmatch(slug) or slug.endswith('_remesh'):
            raise ValueError('Invalid house attachment scale slug')
        if not isinstance(factors, dict) or set(factors) != set(SCALE_FIELDS):
            raise ValueError(f'{slug}: FuelScale and PotScale are required')
        normalized = {}
        for field in SCALE_FIELDS:
            value = factors[field]
            if type(value) not in (int, float) or not SCALE_LIMITS[0] <= value <= SCALE_LIMITS[1]:
                raise ValueError(f'{slug}.{field} must be a finite number between {SCALE_LIMITS[0]} and {SCALE_LIMITS[1]}')
            normalized[field] = float(value)
        if any(value != 1 for value in normalized.values()):
            result[SCALE_KEY][slug] = normalized
    result[SCALE_KEY] = dict(sorted(result[SCALE_KEY].items()))
    return result


def render_luau(settings: dict) -> str:
    settings = validate(settings)
    return ('-- Generated from config/mechanics/fireplace.json. Change in Mechanics / Sockets UI.\n'
            '-- Keep this a pure, immutable value contract for server/client consumers.\n'
            'return table.freeze({\n'
            + ''.join(f'    {key} = {settings[key]},\n' for key in FIELD_LIMITS)
            + '    HouseAttachmentScales = table.freeze({\n'
            + ''.join(f'        ["{slug}"] = table.freeze({{FuelScale = {row["FuelScale"]}, PotScale = {row["PotScale"]}}}),\n'
                      for slug, row in settings[SCALE_KEY].items())
            + '    }),\n})\n')


def load() -> dict:
    with LOCK:
        data = json.loads(SOURCE.read_text(encoding='utf-8'))
        return validate(data)


def _atomic(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile('w', encoding='utf-8', newline='\n',
                            prefix='.fireplace_', suffix='.tmp', dir=path.parent,
                            delete=False) as handle:
        temp = Path(handle.name)
        try:
            handle.write(content)
            handle.flush()
            os.fsync(handle.fileno())
        except BaseException:
            temp.unlink(missing_ok=True)
            raise
    try:
        os.replace(temp, path)
    finally:
        temp.unlink(missing_ok=True)


def verify(root=ROOT) -> None:
    with LOCK:
        source = root / 'config/mechanics/fireplace.json'
        output = root / 'src/shared/world/FireplaceMechanicsTuning.luau'
        if output.read_text(encoding='utf-8') != render_luau(json.loads(source.read_text(encoding='utf-8'))):
            raise ValueError('Fireplace mechanics tuning projection is stale')


def save(values: dict, expected: dict) -> dict:
    with LOCK:
        previous = load()
        if previous != validate(expected):
            raise ValueError('Fireplace settings were changed elsewhere; refresh before saving')
        settings = validate(values)
        old_luau = OUTPUT.read_text(encoding='utf-8') if OUTPUT.exists() else None
        old_json = SOURCE.read_text(encoding='utf-8')
        try:
            _atomic(SOURCE, json.dumps(settings, ensure_ascii=False, indent=2) + '\n')
            _atomic(OUTPUT, render_luau(settings))
        except BaseException:
            # Do not leave divergent source/runtime tuning on an IO failure.
            _atomic(SOURCE, old_json)
            if old_luau is not None:
                _atomic(OUTPUT, old_luau)
            raise
        return settings
