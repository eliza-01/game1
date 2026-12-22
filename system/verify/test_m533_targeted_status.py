"""M533 canonical data and targeted-cast/presentation integration contracts."""
import unittest, sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import game_balance as b, skill_balance as s

def read(path): return (ROOT/path).read_text(encoding='utf8')

class TargetedStatus(unittest.TestCase):
    def test_shared_effect_durations(self):
        data=b.load(); rows={x['effect']:x for x in data['skills']}
        self.assertEqual({k:rows[k]['duration'] for k in ('poison','bleed','slow','root','silence','stun')},dict(poison=10,bleed=10,slow=10,root=5,silence=5,stun=3))
        self.assertEqual(rows['slow']['power'],40)
        for effect in ('poison','bleed'):
            self.assertEqual(rows[effect]['duration']*rows[effect]['ticksPerSecond'],10)
        self.assertEqual(b.render(data),b.OUTPUT.read_text(encoding='utf8'))
    def test_normal_hit_contract(self):
        normal=read('src/server/actor/ActorAttackExecutor.luau'); self.assertIn('policy.target.AttackStillConnects(agent, target)',normal)
        policy=read('src/server/monster/MonsterTargetPolicy.luau'); begin,hit=policy.split('local function attackStillConnects',1)
        self.assertIn('withinAttackRange(agent, target) and hasLineOfSight(agent, target)',begin)
        # M536 removes only the normal hit's facing gate, not range/LOS.
        self.assertIn('if not withinAttackRange(agent, target) then return false end',hit)
        self.assertIn('return hasLineOfSight(agent, target)',hit)
        self.assertNotIn('ATTACK_ARC_DEGREES',hit)
    def test_visual_and_stun_lifecycle_contract(self):
        visual=read('src/client/combat/StatusEffectVisuals.luau')
        for token in ['cloud=Instance.new("Attachment")','cloud.Parent=root','smoke.LockedToPart=true','PointToObjectSpace(bonePoint(character,root))','Color3.fromRGB(190,130,240)','NumberSequenceKeypoint.new(1,8)','if cloud then cloud:Destroy() end']:
            self.assertIn(token,visual)
        controller=read('src/client/character/animation/CharacterAnimationController.luau')
        stun=controller.split('if character:GetAttribute("SkillStunned") == true then',1)[1].split('local slot = movementSlot()',1)[0]
        for token in ['stopCurrentAction(0.06)','SocialAnimationPlayback.Resolve(character, "unaware")','track.Looped = true','elseif currentActionSlot == "stun" then','stopCurrentAction(0.1)']:
            self.assertIn(token,stun)
        self.assertIn('local refreshAttributes = { "SkillStunned"',controller)
        action=controller.split("function CharacterAnimationController.PlayAction",1)[1]
        self.assertIn('if character:GetAttribute("SkillStunned") == true then return nil end',action)
        self.assertIn('human_common__social__unaware__01',read('src/shared/character/CharacterAnimationRegistry.luau'))
        attack=read('src/client/combat/AttackController.luau');self.assertIn('or playerCharacter:GetAttribute("SkillStunned") == true',attack)

if __name__=='__main__': unittest.main()
