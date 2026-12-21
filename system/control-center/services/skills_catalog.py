"""PostgreSQL skill authoring and deterministic server-readable projection."""
import math
import re
from pathlib import Path
from threading import RLock

from animation_core.common import SKILL_ID_PATTERN

from .economy_postgres import EconomyDatabase
from .sound_timelines import atomic_text
from .gameplay_icon_library import DEFAULTS as ICON_KEYS
from . import skill_presentation


STARTER_DESTINATIONS = {"town_teleport": "square", "house_teleport": "plot"}


def validate(row):
    if not isinstance(row, dict) or set(row) - {'presentation'} != {'id', 'kind', 'rank', 'castMs', 'cooldownMs', 'iconKey', 'name', 'description', 'effect'}:
        raise ValueError('Invalid skill definition fields')
    if not isinstance(row['id'], str) or not re.fullmatch(SKILL_ID_PATTERN, row['id']):
        raise ValueError('Invalid skill ID')
    if row['kind'] not in ('spell', 'physical'):
        raise ValueError('Invalid skill kind')
    for key, low, high in (('rank', 1, 1000), ('castMs', 0, 3600000), ('cooldownMs', 0, 86400000)):
        if type(row[key]) is not int or not low <= row[key] <= high:
            raise ValueError('Invalid ' + key)
    if not isinstance(row['iconKey'], str) or row['iconKey'] not in ICON_KEYS:
        raise ValueError('Invalid iconKey')
    for key in ('name', 'description'):
        value = row[key]
        if not isinstance(value, dict) or not isinstance(value.get('en-us'), str) or not value['en-us'].strip() or any(
            not isinstance(locale, str) or not re.fullmatch(r'[a-z]{2}-[a-z]{2}', locale)
            or not isinstance(text, str) or len(text) > 1024 for locale, text in value.items()
        ):
            raise ValueError('Invalid localized ' + key)
    effect = row['effect']
    if (row['id'] == 'sweet_home' or not isinstance(effect, dict) or set(effect) != {'type', 'destination'}
        or effect['type'] != 'teleport' or effect['destination'] not in ('square', 'plot')
        or (row['id'] in STARTER_DESTINATIONS and effect['destination'] != STARTER_DESTINATIONS[row['id']])):
        raise ValueError('Unsupported skill effect')
    if "presentation" in row:
        presentation = skill_presentation.validate_shape(row["presentation"])
        animation = presentation.get("animation")
        if animation and animation["scope"] == "skill":
            if animation["slot"] == "cast":
                if row["kind"] != "spell":
                    raise ValueError("Shared cast animations are available only for spells")
            elif (animation["slot"] != row["id"] + "_cast"
                  and not (animation["slot"] == "sweet_home_cast" and row["id"] in STARTER_DESTINATIONS)):
                raise ValueError("Skill cast animation must match this skill ID")
        row = dict(row)
        if presentation:
            row["presentation"] = presentation
        else:
            del row["presentation"]
    return row


def _luau(value):
    if isinstance(value, str):
        return '"' + ''.join(('\\%03d' % ord(ch)) if ord(ch) < 32 or ord(ch) == 127
                             else '\\' + ch if ch in ('"', '\\') else ch for ch in value) + '"'
    if isinstance(value, bool):
        return 'true' if value else 'false'
    if isinstance(value, int) or (isinstance(value, float) and math.isfinite(value)):
        return repr(value)
    if isinstance(value, list):
        return '{' + ','.join(_luau(item) for item in value) + '}'
    if isinstance(value, dict):
        return '{' + ','.join('[' + _luau(key) + ']=' + _luau(value[key]) for key in sorted(value)) + '}'
    raise ValueError('Unsupported projection value')


class SkillsCatalog:
    def __init__(self, root):
        self.root = Path(root)
        self.database = EconomyDatabase(root)
        self.lock = RLock()

    def _snapshot(self, db):
        revision = db.execute('SELECT revision FROM skill_catalog_state WHERE singleton FOR UPDATE').fetchone()['revision']
        rows = db.execute('SELECT skill_id, definition FROM skill_definitions ORDER BY skill_id').fetchall()
        skills = []
        for record in rows:
            row = validate(record['definition'])
            if row['id'] != record['skill_id']:
                raise ValueError('Skill identity mismatch')
            skills.append(row)
        return {'revision': revision, 'skills': skills}

    def snapshot(self):
        with self.database.connect() as db:
            return self._snapshot(db)

    def presentation_options(self):
        return skill_presentation.options(self.root)

    def authoring_snapshot(self, snapshot=None):
        data = self.snapshot() if snapshot is None else snapshot
        try:
            return dict(data, presentationOptions=self.presentation_options())
        except (ValueError, OSError, TypeError, KeyError) as error:
            return dict(data, presentationOptions={'vfx': [], 'animation': [], 'sound': [], 'castProp': []},
                        presentationOptionsError=str(error))

    def _validate_presentation(self, rows):
        presentations = [row['presentation'] for row in rows if row.get('presentation')]
        if presentations:
            choices = self.presentation_options()
            for presentation in presentations:
                skill_presentation.validate_references(presentation, choices)

    @staticmethod
    def _projection(data):
        return '-- Generated from PostgreSQL skill catalog; do not edit.\nreturn ' + _luau(data) + '\n'

    def verify(self):
        with self.database.connect() as db:
            data = self._snapshot(db)
            self._validate_presentation(data['skills'])
            path = self.root / 'src/shared/skills/SkillCatalog.luau'
            if not path.is_file() or path.read_text(encoding='utf-8') != self._projection(data):
                raise RuntimeError('Skill catalog projection is stale; export again before Runtime Build')
            return data

    def save(self, payload):
        if not isinstance(payload, dict) or type(payload.get('revision')) is not int:
            raise ValueError('Expected catalog revision')
        row = validate(payload.get('skill'))
        from psycopg.types.json import Jsonb
        with self.lock:
            with self.database.connect() as db:
                snapshot = self._snapshot(db)
                if snapshot['revision'] != payload['revision']:
                    raise ValueError('Skill catalog changed; refresh before saving')
                candidates = [r for r in snapshot['skills'] if r['id'] != row['id']] + [row]
                self._validate_presentation(candidates)
                db.execute('INSERT INTO skill_definitions (skill_id, definition) VALUES (%s,%s) '
                           'ON CONFLICT (skill_id) DO UPDATE SET definition=EXCLUDED.definition', (row['id'], Jsonb(row)))
                db.execute('UPDATE skill_catalog_state SET revision=revision+1 WHERE singleton')
            return self.export()

    def export(self):
        with self.database.connect() as db:
            data = self._snapshot(db)
            self._validate_presentation(data['skills'])
            path = self.root / 'src/shared/skills/SkillCatalog.luau'
            path.parent.mkdir(parents=True, exist_ok=True)
            atomic_text(path, self._projection(data))
            if path.read_text(encoding='utf-8') != self._projection(data):
                raise RuntimeError('Skill catalog export verification failed')
            return data
