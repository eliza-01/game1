"""Project-wide authored mix: base buses and independent event gain trims."""
import hashlib
import json
import math
from pathlib import Path
from services.sound_timelines import atomic_text

# Event trims are separate from base buses: preserve every existing mix at unity.
BASE = ('Master', 'Music', 'Ambience', 'Combat', 'Characters', 'Objects', 'Interface')
EVENT_SECTIONS = (
    ('Movement', (('step', 'Footsteps'), ('jump', 'Jump'), ('land', 'Landing'),
                  ('swim', 'Swimming'), ('waterenter', 'Water enter'), ('waterexit', 'Water exit'))),
    ('Combat', (('attack', 'Weapon swings / attacks'), ('release', 'Projectile release'),
                ('hit', 'Impacts / gathering'), ('damage', 'Damage'), ('equip', 'Equip'),
                ('unequip', 'Unequip'))),
    ('Actors', (('idle', 'Idle'), ('combatidle', 'Combat idle'), ('aggro', 'Aggro'),
                ('spawn', 'Spawn'), ('voice', 'Voice'), ('death', 'Death'), ('fall', 'Fall'))),
    ('Environment', (('wind', 'Wind'), ('dawn', 'Dawn'), ('nightfall', 'Nightfall'),
                     ('random', 'Random ambience'))),
)
SECTIONS = [{'label': 'Main buses', 'channels': [{'key': key, 'label': key} for key in BASE]}] + [
    {'label': label, 'channels': [{'key': 'Event_' + event, 'label': name} for event, name in rows]}
    for label, rows in EVENT_SECTIONS]
DEFAULTS = {row['key']: 1 for section in SECTIONS for row in section['channels']}
MANIFEST = 'assets/manifests/sound-mixer.json'
RUNTIME = 'src/shared/audio/SoundMixerData.luau'


def normalize(gains):
    if not isinstance(gains, dict) or set(gains) != set(DEFAULTS):
        raise ValueError('Mixer requires all known base and event channels')
    for key, value in gains.items():
        if type(value) not in (int, float) or not math.isfinite(value) or not 0 <= value <= 1:
            raise ValueError(f'{key}: gain must be a finite number in 0..1')
    return {key: float(gains[key]) for key in DEFAULTS}


def manifest(gains):
    return json.dumps({'schemaVersion': 3, 'gains': normalize(gains)}, indent=2, allow_nan=False) + '\n'


def compiled(gains):
    fields = ''.join(f'    {key} = {value},\n' for key, value in normalize(gains).items())
    return '-- Generated from assets/manifests/sound-mixer.json.\nreturn table.freeze({\n'+fields+'})\n'


class SoundMixer:
    def __init__(self, root, lock):
        self.root = Path(root)
        self.lock = lock

    def load(self):
        path = self.root / MANIFEST
        if not path.exists():
            return normalize(DEFAULTS)
        data = json.loads(path.read_text(encoding='utf-8'))
        if not isinstance(data, dict) or set(data) != {'schemaVersion','gains'} or type(data['schemaVersion']) is not int or data['schemaVersion'] not in (1, 3):
            raise ValueError('Invalid sound mixer manifest; run M814 migration if upgrading')
        gains = data['gains']
        if data['schemaVersion'] == 1:
            if not isinstance(gains, dict) or set(gains) != set(BASE):
                raise ValueError('Invalid legacy mixer channels')
            gains = {**DEFAULTS, **gains}
        return normalize(gains)

    def snapshot(self):
        with self.lock:
            gains = self.load()
            return {'gains': gains, 'sections': SECTIONS, 'revision': hashlib.sha256(manifest(gains).encode()).hexdigest()}

    def save(self, data):
        with self.lock:
            if not isinstance(data, dict) or set(data) != {'gains','revision'}:
                raise ValueError('Mixer save requires gains and revision')
            if data['revision'] != self.snapshot()['revision']:
                raise ValueError('Mixer changed; refresh before saving')
            gains = normalize(data['gains'])
            atomic_text(self.root / MANIFEST, manifest(gains))
            atomic_text(self.root / RUNTIME, compiled(gains))
            return self.snapshot()

    def export(self):
        with self.lock:
            atomic_text(self.root / RUNTIME, compiled(self.load()))
