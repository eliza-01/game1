"""M700: deterministic angle policy and production scheduler; Studio visual acceptance separate."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]
ANIM=ROOT/'src/client/character/animation'
AIM=ROOT/'src/client/combat/AimPoseController.luau'

class PlayerPosePipeline(unittest.TestCase):
    def lua(self, path):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,str(path)],cwd=ROOT,check=True,timeout=10)

    def test_return_and_tracking(self):
        self.lua(ROOT/'system/verify/aim_angle_state_m700.lua')

    def test_trace_bounded_and_one_shot(self):
        self.lua(ROOT/'system/verify/player_pose_trace_m700.lua')

    def test_scheduler_orders_aim_once_even_after_release(self):
        source=(ANIM/'PlayerPosePipeline.luau').read_text()
        # Execute the entire production scheduling core and registration API.
        scheduler='local Pipeline = {}'+source.split('local Pipeline = {}',1)[1].replace('(dt: number)','(dt)').replace('at: number', 'at').replace('return table.freeze(Pipeline)','')
        fixture='''local events, expectedOwner={}, {}
local function record(event) events[#events+1]=event end
local AimPoseController={BeforeAnimation=function() record('restore') end,
    AfterAnimation=function() record('aim') end}
local PoseTrace={enabled=false, BeforeComposition=function(_,_,owner) assert(owner==expectedOwner);record('raw') end,
    AfterComposition=function(owner) assert(owner==expectedOwner);record('corrected') end, AfterAim=function() record('final') end}
local before, after
local RunService={PreAnimation={Connect=function(_,fn) assert(not before);before=fn end},
    PreSimulation={Connect=function(_,fn) assert(not after);after=fn end}}
local PerformanceProbe={Wrap=function(_,fn) return fn end}
'''+scheduler+'''
local function check(expected) assert(table.concat(events,',')==expected,table.concat(events,','));events={} end
Pipeline.Start(expectedOwner);Pipeline.Start({}) -- cannot subscribe twice or replace owner
before(.016);after(.016);check('restore,aim')
Pipeline.Register(1,function() record('hold') end,function() record('compose');Pipeline.Unregister(1) end)
before(.016);after(.016);check('restore,hold,compose,aim')
before(.016);after(.016);check('restore,aim')
-- Owner and arbitrary observer count: only one local aim pass.
for i=1,10 do Pipeline.Register(i,function() record('hold') end,function() record('compose') end) end
before(.016);after(.016)
assert(events[1]=='restore' and events[#events]=='aim' and #events==22)
for i=2,11 do assert(events[i]=='hold') end
for i=12,21 do assert(events[i]=='compose') end
for i=1,10 do Pipeline.Unregister(i) end
events={};PoseTrace.enabled=true
before(.016);after(.016);check('restore,raw,corrected,aim,final')
print('M700 actual pose scheduler: idle, exit, observers, trace PASS')
'''
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/'scheduler.lua';path.write_text(fixture);self.lua(path)

    def test_single_scheduler_and_scope(self):
        composer=(ANIM/'AttackUpperBodyComposer.luau').read_text()
        pipeline=(ANIM/'PlayerPosePipeline.luau').read_text()
        aim=AIM.read_text()
        trace=(ANIM/'PlayerAttackPoseTrace.luau').read_text()
        self.assertEqual(pipeline.count('AimPoseController.AfterAnimation(dt)'),1)
        self.assertEqual(pipeline.count('AimPoseController.BeforeAnimation()'),1)
        self.assertNotIn('RunService.',aim)
        self.assertNotIn('AimPoseController',composer)
        self.assertNotIn('RunService.PreAnimation:Connect',composer)
        self.assertNotIn('RunService.PreSimulation:Connect',composer)
        self.assertEqual(pipeline.count('RunService.PreAnimation:Connect'),1)
        self.assertEqual(pipeline.count('RunService.PreSimulation:Connect'),1)
        self.assertIn('PlayerPosePipeline.Register(AttackUpperBodyComposer, holdPose, composePose)',composer)
        self.assertIn('PlayerPosePipeline.Unregister(AttackUpperBodyComposer)',composer)
        for old in ('poseDrivenExternally','skipOwnStepOnce','SetPoseDrivenExternally','StepAfterExternalPose'):
            self.assertNotIn(old,aim+composer+pipeline)
        self.assertIn('AimAngleState.Step(angles',aim)
        self.assertIn('AttackConfig.UpperBodyAttackExitBlendSeconds',aim)
        self.assertIn('angles = AimAngleState.New()',aim)
        self.assertIn('AimAngleState.Reset(angles)',aim)
        self.assertIn('RunService:IsStudio()',trace)
        self.assertIn('CAPACITY = 120',trace)
        self.assertIn('f.time - c.start >= 10',trace)
        self.assertIn('Workspace:SetAttribute(ATTRIBUTE, false)',trace)
        for token in ('GetDescendants','LoadAnimation','PreSimulation:Connect','Heartbeat:Connect','RenderStepped:Connect','FireServer'):
            self.assertNotIn(token,trace)
        for name in ('rawRelativeDelta','correctedRelativeDelta','finalRelativeDelta','rootDelta','missesAfter','zeroRequested','WeightTarget'):
            self.assertIn(name,trace)
