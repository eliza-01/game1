"""M817: Return uses Walk independently of Home Leash, single movement owner.

The actual wander module runs with coroutine/Roblox doubles. Studio physics,
real animation blending and published replication still need acceptance.
"""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


def read(name):
    return (ROOT / 'src/server/monster' / name).read_text(encoding='utf-8')


class MonsterReturnWalkM817(unittest.TestCase):
    def test_actual_wander_and_return(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Lua interpreter unavailable')
        subprocess.run([lua, 'system/verify/monster_return_walk_m817.lua'], cwd=ROOT, check=True, timeout=15)

    def test_handoff_and_existing_return_owner(self):
        wander = read('MonsterWanderController.luau')
        spawner = read('MonsterSpawnerService.luau')
        ai = read('MonsterAIService.luau')
        combat = spawner.split('watch(entry, model:GetAttributeChangedSignal("MonsterCombatActive")', 1)[1].split('watch(entry, model:GetAttributeChangedSignal("InCombat")', 1)[0]
        self.assertIn('wanderController:Stop(entry, true)', combat)
        self.assertIn('if not preserveNavigation and humanoid', wander)
        self.assertIn('entry.wanderGeneration = (entry.wanderGeneration or 0) + 1', wander)
        self.assertIn('if entry.wanderGeneration == moveGeneration and state.instances[model] == entry', wander)
        self.assertNotIn('DeathChase.UsesHomeLeash(model)', wander)
        self.assertNotIn('HomeLeash.Outside', wander)
        self.assertIn('TargetOutsideHomeLeash', ai)
        self.assertIn('navigateTo(agent, home, walkSpeedStuds(agent))', ai)
        self.assertIn('Presentation.PlayNavigation(agent, Navigation.PresentationMultiplier(agent))', ai)
        self.assertIn('Dispatch.WalkSpeedStuds=Legacy.WalkSpeedStuds', read('MonsterNavigationDispatch.luau'))
        self.assertIn('Presentation.PlayNavigation(agent, Navigation.PresentationMultiplier(agent))', read('MonsterAgentLifecycle.luau'))
        self.assertIn('navigateTo(agent, targetRoot.Position, runSpeedStuds(agent))', ai)
        self.assertIn('state=="run" or state=="walk"', (ROOT/'src/client/audio/MonsterSoundController.luau').read_text())
        self.assertEqual(wander.count('task.spawn('), 1)
        self.assertNotIn('Raycast(', wander)
        self.assertNotIn('RemoteEvent', wander)


if __name__ == '__main__':
    unittest.main()
