-- Execute the actual angle state module; no engine pose simulation.
math.clamp = math.clamp or function(v, a, b) return math.max(a, math.min(b, v)) end
math.atan2 = math.atan2 or math.atan
local Angles = dofile('src/client/combat/AimAngleState.luau')
local function near(a,b) assert(math.abs(a-b)<1e-8, tostring(a)..' ~= '..tostring(b)) end
local function track(y,p)
    local s=Angles.New()
    Angles.Step(s, 1, 1, y,p,true,26,.30)
    return s
end
for _, fps in ipairs({30,60,144}) do
    for _, sign in ipairs({-1,1}) do
        local s=track(sign*math.rad(170), sign*math.rad(40))
        local y,p=s.yaw,s.pitch
        -- First inactive frame does not discard an angle, even with late timer.
        local t=5;local dt=1/fps
        local a,b=Angles.Step(s,t,dt,0,0,false,26,.30)
        near(a,y);near(b,p)
        local old=math.abs(a)
        for i=1,math.ceil(.30/dt)+1 do
            a,b=Angles.Step(s,t+i*dt,dt,0,0,false,26,.30)
            assert(math.abs(a)<=old+1e-8 and a*sign>=-1e-8)
            near(b,a*p/y)
            old=math.abs(a)
        end
        near(a,0);near(b,0);assert(not s.releaseAt)
        -- No rebound on any later idle frame.
        a,b=Angles.Step(s,9,dt,0,0,false,26,.30);near(a,0);near(b,0)
    end
end
-- Continuous retrigger before exit is finished, then a fresh exit from the
-- currently applied angles, not the previous attack's peak.
local s=track(math.rad(120),math.rad(-30))
Angles.Step(s,2,.016,0,0,false,26,.30)
Angles.Step(s,2.15,.016,0,0,false,26,.30)
local y,p=s.yaw,s.pitch
Angles.Step(s,2.15,0,-1,.3,true,26,.30);near(s.yaw,y);near(s.pitch,p);assert(not s.releaseAt)
Angles.Step(s,2.166,.016,-1,.3,true,26,.30)
y,p=s.yaw,s.pitch
Angles.Step(s,2.2,.016,0,0,false,26,.30);near(s.yaw,y);near(s.pitch,p)
Angles.Step(s,2.35,.016,0,0,false,26,.30);near(s.yaw,y*.5);near(s.pitch,p*.5)
-- Joint offsets must not wrap through the rear hemisphere when the desired
-- signed yaw changes side during a root turn.
local limit=math.rad(135)
s=track(limit,0)
for i=1,30 do
    Angles.Step(s,2+i/60,1/60,-limit,0,true,26,.3)
    assert(math.abs(s.yaw)<=limit+1e-8)
end
assert(s.yaw<0)
y=s.yaw;Angles.Step(s,3,.016,0,0,false,26,.30)
near(s.yaw,y)
-- Explicit zero-duration return and character reset.
Angles.Step(s,4,.016,0,0,false,26,0);near(s.yaw,0)
s=track(1,.5);Angles.Step(s,2,.016,0,0,false,26,.30);Angles.Reset(s);near(s.yaw,0);near(s.pitch,0);assert(not s.tracking and not s.releaseAt)
Angles.Step(s,2.1,.016,0,0,false,26,.30);near(s.yaw,0)
print('M700 angle state: 30/60/144 fps, both directions, retrigger, wrap, reset PASS')
