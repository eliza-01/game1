"""M735: execute production Release state and prediction reconciliation under
Lua engine doubles (only Luau annotations/if expressions are adapted).
Native Bone/Animator/Roblox network behavior still requires Studio/DEV.
"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
def src(path): return (ROOT / path).read_text(encoding='utf-8')

class BowReleaseM735(unittest.TestCase):
    def run_lua(self, code, fixture):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        with tempfile.TemporaryDirectory() as td:
            path = Path(td)/'test.lua'
            path.write_text(fixture.replace('-- PRODUCTION', code), encoding='utf-8')
            subprocess.run([lua,str(path)], cwd=ROOT, check=True, timeout=15)

    def test_server_release_lifecycle(self):
        text = src('src/server/combat/AttackService.luau')
        code = text[text.index('local function validBowRelease'):text.index('local function attack(player:')]
        code = re.sub(r': (Player|Model|BasePart|number|any)(?=[,)])', '', code).replace('): boolean', ')')
        code = code.replace('if sample.launchLocal then root.CFrame:PointToWorldSpace(sample.launchLocal) else nil',
                            'sample.launchLocal and root.CFrame:PointToWorldSpace(sample.launchLocal) or nil')
        code = code.replace('if pending.captureReceivedAt > pending.releaseAt then "late" else "on_time"',
                            'pending.captureReceivedAt > pending.releaseAt and "late" or "on_time"')
        code = code.replace('if launch then root.CFrame:PointToObjectSpace(launch) else nil',
                            'launch and root.CFrame:PointToObjectSpace(launch) or nil')
        fixture = r'''
local now, jobs, shots, captures, rejects, lastAim = 0, {}, 0, 0, {}, nil
os.clock = function() return now end
math.clamp = function(n,a,b) return math.max(a,math.min(b,n)) end
local task={delay=function(d,f) jobs[#jobs+1]={at=now+d,f=f} end}
local function advance(t)
  while true do
    local index=nil
    for i,j in ipairs(jobs) do
      if j.at<=t and (not index or j.at<jobs[index].at) then index=i end
    end
    if not index then break end
    local j=table.remove(jobs,index);now=j.at;j.f()
  end
  now=t
end
local Config={DebugLogs=false,Range=40,MaxAimDistance=420}
local BowProjectileConfig={ReleaseEvent='Release',CaptureWindowSeconds=.2,CaptureGraceSeconds=.35}
local pendingBowReleases={}
local root={IsA=function(_,s) return s=='BasePart' end,CFrame={
 PointToObjectSpace=function(_,x) return x-10 end,PointToWorldSpace=function(_,x) return x+10 end}}
local attrs={LifeState='Alive',AttackSerial=1,EquippedWeaponType='bow',EquippedWeaponBalanceId='bow1'}
local character={Parent=true,FindFirstChild=function(_,n) if n=='RootCollider' then return root end end,
 GetAttribute=function(_,n) return attrs[n] end}
local player={Character=character,Name='test'}
local BowAimGeometry={Validate=function(_,o,d) return o,d end,ValidateLaunch=function(_,x) return x end}
local BowHitscanService={Capture=function(_,o,d,launch) captures=captures+1;lastAim=d;return {launch=launch} end,
 Release=function(_,_,snapshot,id) shots=shots+1;assert(snapshot.launch==12);return true,1 end,
 RejectVisual=function(_,id) rejects[#rejects+1]=id end}
local RunService={IsStudio=function() return false end}
-- PRODUCTION
local function begin(id)
 attrs.AttackSerial=id;attrs.EquippedWeaponBalanceId='bow1';attrs.SkillStunned=false;attrs.SkillStunEpoch=0
 assert(beginBowRelease(player,character,root,id,id,{duration=2,events={Release={time=1}}},
   {aimOrigin=1,aimDirection='initial'},now))
end
local function sample(id,dir) updateBowAim(player,{clientAttackId=id,aimOrigin=1,aimDirection=dir,launchOrigin=12}) end
begin(1);advance(.6);sample(1,'too early');assert(captures==0)
advance(.9);sample(1,'final');sample(1,'duplicate');assert(captures==0 and shots==0)
advance(1);assert(captures==1 and shots==1 and lastAim=='final');sample(1,'late duplicate');advance(2);assert(shots==1)
begin(2);advance(3.2);sample(2,'late valid');assert(shots==2 and lastAim=='late valid');advance(4)
begin(3);advance(5.36);sample(3,'expired');assert(shots==2 and rejects[#rejects]==3)
advance(6);begin(4);advance(6.9);sample(4,'switch');attrs.EquippedWeaponBalanceId='bow2';advance(7);assert(shots==2 and rejects[#rejects]==4)
advance(8);begin(5);advance(8.9);sample(5,'stun');attrs.SkillStunEpoch=1;advance(9);assert(shots==2 and rejects[#rejects]==5)
advance(10);begin(6);advance(10.9);sample(6,'death');attrs.LifeState='Dead';advance(11);assert(shots==2 and rejects[#rejects]==6)
attrs.LifeState='Alive';advance(12);begin(7);advance(12.9);sample(7,'old');begin(8);assert(rejects[#rejects]==7)
advance(13.9);sample(8,'replacement');assert(shots==3 and captures==3 and lastAim=='replacement')
advance(15);assert(shots==3)
print('M735 production server release: early hold, late, duplicate, timeout, switch, stun, death, replacement PASS')
'''
        self.run_lua(code, fixture)

    def test_post_pose_one_shot(self):
        text = src('src/client/character/animation/PlayerPosePipeline.luau')
        code = 'local Pipeline = {}'+text.split('local Pipeline = {}',1)[1]
        code = code.replace('dt: number','dt').replace('at: number','at').replace('return table.freeze(Pipeline)','')
        fixture = '''local now,events=0,{};os.clock=function() return now end
local function log(x) events[#events+1]=x end
local AimPoseController={BeforeAnimation=function() end,AfterAnimation=function() log('aim') end}
local PoseTrace={enabled=false};local step
local RunService={PreAnimation={Connect=function() end},PreSimulation={Connect=function(_,f) step=f end}}
local PerformanceProbe={Wrap=function(_,f) return f end}
-- PRODUCTION
Pipeline.Start({});Pipeline.Register('composer',function() end,function() log('pose') end)
Pipeline.ScheduleAfterPose('attack',1,function() log('release') end)
now=.99;step(.016);assert(table.concat(events,',')=='pose,aim');events={}
now=1.02;step(.016);step(.016);assert(table.concat(events,',')=='pose,aim,release,pose,aim');events={}
Pipeline.ScheduleAfterPose('attack',2,function() error('cancel failed') end);Pipeline.CancelAfterPose('attack');now=2;step(.016)
Pipeline.ScheduleAfterPose('attack',3,function() error('replacement failed') end)
Pipeline.ScheduleAfterPose('attack',3,function() log('new') end);now=3;step(.016);assert(events[#events]=='new')
print('M735 production post-pose release ordering and cancellation PASS')
'''
        self.run_lua(code,fixture)

    def test_visual_confirmation_reuses_model(self):
        text=src('src/client/combat/BowShotVisualController.luau')
        code=text[text.index('local function appendFlight'):text.index('function Controller.Predict')]+text[text.index('local function accept(payload:'):text.index('function Controller.Start()')]
        code=code.replace('id: number): (any?, number?)','id)').replace('payload: any','payload')
        code=code.replace('if remaining > 0.01 then (payload.point - position).Unit else axis','remaining > 0.01 and (payload.point - position).Unit or axis')
        fixture=r'''
local now, created, destroyed = 1.1, 0, 0
local mt={}
local function v(x,y,z) return setmetatable({x=x,y=y or 0,z=z or 0},mt) end
mt.__add=function(a,b) return v(a.x+b.x,a.y+b.y,a.z+b.z) end
mt.__sub=function(a,b) return v(a.x-b.x,a.y-b.y,a.z-b.z) end
mt.__mul=function(a,n) return v(a.x*n,a.y*n,a.z*n) end
mt.__index=function(a,k)
 if k=='Magnitude' then return math.sqrt(a.x^2+a.y^2+a.z^2) end
 if k=='Unit' then return a*(1/a.Magnitude) end
 if k=='Dot' then return function(a,b) return a.x*b.x+a.y*b.y+a.z*b.z end end
 if k=='Lerp' then return function(a,b,t) return a+(b-a)*t end end
end
typeof=function(x) return getmetatable(x)==mt and 'Vector3' or type(x) end
math.clamp=function(x,a,b) return math.max(a,math.min(b,x)) end
local Players={LocalPlayer={UserId=1}}
local Workspace={GetServerTimeNow=function() return now end}
local Policy={MaxClientVisuals=64,StuckLifetime=2.5,PredictionCorrectionLimit=3}
local flights,attachedBones={},{}
local renderConnection=true
local function frameAt(p,d) return {Position=p} end
local function visualFolder() return {} end
local Catalog={arrows={}}
local function model(p)
 return {Parent=true,position=p,GetPivot=function(self) return {Position=self.position} end,
  Destroy=function(self) self.Parent=false;destroyed=destroyed+1 end}
end
local Factory={Create=function(_,_,frame) created=created+1;return model(frame.Position),true end,
 Place=function(m,frame) m.position=frame.Position end}
-- PRODUCTION
local arrow=model(v(3));flights[1]={predicted=true,clientAttackId=5,visual=arrow,arrowSlug='arrow',launchedAt=1,correction=true}
local payload={schemaVersion=1,shooterUserId=1,clientAttackId=5,origin=v(0),point=v(10),duration=1,launchedAt=1,arrowSlug='arrow'}
accept(payload);assert(#flights==1 and flights[1].visual==arrow and not flights[1].predicted and created==0 and destroyed==0)
assert(flights[1].origin.x==3 and math.abs(flights[1].duration-.7)<.00001)
local pred=model(v(2));flights[#flights+1]={predicted=true,clientAttackId=6,visual=pred,arrowSlug='arrow',launchedAt=1}
payload.clientAttackId=6;payload.shooterUserId=2;accept(payload);assert(#flights==3 and pred.Parent and created==1)
accept({schemaVersion=1,shooterUserId=1,clientAttackId=6,rejected=true});assert(#flights==2 and not pred.Parent)
local off=model(v(3,10));flights[#flights+1]={predicted=true,clientAttackId=7,visual=off,arrowSlug='arrow',launchedAt=1,correction=true}
payload.clientAttackId=7;payload.shooterUserId=1;accept(payload);assert(#flights==3 and flights[3].visual==off and off.position.y==0 and created==1)
print('M735 production visual confirmation: identity, reuse, observer separation, reject, correction PASS')
'''
        self.run_lua(code,fixture)

    def test_predicted_first_frame_and_expiration(self):
        text=src('src/client/combat/BowShotVisualController.luau')
        code=text[text.index('local function step(dt:'):text.index('local function appendFlight')]
        code=code.replace('dt: number','dt').replace('boneElapsed += dt','boneElapsed = boneElapsed + dt').replace('boneElapsed %= Policy.BoneFollowStep','boneElapsed = boneElapsed % Policy.BoneFollowStep')
        fixture=r'''local now=1.1;local boneElapsed=0
local playerCharacter={};local Players={LocalPlayer={Character=playerCharacter}}
local Workspace={GetServerTimeNow=function() return now end}
local Policy={BoneFollowStep=1/30};local attachedBones,flights={},{}
local disconnects,finished=0,0
local renderConnection={Disconnect=function() disconnects=disconnects+1 end}
math.clamp=function(x,a,b) return math.max(a,math.min(b,x)) end
local origin={Lerp=function(_,point,t) return t*point end}
local visual={Parent=true,Destroy=function(self) self.Parent=false end}
local function frameAt(p) return p end
local Factory={Place=function(m,p) m.position=p end}
local function finish(entry) finished=finished+1 end
-- PRODUCTION
flights[1]={visual=visual,origin=origin,point=10,duration=.1,launchedAt=1,
 predicted=true,firstFrame=true,expiresAt=2,character=playerCharacter}
step(.016);assert(visual.position==0 and #flights==1)
now=1.3;step(.016);assert(visual.position==10 and #flights==1 and finished==0)
now=2;step(.016);assert(#flights==0 and not visual.Parent and finished==0 and disconnects==1)
print('M735 first displayed nock frame, predicted endpoint hold, timeout and idle disconnect PASS')
'''
        self.run_lua(code,fixture)

    def test_authority_and_no_new_frame_loops(self):
        client=src('src/client/combat/AttackController.luau')
        server=src('src/server/combat/AttackService.luau')
        hitscan=src('src/server/combat/BowHitscanService.luau')
        visual=src('src/client/combat/BowShotVisualController.luau')
        cfg=src('src/shared/combat/BowProjectileConfig.luau')
        self.assertNotIn('CaptureLeadSeconds',cfg)
        self.assertIn('action.startedAt + damagePoseStart',client)
        self.assertIn('RigidMount.GetBowReleaseOrigin(character)',client)
        self.assertEqual(client.count('bowAimRemote:FireServer('),1)
        self.assertEqual(server.count('BowHitscanService.Capture('),1)
        self.assertEqual(server.count('BowHitscanService.Release('),1)
        self.assertEqual(hitscan.count('DamageService.Apply('),1)
        self.assertIn('if player == shooter then',hitscan)
        self.assertIn('if t >= 1 and not entry.predicted then',visual)
        self.assertIn('now >= entry.expiresAt',visual)
        self.assertEqual(visual.count('RunService.RenderStepped:Connect('),1)
        step=visual.split('local function step(dt:',1)[1].split('local function appendFlight',1)[0]
        self.assertNotIn('Raycast',step)
        self.assertNotIn('DamageService',visual)
        self.assertNotIn('FireServer',visual)

if __name__ == '__main__': unittest.main()
