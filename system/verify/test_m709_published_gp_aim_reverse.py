"""M709: exercise the actual reverse predicate and server visual-aim filter.
Roblox engine and network rendering remain native acceptance tasks.
"""
from pathlib import Path
import shutil, subprocess, tempfile, unittest, re
ROOT=Path(__file__).resolve().parents[2]
def src(path): return (ROOT/path).read_text(encoding='utf8')
class M709(unittest.TestCase):
    def lua(self, code):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Standalone Lua unavailable')
        with tempfile.TemporaryDirectory() as d:
            path=Path(d)/'test.lua';path.write_text(code,encoding='utf8')
            result=subprocess.run([lua,str(path)],capture_output=True,text=True,timeout=10)
            self.assertEqual(result.returncode,0,result.stdout+result.stderr)
    def test_reverse_cone_actual_predicate(self):
        code=src('src/client/character/MovementController.luau')
        predicate='local BACKPEDAL_COS = '+code.split('local BACKPEDAL_COS = ',1)[1].split('\nlocal function signedYaw',1)[0]
        predicate=predicate.replace('moveDirection: Vector3): boolean','moveDirection)')
        self.lua('''local attack,aimFacingTargetDirection=false,nil
local movementDirectionMode="Forward"
local AttackConfig={MovingTorsoYawLimit=math.rad(135),BackpedalExitAngle=math.rad(130)}
local function attackMovementRunning() return attack end
local function vector(x,z)
 local magnitude=math.sqrt(x*x+z*z)
 return {X=x,Z=z,Magnitude=magnitude,Dot=function(self,b) return self.X*b.X+self.Z*b.Z end}
end
local function flatUnit(v) if not v or v.Magnitude<=.001 then return nil end return vector(v.X/v.Magnitude,v.Z/v.Magnitude) end
local function cameraForwardDirection() return vector(0,-1) end
'''+predicate+'''
for yaw=0,359,17 do
 local a=math.rad(yaw)
 aimFacingTargetDirection=vector(math.sin(a),-math.cos(a))
 for _,offset in ipairs({-180,-90,-50.01,-49.99,-45.01,-44.99,-11,-5,0,5,11,44.99,45.01,49.99,50.01,90,180}) do
  local b=a+math.pi+math.rad(offset)
  for _,magnitude in ipairs({.1,.5,1}) do
   local travel=vector(math.sin(b)*magnitude,-math.cos(b)*magnitude)
   movementDirectionMode="Forward"
   attack=true;assert(backwardLocomotion(travel)==(math.abs(offset)<=45+1e-9),offset)
   movementDirectionMode="Backward"
   assert(backwardLocomotion(travel)==(math.abs(offset)<=50+1e-9),offset)
   attack=false;assert(not backwardLocomotion(travel))
  end
 end
end
attack=true;assert(not backwardLocomotion(vector(0,0)))
movementDirectionMode="Forward"
aimFacingTargetDirection=nil;assert(backwardLocomotion(vector(0,1)));assert(not backwardLocomotion(vector(1,0)))
''')
    def test_visual_channel_rejects_stale_unaccepted_and_fast_updates(self):
        code=src('src/server/combat/AttackService.luau')
        handler='local function updateVisualAim'+code.split('local function updateVisualAim',1)[1].split('\nfunction AttackService.Start()',1)[0]
        handler=re.sub(r': (Player|any)(?=[,)])','',handler)
        self.lua('''local now,writes=1,0
os.clock=function() return now end
local Config={VisualAimMinServerInterval=.1}
local attrs={LifeState='Alive',EquippedWeaponType='bow',EquippedWeaponBalanceId='bow1'}
local root={Position='root',IsA=function(_,kind) return kind=='BasePart' end}
local character={GetAttribute=function(_,k) return attrs[k] end,FindFirstChild=function(_,k) assert(k=='RootCollider');return root end}
local player={Character=character}
local session={character=character,clientAttackId=42,presentation={},untilTime=3,weaponType='bow',weaponId='bow1',stunEpoch=0}
local AttackSessionStore={Get=function() return session end}
local AttackAimGeometry={Normalize=function(position,o,d) assert(position=='root');if o=='ok' and d=='ok' then return o,d end end}
local AttackPresentation={SetAim=function(c,o,d) assert(c==character and o=='ok' and d=='ok');writes=writes+1 end}
'''+handler+'''
updateVisualAim(player,41,'ok','ok');assert(writes==0)
updateVisualAim(player,42,'ok','ok');assert(writes==1)
now=1.05;updateVisualAim(player,42,'ok','ok');assert(writes==1)
now=1.12;updateVisualAim(player,42,'bad','ok');assert(writes==1)
now=1.25;updateVisualAim(player,42,'ok','ok');assert(writes==2)
now=1.4;attrs.SkillStunned=true;updateVisualAim(player,42,'ok','ok');assert(writes==2)
attrs.SkillStunned=false;attrs.SkillStunEpoch=1;updateVisualAim(player,42,'ok','ok');assert(writes==2)
attrs.SkillStunEpoch=0;session.environmentBlocked=true;updateVisualAim(player,42,'ok','ok');assert(writes==2)
session.environmentBlocked=false;session.presentation=nil;updateVisualAim(player,42,'ok','ok');assert(writes==2)
session.presentation={};attrs.EquippedWeaponBalanceId='bow2';updateVisualAim(player,42,'ok','ok');assert(writes==2)
attrs.EquippedWeaponBalanceId='bow1';now=3;updateVisualAim(player,42,'ok','ok');assert(writes==2)
''')
    def test_network_and_pose_pipeline_is_cosmetic_only(self):
        attack=src('src/client/combat/AttackController.luau'); server=src('src/server/combat/AttackService.luau')
        aim=src('src/client/combat/AimPoseController.luau'); observer=src('src/client/character/animation/RemotePlayerAttackController.luau')
        handler=server.split('local function updateVisualAim',1)[1].split('function AttackService.Start()',1)[0]
        for forbidden in ('SetAim(player','DamageService','BowHitscanService','scheduleMeleeArc','SetAttribute("AttackEndsAt"'):
            self.assertNotIn(forbidden,handler)
        self.assertIn('Instance.new("UnreliableRemoteEvent")',server)
        self.assertEqual(attack.count('visualAimRemote:FireServer('),1)
        self.assertEqual(attack.count('bowAimRemote:FireServer({'),1)
        self.assertEqual(attack.count('RunService.RenderStepped:Connect'),1)
        self.assertNotIn('RunService.',aim)
        self.assertIn('stepObservers(dt)',aim)
        self.assertIn('applyWorldAim(bone, currentRoot, renderedYaw, renderedPitch)',aim)
        self.assertIn('AimPose.SetObserver(entry.model, false)',observer)
        self.assertIn('state.bounceAt == nil',observer)
        state=src('src/server/combat/AttackPresentationState.luau')
        self.assertEqual(state.count('character:SetAttribute(State.AimAttribute, nil)'),2)
    def test_gp_dispatch_stays_authorized_and_isolated(self):
        access=src('src/shared/dev/PublishedDebugAccess.luau'); service=src('src/server/dev/GameplayTestService.luau')
        self.assertIn('return Options.ShowPublishedDebugControls()',access)
        self.assertIn('Access.GameplayTestEnabled() and Access.ServerAllowed(player)',service)
        self.assertIn('if not allowed(player) then return result(false,',service)
        self.assertIn('if session then return result(false, "Arena is already occupied") end',service)
        self.assertIn('if RunService:IsStudio() and gameplayTestEnabled() then require(dev:WaitForChild("GameplayAggroService"))',src('src/server/bootstrap/ServiceCatalog.luau'))
        self.assertIn('Game1GameplayTestOwner',src('src/server/character/CharacterCreationProfileStore.luau'))
if __name__=='__main__': unittest.main()
