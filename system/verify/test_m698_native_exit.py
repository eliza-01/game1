"""Exercise the actual native exit branches with deterministic frame ordering.
Roblox evaluation, visual output and remote replication are not simulated."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
ANIM = ROOT / 'src/client/character/animation'

class NativeExit(unittest.TestCase):
    def test_native_exit_frame_order(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        source = (ANIM/'AttackUpperBodyComposer.luau').read_text()
        finish = source.split('function AttackUpperBodyComposer.Finish(onReleased): boolean',1)[1].split('\nholdPose = function',1)[0]
        hold = source.split('holdPose = function(deltaTime: number)',1)[1].split('\n\tif not active or not track',1)[0]
        compose = source.split('composePose = function(deltaTime: number)',1)[1].split('\n\tlocal target = targetBridge',1)[0]
        scheduler = (ANIM/'PlayerPosePipeline.luau').read_text().split('local function step(dt: number)',1)[1].split('\nfunction Pipeline.Start(',1)[0]
        # These production branches contain no Luau-specific syntax beyond the signatures.
        fixture = '''
local native, nativeFinishCallback, nativeFinishDeadline, nativeZeroRequested, nativeZeroEvaluated
local active, activeCharacter, isLocalOwner, sourceTrack, exitBlendRequested
local now, weight, ended, destroys, released, corrections, aims, commands, warnings
local os = {clock=function() return now end}
local function warn(_) warnings=warnings+1 end
local AttackUpperBodyComposer={GetExitBlendSeconds=function() return .12 end,
    BeginExitBlend=function() exitBlendRequested=true end}
local function blendWeight(_) return weight, ended end
local function destroyProxy()
    destroys=destroys+1;native=nil;active=false;nativeFinishCallback=nil
    nativeZeroRequested=false;nativeZeroEvaluated=false;nativeFinishDeadline=0
end
local AimPoseController={AfterAnimation=function() aims=aims+1 end}
local PoseTrace={enabled=false}
local activeComposers={}
local function reset()
    now=10;weight=.4;ended=false;destroys=0;released=0;corrections=0;aims=0;commands=0;warnings=0
    nativeFinishCallback=nil;nativeFinishDeadline=0;nativeZeroRequested=false;nativeZeroEvaluated=false
    active=true;activeCharacter={Parent=true};isLocalOwner=true;sourceTrack=nil;exitBlendRequested=false
    native={owner=true,context={getEndAt=function() return 10 end},attack={IsPlaying=true,WeightCurrent=.4}}
    function native:Before(w,terminal) commands=commands+1;self.commanded=w;self.terminal=terminal end
    function native:Correct() corrections=corrections+1 end
end
local function callback() released=released+1 end
'''
        fixture += '\nfunction AttackUpperBodyComposer.Finish(onReleased)' + finish
        fixture += '\nlocal function hold(deltaTime)' + hold + '\nend\n'
        fixture += '\nlocal function compose(deltaTime)' + compose + '\nend\n'
        fixture += '\nlocal function frame(dt)' + scheduler + '\nactiveComposers[1]={step=compose}\n'
        fixture += '''
-- Timer before Animator: release only AFTER a zero-weight evaluation.
reset();assert(AttackUpperBodyComposer.Finish(callback));assert(destroys==0 and native.context.finishing)
weight=0;ended=true;hold(.016);assert(native.commanded==0 and native.terminal and destroys==0)
-- A stale WeightCurrent must not be mistaken for an evaluated zero.
frame(.016);assert(not nativeZeroEvaluated and corrections==1 and aims==1)
hold(.016);assert(destroys==0);native.attack.WeightCurrent=0
frame(.016);assert(nativeZeroEvaluated and corrections==1 and aims==2 and destroys==0)
hold(.016);assert(destroys==1 and released==1);hold(.016);assert(destroys==1 and released==1)
-- Timer between PreAnimation and PreSimulation: the old nonzero frame is not
-- the terminal sample; no Stop or replay occurs in either callback.
reset();hold(.016);assert(AttackUpperBodyComposer.Finish(callback));frame(.016)
assert(destroys==0 and not nativeZeroEvaluated and corrections==1)
weight=0;ended=true;hold(.016);native.attack.WeightCurrent=0;frame(.016);hold(.016)
assert(destroys==1 and released==1 and aims==2)
-- Zero evaluated before timer: release on the next PreAnimation, once.
reset();weight=0;ended=true;hold(.016);native.attack.WeightCurrent=0;frame(.016)
assert(nativeZeroEvaluated and destroys==0);assert(AttackUpperBodyComposer.Finish(callback))
hold(.016);assert(destroys==1 and released==1)
-- Timeout is bounded, never restores a captured pose.
reset();assert(AttackUpperBodyComposer.Finish(callback));now=11;hold(.016)
assert(destroys==1 and warnings==1 and released==1)
-- Immediate cancellation clears pending callback (e.g. new action/death).
reset();assert(AttackUpperBodyComposer.Finish(callback));destroyProxy();hold(.016)
assert(released==0 and destroys==1)
-- Legacy path is not a deferred native release.
reset();native=nil;assert(not AttackUpperBodyComposer.Finish(callback));assert(destroys==1 and released==0)
print('M698 actual exit branches: timer ordering, evaluated zero, timeout, cancellation PASS')
'''
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp)/'exit.lua'; script.write_text(fixture)
            subprocess.run([lua,str(script)],cwd=ROOT,check=True,timeout=10)

    def test_single_visual_owner_and_guarded_context(self):
        composer=(ANIM/'AttackUpperBodyComposer.luau').read_text()
        controller=(ANIM/'CharacterAnimationController.luau').read_text()
        aim=(ROOT/'src/client/combat/AimPoseController.luau').read_text()
        native=(ANIM/'NativePlayerLowerTrack.luau').read_text()
        self.assertNotIn('NativeBridgeRelease',aim)
        self.assertNotIn('lastNativeRotation',aim)
        self.assertNotIn('AttackUpperBodyComposer.Finish(',composer.split('composePose = function',1)[1])
        self.assertIn('if not zeroEvaluated then native:Correct() end',composer)
        normal=controller.split('local function finishAttackPresentation',1)[1].split('local function applyBackwardPlayback',1)[0]
        self.assertLess(normal.index('AttackUpperBodyComposer.Finish('),normal.index('currentActionLockedUntil = 0'))
        self.assertIn('nativeContext ~= context',normal)
        self.assertIn('if not releasePending then clearNativeContext() end',normal)
        self.assertIn('if nativeContext and nativeContext.finishing then',controller)
        self.assertIn('currentActionComposed or AttackUpperBodyComposer.IsActive()',controller)
        self.assertIn('self.attack:AdjustWeight(0, 0)',native)
        self.assertIn('if not terminal then',native)
        self.assertIn('native:Before(weight, exitComplete)',composer)
