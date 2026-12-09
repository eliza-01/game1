"""M792 numeric rarity foundation; now consumed once by M793 spawn initialization."""
from copy import deepcopy
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services import game_balance as b, monster_rarity_balance as rarity, monster_evolution
from api import balance as api


class Store:
    def snapshot(self): return {'items': []}


class RarityBalance(unittest.TestCase):
    def setUp(self):
        self.data = b.load()

    def test_contract_and_projection(self):
        self.assertEqual(self.data['schemaVersion'], 6)
        self.assertEqual(len(self.data['levels']), 35)
        self.assertEqual(len(self.data['monsters']), 70)
        self.assertEqual(rarity.PROFILES, monster_evolution.PROFILES)
        self.assertEqual(set(self.data['monsterRarityOffsets']), set(rarity.PROFILES))
        self.assertEqual(self.data['monsterRarityOffsets']['origin'], 0)
        self.assertEqual(b.OUTPUT.read_text(encoding='utf8'), b.render(self.data))
        self.assertNotIn('monsterRarityCurve', self.data)
        limits = rarity.limits()
        self.assertEqual((limits['baseLevelCap'], limits['maxEffectiveLevel']), (35, 84))
        self.assertEqual(set(self.data['monsterModels']) - {r['id'] for r in self.data['monsters']}, set())

    def test_reject_invalid_offsets_and_overflow(self):
        for tier, value in [('origin', 1), ('hard', 0), ('hard', 19), ('rare', -1),
                            ('hero', 50), ('hard', 1.5), ('hard', True), ('hard', None),
                            ('hard', float('nan')), ('hard', float('inf'))]:
            draft = deepcopy(self.data)
            # Test a stable seed rather than the user's future editable offsets.
            draft['monsterRarityOffsets'] = dict(zip(rarity.PROFILES, (0, 9, 19, 29, 39, 49)))
            draft['monsterRarityOffsets'][tier] = value
            with self.subTest(tier=tier, value=value), self.assertRaises(ValueError):
                b.validate(draft)
        for key in ('unknown', 'rare'):
            draft = deepcopy(self.data)
            if key == 'unknown': draft['monsterRarityOffsets'][key] = 4
            else: del draft['monsterRarityOffsets'][key]
            with self.assertRaises(ValueError): b.validate(draft)
        draft = deepcopy(self.data)
        draft['monsters'][34]['hp'] = 1_000_000
        draft['monsters'][29]['hp'] = 1
        with self.assertRaisesRegex(ValueError, 'Rarity curve melee level 36 hp'):
            b.validate(draft)

    def test_extension_is_numeric_and_recomputed(self):
        curve = rarity.curve(self.data, b.number, b.FIELDS['monsters'])
        for kind, rows in curve['extension'].items():
            bases = [r for r in self.data['monsters'] if r['type'] == kind]
            self.assertEqual([r['level'] for r in rows], list(range(36, 85)))
            for i, row in enumerate(rows, 1):
                self.assertEqual(set(row), set(rarity.STAT_FIELDS) | {'level'})
                for key in ('hp', 'damage', 'xp', 'gold'):
                    # Independent expression of the documented linear growth.
                    expected = int(bases[-1][key] + max(0, bases[-1][key]-bases[-6][key])*i/5 + .5)
                    self.assertEqual(row[key], expected)
                self.assertEqual(row['critChance'], bases[-1]['critChance'])
            self.assertGreaterEqual(rows[0]['hp'], bases[-1]['hp'])
        draft = deepcopy(self.data)
        draft['monsters'][34]['hp'] += 10
        revised = rarity.curve(draft, b.number, b.FIELDS['monsters'])
        self.assertNotEqual(revised['extension']['melee'], curve['extension']['melee'])
        self.assertEqual(revised['extension']['ranged'], curve['extension']['ranged'])

    def test_api_round_trip_conflict_and_rejection(self):
        with tempfile.TemporaryDirectory() as d:
            source, output = Path(d)/'gameplay.json', Path(d)/'BalanceRegistry.luau'
            baseline = deepcopy(self.data)
            baseline['weaponBindings'] = {}; baseline['monsterModels'] = {}
            source.write_text(json.dumps(baseline), encoding='utf8')
            output.write_text(b.render(baseline), encoding='utf8')
            with patch.object(b, 'SOURCE', source), patch.object(b, 'OUTPUT', output):
                deps = {'weapons': Store(), 'monsters': Store()}
                code, snap = api.read('/api/balance', deps)
                self.assertEqual(code, 200)
                self.assertEqual(snap['monsterRarityLimits'], rarity.limits())
                draft = deepcopy(snap['balance'])
                draft['monsterRarityOffsets'] = dict(zip(rarity.PROFILES, (0, 8, 18, 28, 38, 48)))
                payload = {'balance': draft, 'revision': snap['revision']}
                code, saved = api.write('/api/balance', lambda: payload, deps)
                self.assertEqual(code, 200, saved)
                self.assertEqual(b.load(), draft)
                self.assertEqual(output.read_text(encoding='utf8'), b.render(draft))
                for key in baseline.keys() - {'monsterRarityOffsets'}:
                    self.assertEqual(draft[key], baseline[key])
                self.assertEqual(api.write('/api/balance', lambda: payload, deps)[0], 409)
                before = source.read_bytes(), output.read_bytes()
                draft['monsterRarityOffsets']['hard'] = -1
                self.assertEqual(api.write('/api/balance', lambda: {'balance': draft, 'revision': saved['revision']}, deps)[0], 400)
                self.assertEqual((source.read_bytes(), output.read_bytes()), before)

    def test_actual_lua_resolver_all_combinations(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Standalone Lua unavailable; run Studio acceptance instead')
        module = ROOT/'src/shared/balance/MonsterRarityBalance.luau'
        text = module.read_text(encoding='utf8')
        # Only strip the Luau annotation on the resolver signature; execute its actual body.
        text = text.replace('base: any, tier: any, baseAt: (number, string) -> any?, offsets: any, curve: any): any',
                            'base, tier, baseAt, offsets, curve)')
        with tempfile.TemporaryDirectory() as d:
            path = Path(d)/'resolver.lua'; path.write_text(text, encoding='utf8')
            run = subprocess.run([lua, str(ROOT/'system/verify/monster_rarity_balance_m792.lua'), str(path), str(b.OUTPUT)],
                                 capture_output=True, text=True, timeout=15)
            self.assertEqual(run.returncode, 0, run.stdout+run.stderr)
            self.assertIn('420 combinations', run.stdout)

    def test_single_runtime_consumer(self):
        balance = (ROOT/'src/shared/balance/Balance.luau').read_text(encoding='utf8')
        self.assertIn('RarityBalance.Resolve(base, rarity, Balance.MonsterAt', balance)
        consumers = [path.relative_to(ROOT).as_posix() for path in (ROOT/'src/server').rglob('*.luau')
                     if 'ResolveMonsterRarity(' in path.read_text(encoding='utf8')]
        self.assertEqual(consumers, ['src/server/monster/MonsterInitialAttributes.luau'])
