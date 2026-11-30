"""M712: run the actual gait predicate and joint filter under standalone Lua.
Roblox's ControllerManager turn and rendered pose require native acceptance.
"""
from pathlib import Path
import math
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]

def source(path):
    return (ROOT / path).read_text(encoding='utf8')

class RearAttackFacing(unittest.TestCase):
    def test_actual_gait_and_joint_state(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Standalone Lua unavailable')
        move = source('src/client/character/MovementController.luau')
        cfg = source('src/shared/combat/AttackConfig.luau')
        limits = [re.search(rf'{name} = math.rad\((\d+)\)', cfg)[1]
                  for name in ('MovingTorsoYawLimit','BackpedalExitAngle')]
        predicate = 'local BACKPEDAL_COS = ' + move.split('local BACKPEDAL_COS = ',1)[1].split('\nlocal function signedYaw',1)[0]
        predicate = predicate.replace('moveDirection: Vector3): boolean','moveDirection)')
        code = '''math.clamp=function(v,a,b) return math.max(a,math.min(b,v)) end
math.atan2=math.atan2 or math.atan
local Angles=dofile('src/client/combat/AimAngleState.luau')
local function vector(x,z)
 return {X=x,Z=z,Magnitude=math.sqrt(x*x+z*z),Dot=function(self,b) return self.X*b.X+self.Z*b.Z end}
end
local function heading(deg,magnitude)
 local a=math.rad(deg);return vector(math.sin(a)*magnitude,-math.cos(a)*magnitude)
end
local function flatUnit(v) if not v or v.Magnitude<=.001 then return nil end return vector(v.X/v.Magnitude,v.Z/v.Magnitude) end
local attack,movementDirectionMode=true,'Forward'
local function attackMovementRunning() return attack end
local function cameraForwardDirection() return heading(0,1) end
local aimFacingTargetDirection=nil
''' + 'local AttackConfig={MovingTorsoYawLimit=math.rad(%s),BackpedalExitAngle=math.rad(%s)}\n'%tuple(limits) + predicate + '''
local function frame(angle, expected, base, magnitude)
 aimFacingTargetDirection=heading(base,1)
 local travel=heading(base+angle,magnitude)
 local backward=backwardLocomotion(travel)
 assert(backward==expected, 'wrong gait: '..angle..' '..movementDirectionMode)
 movementDirectionMode=backward and 'Backward' or 'Forward'
 -- Compare requested lower-body facing with aim, not intermediate physical yaw.
 local residual=backward and 180-math.abs(angle) or math.abs(angle)
 assert(residual <= 135.001)
end
for _,base in ipairs({0,90,179,270,359}) do
 for _,magnitude in ipairs({.1,.5,1}) do
  for _,sign in ipairs({-1,1}) do
   movementDirectionMode='Forward';attack=true
   for _,sample in ipairs({{0,false},{90,false},{134.9,false},{135.1,true},{134,true},{131,true},{130.1,true},{129.9,false},{132,false},{179.9,true},{180,true},{90,false}}) do
    frame(sign*sample[1],sample[2],base,magnitude)
   end
   frame(sign*179.9,true,base,magnitude)
   assert(not backwardLocomotion(vector(0,0)))
   attack=false; assert(not backwardLocomotion(heading(base+180,magnitude)))
  end
 end
end
-- Exact rear attack must pick a reversed gait even with a root initially facing travel.
attack=true;movementDirectionMode='Forward';frame(180,true,0,1)
-- Both local and observer filters must not wrap through 180 while the root turns.
for _,fps in ipairs({30,60,144}) do
 local s=Angles.New();local lim=AttackConfig.MovingTorsoYawLimit
 for _,desired in ipairs({lim,-lim,lim,0,-lim,0}) do
  for i=1,fps do
   local yaw=Angles.Step(s,i/fps,1/fps,desired,0,true,26,.3)
   assert(math.abs(yaw)<=lim+1e-9)
  end
 end
end
print('M712 actual gait + bounded joint PASS')
'''
        with tempfile.TemporaryDirectory() as d:
            file=Path(d)/'trial.lua';file.write_text(code,encoding='utf8')
            result=subprocess.run([lua,str(file)],cwd=ROOT,capture_output=True,text=True,timeout=10)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)

    def test_single_authority_and_shared_limit(self):
        movement=source('src/client/character/MovementController.luau')
        aim=source('src/client/combat/AimPoseController.luau')
        self.assertIn('movementDirectionMode == "Backward" and BACKPEDAL_EXIT_COS or BACKPEDAL_COS',movement)
        self.assertIn('if not attackMovementRunning() then return false end',movement)
        self.assertIn('controllerManager.MovingDirection = moveDirection',movement)
        self.assertIn('local lowerBodyFacing = if backwardActive then -moveDirection.Unit else moveDirection',movement)
        self.assertIn('if movingAttack then AttackConfig.MovingTorsoYawLimit else AttackConfig.TorsoYawLimit',aim)
        self.assertEqual(aim.count('desiredTorsoAngles('),3)
        self.assertNotIn('MovingMeleeTorsoYawLimit',aim)
        self.assertNotIn('MovingAttackTorsoYawLimit',aim)
        self.assertNotIn('RunService.',aim)

if __name__=='__main__': unittest.main()
