"""M654 source contracts and actual transition functions against deterministic Lua doubles.
Native AnimationTrack replication/rendering must still be checked in published Play.
"""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
ANIM = ROOT / 'src/client/character/animation'


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class AnimationReliability(unittest.TestCase):
    def test_handoff_waits_for_loaded_successor_and_never_natural_stop(self):
        ctrl = (ANIM / 'CharacterAnimationController.luau').read_text('utf-8')
        lifecycle = (ANIM / 'LifeAnimation.luau').read_text('utf-8')
        life = lifecycle.split('local function stepLifeRequest(', 1)[1].split('local function maintainDeathTerminalPose', 1)[0]
        self.assertLess(life.index('cache:IsLoaded(track)'), life.index('DeathAnimationPolicy.Start(track,'))
        self.assertLess(life.index('DeathAnimationPolicy.Start(track,'), life.index('actions.Adopt(track, slot)'))
        self.assertNotIn('.Stopped:', lifecycle)
        maintain = lifecycle.split('function lifecycle.Step(', 1)[1]
        self.assertLess(maintain.index('LatchVisibleTerminalPose(reviveTrack'), maintain.index('notifyReviveAnimationFinished(boundCharacter'))
        loop = ctrl.split('local nextTrack = cache:Get(descriptor)', 1)[1].split('refreshLoop = PerformanceProbe.Wrap', 1)[0]
        self.assertLess(loop.index('cache:IsLoaded(nextTrack)'), loop.index('nextTrack:Play(0, 1, playbackScale)'))
        self.assertLess(loop.index('nextTrack:Play(0, 1, playbackScale)'), loop.index('releaseLifeHold()'))
        self.assertIn('and currentLoop.IsPlaying then', ctrl)
        self.assertIn('if not existing.track.IsPlaying then applyDescriptor', (ANIM / 'AnimationTrackCache.luau').read_text('utf-8'))

    def test_replication_and_curtain_lifetime(self):
        ctrl = (ANIM / 'CharacterAnimationController.luau').read_text('utf-8')
        self.assertEqual(ctrl.count('AnimationTrackCache.new(animator)'), 1)
        self.assertEqual(ctrl.count('RunService.PreAnimation:Connect('), 1)
        self.assertIn('if not cache and now >= nextAnimatorProbe then', ctrl)
        self.assertIn('if localPlayer.Character ~= newCharacter or character == newCharacter then return end', ctrl)
        self.assertIn('if character ~= newCharacter or cache ~= boundCache then return end', ctrl)
        self.assertNotIn('if character == model and not animator then return false end', ctrl)
        lifecycle = (ANIM / 'LifeAnimation.luau').read_text('utf-8')
        self.assertIn('event:FireServer(boundCharacter)', lifecycle)
        self.assertIn('remote:FireServer(boundCharacter, visualReady)', lifecycle)
        service = read('src/server/character/CharacterService.luau')
        self.assertIn('if reportedCharacter ~= character or not character.Parent', service)
        self.assertIn('if not character or character ~= reportedCharacter or not character.Parent', service)
        self.assertIn('if visualReady ~= true then', service)
        ui = read('src/client/character/DeathRespawnController.luau')
        self.assertLess(ui.index('beginCover(requestCharacter)'), ui.index('remote:InvokeServer(destination, requestCharacter)'))
        self.assertIn('character == awaitingReplacement', ui)
        self.assertIn('if coverGeneration ~= ticket then return end', ui)
        self.assertIn('if character:GetAttribute("RevivePoseReady") == true then endCover() end', ui)

    def test_life_transitions_and_terminal_policy_in_luau(self):
        node = shutil.which('node')
        if not node:
            self.skipTest('Node unavailable for Luau harness')
        runner = """
            import {readFileSync} from 'node:fs';
            const {LuauState} = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
            const fixture = readFileSync('system/verify/animation_reliability_m654.lua', 'utf8');
            const modules = {
                POLICY: 'src/shared/combat/DeathAnimationPolicy.luau',
                LIFECYCLE: 'src/client/character/animation/LifeAnimation.luau'
            };
            const source = fixture.replace(/--<([A-Z]+)>/g, (_, key) => readFileSync(modules[key], 'utf8'));
            const vm = await LuauState.createAsync({print: console.log, warn: console.warn});
            try { await vm.loadstring(source, 'animation-life', true)(); }
            finally { vm.destroy(); }
        """
        subprocess.run([node, '--input-type=module', '-e', runner], cwd=ROOT, check=True, timeout=15)


if __name__ == '__main__':
    unittest.main()
