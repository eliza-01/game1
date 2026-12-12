"""M810: migration, taxonomy parity and authoritative profile routing."""
import json
from pathlib import Path
import re
import unittest
import test_m795_sound_sections as workspace
from services import sound_combat
from services.sound_environment import SoundEnvironment, MANIFEST, RUNTIME, encoded
from weapon_store import WEAPON_TYPES

ROOT = Path(__file__).resolve().parents[2]


class ImpactProfiles(unittest.TestCase):
    def setUp(self):
        self.f = workspace.fixture.SoundTimelineTest(); self.f.setUp(); self.addCleanup(self.f.doCleanups)
        self.env = SoundEnvironment(self.f.root, self.f.catalog, lambda: self.f.config)
        for i, name in enumerate(('wood', 'wood_slash', 'wood_blunt', 'wood_pierce', 'stone'), 1):
            self.f.register(name=name, event='hit', value=i)
        self.path = self.f.root / MANIFEST
        self.path.parent.mkdir(parents=True, exist_ok=True)

    def test_old_banks_read_only_until_confirmed(self):
        old = {'schemaVersion': 1, 'zones': {}, 'events': {}, 'combat': {
            'melee': {'actor': ':wood:hit', 'surface': {'wood': ':wood:hit', 'stone': ':stone:hit'}},
            'bow': {'surface': {'wood': ':wood_pierce:hit'}}}}
        self.path.write_text(encoded(old)); raw = self.path.read_bytes()
        snap = self.env.snapshot(); self.assertTrue(snap['impactMigration'])
        self.assertEqual(snap['combat']['slash'], old['combat']['melee'])
        self.assertEqual(snap['combat']['blunt'], old['combat']['melee'])
        self.assertEqual(snap['combat']['pierce']['surface'], {'wood': ':wood_pierce:hit', 'stone': ':stone:hit'})
        self.assertTrue(any('Impact profile migration' in w for w in self.env.export()))
        self.assertEqual(self.path.read_bytes(), raw)
        rt = json.loads((self.f.root / RUNTIME).read_text().split('[=[', 1)[1].split(']=]', 1)[0])
        self.assertEqual(set(rt['combat']), set(sound_combat.MODES))
        self.assertEqual(rt['combat']['slash']['surface']['wood'], 'hit|:wood:hit')
        self.assertEqual(rt['combat']['pierce']['surface']['wood'], 'hit|:wood_pierce:hit')
        p = dict(mode='combat', profile=snap['combat'], revision=snap['revision'])
        with self.assertRaisesRegex(ValueError, 'Confirm impact'): self.env.save(p)
        with self.assertRaisesRegex(ValueError, 'reload'): self.env.save(dict(p, profile=old['combat'], confirmImpactMigration=True))
        self.assertEqual(self.path.read_bytes(), raw)
        saved = self.env.save(dict(p, confirmImpactMigration=True))
        self.assertFalse(saved['impactMigration']); self.assertEqual(self.env.load()['combat'], snap['combat'])
        self.assertEqual(self.env.export(), [])

    def test_mapping_parity_and_independent_empty_cells(self):
        expected = {weapon: mode for mode, weapons in sound_combat.WEAPONS.items() for weapon in weapons}
        self.assertTrue(set(WEAPON_TYPES) <= set(expected))
        src = (ROOT / 'src/shared/audio/CombatContactCues.luau').read_text()
        block = src.split('local profiles=table.freeze({', 1)[1].split('})', 1)[0]
        self.assertEqual(dict(re.findall(r'(\w+)="(\w+)"', block)), expected)
        snap = self.env.snapshot(); p = {'slash': {'surface': {'wood': ':wood_slash:hit'}}, 'pierce': {'surface': {'wood': ':wood_pierce:hit'}}}
        self.env.save(dict(mode='combat', profile=p, revision=snap['revision']))
        rt = json.loads((self.f.root / RUNTIME).read_text().split('[=[', 1)[1].split(']=]', 1)[0])
        self.assertEqual(set(rt['combat']), {'slash', 'pierce'})
        self.assertEqual(set(rt['cues']), {'hit|:wood_slash:hit', 'hit|:wood_pierce:hit'})
        self.assertEqual(self.env.snapshot()['impactProfiles'], {m: list(w) for m,w in sound_combat.WEAPONS.items()})

    def test_routing_uses_server_weapon_not_animation_set(self):
        def read(p): return (ROOT / 'src' / p).read_text()
        attack=read('server/combat/AttackService.luau'); gathering=read('server/gathering/GatheringService.luau')
        self.assertIn('ContactAudio.HasWorld(session.weaponType)', attack)
        self.assertIn('weaponType=session.weaponType', attack)
        self.assertIn('ContactAudio.World(audioContact, session.weaponType)', attack)
        self.assertIn('material=node.mesh.Material}, Profile.RequiredTool)', gathering)
        self.assertNotIn('Raycast', read('server/audio/CombatContactEvents.luau'))
        self.assertNotIn('"melee"', read('server/audio/CombatContactEvents.luau'))
        self.assertNotIn('ContactCues.World("bow"', read('server/combat/BowHitscanService.luau'))
