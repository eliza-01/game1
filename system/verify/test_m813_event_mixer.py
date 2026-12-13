"""M813: preserve saved base gains and validate all event trims."""
import json
from pathlib import Path
import sys
import tempfile
import threading
import unittest
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.sound_mixer import BASE, DEFAULTS, MANIFEST, RUNTIME, SoundMixer, compiled
from services.sound_catalog import EVENTS


class EventMixerTests(unittest.TestCase):
    def test_legacy_migration_and_save(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp); path = root / MANIFEST; path.parent.mkdir(parents=True)
            base = dict.fromkeys(BASE, 1); base.update(Master=.75, Combat=.37, Characters=.6, Ambience=0)
            original = json.dumps({'schemaVersion': 1, 'gains': base}); path.write_text(original)
            mixer = SoundMixer(root, threading.RLock()); old = mixer.snapshot()
            self.assertEqual(old['gains'], {**DEFAULTS, **base})
            mixer.export(); self.assertEqual(path.read_text(), original)
            self.assertEqual((root / RUNTIME).read_text(), compiled(old['gains']))
            gains = dict(old['gains'], Event_step=.2, Event_hit=.8, Event_attack=.45, Event_death=0)
            saved = mixer.save({'gains': gains, 'revision': old['revision']})
            self.assertEqual(saved['gains'], gains)
            self.assertEqual(json.loads(path.read_text())['schemaVersion'], 3)
            self.assertEqual(mixer.snapshot(), saved)
            self.assertEqual((root / RUNTIME).read_text(), compiled(gains))
            with self.assertRaises(ValueError): mixer.save({'gains': gains, 'revision': old['revision']})

    def test_all_catalog_events_covered(self):
        self.assertEqual({key.removeprefix('Event_') for key in DEFAULTS if key.startswith('Event_')},
                         set(EVENTS) - {'music', 'ambient'} | {'random'})

    def test_invalid_legacy_and_v2_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp); path = root / MANIFEST; path.parent.mkdir(parents=True)
            mixer = SoundMixer(root, threading.RLock())
            base = dict.fromkeys(BASE, 1)
            for version, gains in ((1, dict(base, Event_step=1)), (1, dict(base, Master=True)),
                                   (2, base), (3, dict(DEFAULTS, Event_hit=-1)),
                                   (3, dict(DEFAULTS, Event_step=float('nan')))):
                path.write_text(json.dumps({'schemaVersion': version, 'gains': gains}))
                with self.assertRaises(ValueError): mixer.export()
            self.assertFalse((root / RUNTIME).exists())
