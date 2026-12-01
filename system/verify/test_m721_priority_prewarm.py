from pathlib import Path
import shutil, subprocess, unittest
ROOT = Path(__file__).resolve().parents[2]
def read(p): return (ROOT/p).read_text(encoding='utf8')
class M721(unittest.TestCase):
    def test_demand_and_network_policy(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,'system/verify/priority_prewarm_m721.lua'],cwd=ROOT,check=True,timeout=15)
    def test_production_ownership(self):
        actor=read('src/client/actor/MnpcLodController.luau')
        self.assertIn('if desired == "FULL"',actor)
        self.assertIn('warmDistances[key] = math.min',actor)
        self.assertIn('WorldAnimations.Update(warmDistances)',actor)
        self.assertIn('if self.playerRoot then WorldAnimations.Update({}) end',actor)
        self.assertEqual(actor.count('WorldAnimations.Update({})'),2)
        warm=read('src/client/character/animation/WorldAnimationPreloader.luau')
        self.assertNotIn('RunService',warm)
        self.assertEqual(warm.count('ContentProvider:PreloadAsync('),1)
        self.assertNotIn('WorldAnimationPreloader',read('src/client/init.client.luau'))
        creation=read('src/client/character/CharacterCreationController.luau')
        self.assertIn('AnimationController.WaitForPrewarm(model, current, deadline)',creation)
        self.assertNotIn('WorldAnimations.Wait',creation)
        attack=read('src/client/combat/AttackController.luau')
        self.assertEqual(attack.count('visualAimRemote:FireServer('),1)
        self.assertIn('VisualAimPolicy.ShouldSend',attack)
        self.assertIn('publishMeleeAim()',attack)
        state=read('src/server/combat/AttackPresentationState.luau')
        self.assertIn('VisualAimPolicy.Changed(previous.Position, previous.LookVector, origin, direction)',state)
        self.assertEqual(state.count('character:SetAttribute(State.AimAttribute, nil)'),2)
if __name__=='__main__': unittest.main()
