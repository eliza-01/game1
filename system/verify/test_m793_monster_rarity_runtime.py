"""M793: actual initialization body + M792 resolver with Lua boundary doubles.
Native Studio fixture is identical; only Luau syntax and Roblox APIs are adapted.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SERVER = ROOT / 'src/server'
VERIFY = ROOT / 'system/verify'


def read(path):
    return (ROOT / path).read_text(encoding='utf8')


def adapt_initial(text):
    text = text.replace('value: any, fallback: number): number', 'value, fallback)')
    text = text.replace('model: Model, definition: any, record: any, instanceId: string', 'model, definition, record, instanceId')
    # Preserve nil/false branch values; Lua's and/or is NOT equivalent to Luau if.
    pattern = re.compile(r'\bif (.+?) then (.+?) else (.+)')
    lines = []
    for line in text.splitlines():
        match = pattern.search(line)
        if match and not line.lstrip().startswith('if '):
            cond, yes, no = match.groups()
            # Locate the end of the expression, respecting function-call parentheses.
            depth = 0
            end = len(no)
            for i, char in enumerate(no):
                if char == '(':
                    depth += 1
                elif char == ')':
                    if depth == 0:
                        end = i; break
                    depth -= 1
                elif char == ',' and depth == 0:
                    end = i; break
            expr = f'(function() if {cond} then return {yes} else return {no[:end]} end end)()'
            line = line[:match.start()] + expr + no[end:]
        lines.append(line)
    return '\n'.join(lines) + '\n'


class RarityRuntime(unittest.TestCase):
    def test_actual_spawn_initialization(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Standalone Lua unavailable; use Studio fixture')
        resolver = read('src/shared/balance/MonsterRarityBalance.luau').replace(
            'base: any, tier: any, baseAt: (number, string) -> any?, offsets: any, curve: any): any',
            'base, tier, baseAt, offsets, curve)')
        with tempfile.TemporaryDirectory() as d:
            initial = Path(d)/'initial.lua'; initial.write_text(adapt_initial(read('src/server/monster/MonsterInitialAttributes.luau')), encoding='utf8')
            rarity = Path(d)/'rarity.lua'; rarity.write_text(resolver, encoding='utf8')
            run = subprocess.run([lua, str(VERIFY/'monster_rarity_runtime_m793.lua'), str(initial),
                                  str(ROOT/'src/shared/balance/BalanceRegistry.luau'), str(rarity),
                                  str(VERIFY/'studio_m793_monster_rarity_runtime.luau')], capture_output=True, text=True, timeout=15)
            self.assertEqual(run.returncode, 0, run.stdout+run.stderr)
            self.assertIn('420 spawn attribute combinations', run.stdout)

    def test_authoritative_attributes_and_lifecycle_boundaries(self):
        init = read('src/server/monster/MonsterInitialAttributes.luau')
        spawn = read('src/server/monster/MonsterSpawnerService.luau')
        tint = read('src/server/monster/MonsterTintRuntime.luau')
        self.assertEqual(init.count('Balance.ResolveMonsterRarity('), 1)
        self.assertIn('SetAttribute("MonsterRarity",', init)
        self.assertNotIn('SetAttribute("MonsterRarity",', tint)
        self.assertIn('model:GetAttribute("MonsterRarity")', tint)
        self.assertLess(spawn.index('pcall(MonsterInitialAttributes.Apply'), spawn.index('MnpcLifecycle.Publish('))
        self.assertIn('model:Destroy()', spawn.split('if not applied then',1)[1].split('end\n    model:SetAttribute',1)[0])
        self.assertEqual(spawn.count('MonsterInitialAttributes.Apply'), 1)
        self.assertIn('TintRuntime.Attach(model, nextVisual)', spawn)
        self.assertIn('TintRuntime.Register(model, visual, definition, template)', spawn)
        for attribute in ('MonsterEffectiveLevel', 'MonsterRarity', 'BaseMaxHP', 'RewardXP', 'RewardGold'):
            for name in ('MnpcDemandLifecycle', 'MnpcVisualRig', 'ActorPhysicalSleep'):
                self.assertNotIn('SetAttribute("'+attribute+'"', read('src/server/actor/'+name+'.luau'))
        self.assertIn('spawnReserved(state)', read('src/server/monster/MonsterPopulationController.luau'))
        for key in ('RewardXP','RewardGold'):
            self.assertIn('target:GetAttribute("'+key+'")', read('src/server/character/CharacterProgressionService.luau'))
        self.assertIn('agent.model:GetAttribute("Damage")', read('src/server/actor/ActorAttackExecutor.luau'))
        self.assertIn('attacker:GetAttribute("CritChance")', read('src/server/combat/DamageService.luau'))
        self.assertIn('model:GetAttribute("BaseMaxHP")', read('src/server/combat/SkillEffects.luau'))


class RarityAuthoringBoundary(unittest.TestCase):
    # Reuse the real Studio/Database store fixture, not a second fake store.
    from test_m560_studio_monster_spawns import StudioSpawnTests
    setUp = StudioSpawnTests.setUp

    def test_legacy_slug_requires_primary_row_for_non_origin(self):
        self.models.rows['unbound'] = {'slug':'unbound', 'name_en':'Unbound', 'status':'PUBLISHED', 'model_asset_id':'456'}
        payload = {**self.payload, 'balanceId':None, 'monsterSlug':'unbound', 'rarity':'rare'}
        with self.assertRaisesRegex(ValueError, 'requires a Database balance row'):
            self.store._validate(payload)
        self.assertEqual(self.store._validate({**payload, 'rarity':'origin'})['rarity'], 'origin')
        self.assertEqual(self.store._validate({**payload, 'monsterSlug':'gremlin'})['rarity'], 'rare')
        self.assertEqual(self.store._validate({**self.payload, 'rarity':'hero'})['rarity'], 'hero')
