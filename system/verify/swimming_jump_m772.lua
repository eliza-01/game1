local P=dofile(arg[1])
local function near(a,b,t) assert(math.abs(a-b)<(t or 1e-6),tostring(a)..' vs '..tostring(b)) end
for _,k in ipairs({.1,.5,1,2,4}) do
    local land=34*math.sqrt(2)
    near((P.JumpVelocity(land,k)/land)^2,k)
end
assert(P.JumpSuspended(5,1,5,false))
assert(P.JumpSuspended(6,-1,5,false))
assert(not P.JumpSuspended(5,-1,5,false))
assert(not P.JumpSuspended(8,-1,5,true))
local depth=2
for _=1,60 do depth=P.SmoothImmersion(depth,-5,1/60) end
near(depth,-5,.003)
near(P.SmoothImmersion(2,-5,.2),P.SmoothImmersion(P.SmoothImmersion(2,-5,.1),-5,.1))
-- Run the real controller with tiny Roblox API doubles. Only Luau conditional
-- expressions are translated by the Python test; no policy/body replacement.
local settings={enabled=true,speedMultiplier=.6,idleImmersionStuds=2,moveImmersionStuds=-1,bobAmplitude=0,bobPeriod=2}
local water=5
local modules={SurfaceSwimmingPolicy=P,CharacterConfig={NavigationCenterOffset=2.8},
    CharacterMovementConfig={RobloxSpeedAtRunMultiplier=function() return 12 end},
    GameOptions={PlayerSwimmingSettings=function()return settings end},
    WaterSwimIndex={HeightAt=function(_,lo,hi) if water and lo<=water and hi>=water then return water end end}}
local tree={WaitForChild=function(self,name) return modules[name] or self end}
local instances={}
local v=function(x,y,z) return {X=x,Y=y,Z=z,Magnitude=math.sqrt(x*x+y*y+z*z)} end
local env=setmetatable({game={GetService=function(_,n)if n=='Workspace' then return {Gravity=196.2} end return tree end},
    require=function(x)return x end,Vector3={new=v},Enum={ActuatorRelativeTo={World=1}},
    Instance={new=function(kind)local obj={kind=kind,Destroy=function(self) self.destroyed=true end};instances[#instances+1]=obj;return obj end}}, {__index=_G})
math.clamp=math.clamp or function(x,a,b)return math.max(a,math.min(b,x))end
local src=assert(io.open(arg[2])):read('*a')
local Swim=assert(load(src,'swim','t',env))()
local attrs={}
local actor={GetAttribute=function(_,n)return attrs[n]end,SetAttribute=function(_,n,x)attrs[n]=x end}
local nav={Position=v(0,5.8,0),AssemblyLinearVelocity=v(0,0,0),AssemblyMass=1,Anchored=false}
local mgr,air,sensor={}, {Parent=true,MaintainLinearMomentum=true},{}
local idle,move=v(0,0,0),v(1,0,0);move.Unit=move
local function step(dir) return Swim.Update(actor,nav,mgr,air,sensor,dir,1/60)end
assert(step(idle));assert(attrs.Swimming and attrs.MovementState=='SwimIdle')
assert(#instances==2 and air.MaintainLinearMomentum==false)
-- Actual force reflects smoothed target, not a snap to the other depth.
local initial=instances[2].Force.Y
assert(step(move));assert(attrs.MovementState=='SwimMove')
assert(instances[2].Force.Y>initial and instances[2].Force.Y<196.2+80)
assert(#instances==2)
-- Float above the plane with a negative depth, then launch and return.
for _=1,180 do assert(step(move)) end
nav.Position=v(0,8.8,0);assert(step(move))
Swim.BeginJump(actor,nav);assert(not attrs.Swimming and Swim.IsJumpSuspended())
assert(instances[1].destroyed and instances[2].destroyed and air.MaintainLinearMomentum)
nav.AssemblyLinearVelocity=v(0,20,0);assert(not step(move))
nav.Position=v(0,10,0);nav.AssemblyLinearVelocity=v(0,-10,0);assert(not step(move))
assert(#instances==2)
nav.Position=v(0,8.8,0);assert(step(move));assert(not Swim.IsJumpSuspended() and #instances==4)
-- Jump out onto higher dry land: do not leave suspension latched.
Swim.BeginJump(actor,nav);water=nil
nav.Position=v(0,12,0);nav.AssemblyLinearVelocity=v(0,-1,0)
sensor.SensedPart=true;sensor.HitNormal=v(0,1,0);sensor.HitFrame={Position=v(0,10,0)}
assert(not step(idle));assert(not Swim.IsJumpSuspended())
Swim.Reset();assert(air.MaintainLinearMomentum)
print('M772 depth transition, water jump suspension/return, shore exit PASS')
