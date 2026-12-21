"""M817q: one emitter, house pot visual mode and actual shared scale math."""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


class HousePotFlameM817q(unittest.TestCase):
    def test_profile_math(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua CLI unavailable')
        subprocess.run([lua, 'system/verify/block_fire_profile_m716.lua'], cwd=ROOT, check=True, timeout=30)

    def test_house_pot_is_distinct_visual_mode_without_new_profile(self):
        server = (ROOT / 'src/server/world/HouseFireplaceService.luau').read_text('utf-8')
        config = (ROOT / 'src/shared/world/FireplaceMechanicsConfig.luau').read_text('utf-8')
        visual = server.split('local function ensureFireVisual', 1)[1].split('local function ensureSteam', 1)[0]
        self.assertIn('HousePotFlameScale = 0.5', config)
        self.assertIn('local underHousePot = state.kind == "house" and state.potInstance ~= nil', visual)
        self.assertIn('local visualMode = if underHousePot then "fireplace_with_pot" else mode', visual)
        self.assertIn('if state.visualMode ~= visualMode then', visual)
        self.assertIn('state.visualMode = visualMode', visual)
        self.assertIn('BlockProfile.load(Workspace,HttpService,mode)', visual)
        self.assertIn('local scale = if underHousePot then Config.HousePotFlameScale else 1', visual)
        self.assertIn('BlockProfile.apply(fire,firePreset,false,scale)', visual)
        self.assertEqual(visual.count('Instance.new("ParticleEmitter")'), 1)
        self.assertIn('if not enabled and not fire then', visual)
        self.assertIn('if referenceMode then Config.CampfireLight else Config.Light', visual)

    def test_pot_transitions_refresh_both_domains_only_after_success(self):
        server = (ROOT / 'src/server/world/HouseFireplaceService.luau').read_text('utf-8')
        remove = server.split('local function discardPot', 1)[1].split('settleCook = function', 1)[0]
        place = server.split('local function enqueue', 1)[1].split('local function collect', 1)[0]
        pickup = server.split('local function collect', 1)[1].split('local operations', 1)[0]
        call = 'syncFireVisual(state, hasHeat(state, now()))'
        self.assertIn(call, remove)
        self.assertIn(call, place)
        self.assertLess(remove.index('state.potInstance, state.potSocket = nil, nil'), remove.index(call))
        self.assertLess(place.index('if not draft or not steamSocket'), place.index('Inventory.Take(player, recipe.cost)'))
        self.assertLess(place.index('Inventory.Take(player, recipe.cost)'), place.index('state.potInstance, state.potSocket = draft, steamSocket'))
        self.assertLess(place.index('state.potInstance, state.potSocket = draft, steamSocket'), place.index(call))
        self.assertLess(pickup.index('Inventory.Grant(player, result, true)'), pickup.index('discardPot(state)'))
        self.assertIn('if next(state.queue.rows) == nil then', pickup)
        for transition in (remove, place):
            self.assertNotIn('fuelEndsAt =', transition)
            self.assertNotIn('fuelRevision +=', transition)
            self.assertNotIn('fuelStage = ', transition)
        self.assertIn('syncFireVisual(state, false)', server.split('local function transitionToEmbers', 1)[1].split('armFuelTimer = function', 1)[0])
        self.assertIn('syncFireVisual(state, true)', server.split('local function setBurnTime', 1)[1].split('local function fuelSnapshot', 1)[0])


if __name__ == '__main__':
    unittest.main()
