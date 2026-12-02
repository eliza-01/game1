-- Actual shared M639 lifecycle with deterministic Lua doubles (no native engine).
table.freeze = function(t) return t end
math.clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local now, enabled, queries = 0, false, 0
local players, queued = {}, {}
local ground = true
local support = {Anchored=true,IsA=function(_,k) return k=="BasePart" end}
local tree = {WaitForChild=function(self,key) if key=='Game1Shared' or key=='world' or key=='combat' or key=='balance' or key=='dev' then return self end return key end}
game = {GetService=function(_, key)
    if key == "ReplicatedStorage" then return tree end
    if key == "Workspace" then return {Raycast=function() if ground then return {Instance=support,Normal={Y=1}} end end} end
    error("Unexpected service: " .. key)
end}
script = {Parent={WaitForChild=function(_, key) return key end}}
local policy = dofile(arg[2])
local profiles = {defaults={enabled=true,full=100,hide=200,hysteresis=10},actors={['npc:disabled']={profile={enabled=false,full=100,hide=200,hysteresis=10}},['npc:long']={profile={enabled=true,full=300,hide=500,hysteresis=10}}}}
local originalRequire = require
require = function(key)
    if key == "ActorPhysicalSleep" then return dofile(arg[1]:gsub("MnpcDemandLifecycle.luau$", "ActorPhysicalSleep.luau")) end
    if key == "GameOptions" then return {MnpcDemandEnabled=function() return enabled end} end
    if key == "PlayerSpatialIndex" then return {Query=function(_,radius) queries=queries+1; return players end, HasNearby=function(p,r) for _,v in ipairs(players) do local q=v.Character.Position; if (p.X-q.X)^2+(p.Z-q.Z)^2<=r*r then return true end end return false end} end
    if key == "ActorTargetRoot" then return {Get=function(character) return character end} end
    if key == "MnpcLodPolicy" then return policy end
    if key == "MnpcVisualIdentity" then return dofile(arg[2]:gsub("MnpcLodPolicy.luau$", "MnpcVisualIdentity.luau")) end
    if key == "MnpcLodRegistry" then return profiles end
    if key == "AttackConfig" then return {Range=7,MaxAimDistance=420} end
    if key == "Balance" then return {Weapons={{radius=40}}} end
    if key == "PublishedDebugAccess" then return {ServerEnabled=function() return arg[3]=='debug' end} end
    return originalRequire(key)
end
local vectorMT={__sub=function(a,b)
    local x,y,z=a.X-b.X,a.Y-b.Y,a.Z-b.Z
    return {X=x,Y=y,Z=z,Magnitude=math.sqrt(x*x+y*y+z*z)}
end}
local function vec(x,z,y) return setmetatable({X=x,Y=y or 0,Z=z},vectorMT) end
local function player(x,z,reach,y)
    return {Character={Position=vec(x,z,y),GetAttribute=function(_,key)
        assert(key=="AttackRadius"); return reach
    end}}
end
Vector3={new=function(x,y,z) return vec(x,z,y) end,zero={Magnitude=0}}
RaycastParams={new=function() return {} end}
Enum={RaycastFilterType={Exclude="Exclude"}}
os.clock=function() return now end
warn=function() end
task={spawn=function(f) table.insert(queued,f) end}
local function dispatch() local f=table.remove(queued,1); assert(f); f() end
local Demand = dofile(arg[1])
local function actor(kind,x,slug,initial,template,physical)
    local attrs={LifeState="Alive", Damageable=not initial, HP=77,Game1MnpcKind=kind}
    attrs[kind=='NPC' and 'NpcSlug' or 'MonsterSlug']=slug or 'same'
    local function node(class) return {IsA=function(_,name) return class==name end} end
    local descendants={node('MeshPart'),node('Bone'),node('Animator')}
    if initial then descendants={} end
    attrs.CombatHitboxCount=not initial and 5 or nil
    local model={Parent=true, GetDescendants=function() return descendants end, GetAttribute=function(_, k) return attrs[k] end,SetAttribute=function(_, k,v) attrs[k]=v end,
        FindFirstChild=function(_,k) assert(k=='RootCollider'); return {Size={Magnitude=10}} end}
    local a={model=model,root={Position=vec(x,0)},state="Idle",kind=kind}
    local data={release=0,acquire=0,ready=true,allow=true,fail=false}
    if physical then
        a.root.Parent=true; a.root.Anchored=false; a.root.Size={Y=2}; a.root.AssemblyLinearVelocity=Vector3.zero; a.root.AssemblyAngularVelocity=Vector3.zero
        a.root.SetNetworkOwner=function() data.owner=(data.owner or 0)+1 end
        a.humanoid={Parent=true,HipHeight=2}; data.pause=0; data.resume=0; data.allowPause=true
    end
    if initial then assert(Demand.CanSpawnShell(model,a.root,template)) end
    Demand.Register(model,{
        canRelease=function() return data.allow end,
        pauseWander=physical and function() if not data.allowPause then return false end; data.pause=data.pause+1; return true end or nil,
        resumeWander=physical and function() data.resume=data.resume+1 end or nil,
        release=function() data.release=data.release+1; attrs.Damageable=false; descendants={};attrs.CombatHitboxCount=nil; return true end,
        acquire=function(alive) data.acquire=data.acquire+1; if data.cancel then data.cancel(); assert(not alive()) end; if not data.fail then descendants={node("MeshPart"),node("Bone"),node("Animator")};attrs.CombatHitboxCount=5 end; return not data.fail end,
        ready=function() return data.ready end,
    },initial,template)
    return a,attrs,data
end
local function step(a,t) now=t; Demand.Step(a,now) end
local template={}
local m,ma,md=actor("Monster",0,nil,false,template)
local n,na,nd=actor("NPC",100)
step(m,0); step(n,0); Demand.Pump(); assert(queries==0 and md.release==0 and nd.release==0)
enabled=true
-- Same FULL exit threshold in Studio and production, regardless of debug cap.
players={player(109,0,9),player(5000,0,420)}
step(m,1); step(m,8); assert(md.release==0)
players={player(10000,0)}
assert(not Demand.CanSpawnShell(m.model,m.root,template))
step(m,9); step(n,9); step(m,13.9); assert(md.release==0)
n.attacking=true; step(n,14); assert(nd.release==0)
step(m,14); assert(md.release==1 and ma.Game1MnpcDemandStage=="shell" and ma.HP==77)
assert(Demand.CanSpawnShell(m.model,m.root,template))
if arg[3]=="debug" then assert(ma.Game1MnpcResourceAudit=="shell M0 B0 A0 H0") else assert(ma.Game1MnpcResourceAudit==nil) end
assert(not Demand.CanSpawnShell(m.model,m.root,{}))
local s,sa,sd=actor('Monster',200,nil,true,template)
assert(sa.Game1MnpcDemandStage=='shell' and not sa.Damageable and sd.release==0)
Demand.Remove(s.model)
n.attacking=false; step(n,16); step(n,21); assert(nd.release==1 and na.Game1MnpcDemandStage=="shell")
-- Nearest wins even if far actor's AI tick arrived first.
players={player(80,0)}; nd.ready=false
step(m,22); step(n,22); Demand.Pump(); assert(#queued==1 and na.Game1MnpcDemandStage=="loading")
dispatch(); step(n,23); step(m,23); Demand.Pump(); assert(#queued==0 and not na.Damageable and na.Game1MnpcDemandStage=='preparing')
nd.ready=true; step(n,24); assert(na.Game1MnpcDemandStage=="full" and na.Damageable)
if arg[3]=="debug" then assert(na.Game1MnpcResourceAudit=="full M1 B1 A1 H5") end
Demand.Pump(); assert(#queued==1); dispatch(); step(m,25); assert(ma.Damageable and ma.HP==77)
-- Release hysteresis, pinned effects, and disabled switch restores dormant actors.
players={}; ma.ActiveSkillEffects="Bleed"; step(m,26); step(m,32); assert(md.release==1)
ma.ActiveSkillEffects=nil; step(m,33); step(m,38); assert(md.release==2)
enabled=false; step(m,39); Demand.Pump(); dispatch(); step(m,40); assert(ma.Damageable and md.acquire==2)
-- Failed preparation cleanup, retry and ready timeout.
enabled=true; step(m,41); step(m,46); players={player(0,0)}; md.fail=true
step(m,47); Demand.Pump(); dispatch(); assert(ma.Game1MnpcDemandStage=="shell" and not ma.Damageable)
step(m,48); Demand.Pump(); assert(#queued==0); md.fail=false; md.ready=false; step(m,52); Demand.Pump(); dispatch()
step(m,68); assert(ma.Game1MnpcDemandStage=="shell")
step(m,73); Demand.Pump(); md.cancel=function() Demand.Remove(m.model); m.model.Parent=nil end; dispatch()
players={}; step(n,74); step(n,79); players={player(100,0)}; step(n,80); Demand.Pump(); dispatch(); step(n,81)
assert(na.Damageable and na.HP==77)
-- Disabled profile cannot release; authored FULL distance and live combat pins remain.
local d,da,dd=actor('NPC',0,'disabled'); players={}; step(d,82); step(d,90); assert(dd.release==0)
local l,la,ld=actor('NPC',0,'long'); players={player(309,0)}; step(l,91); step(l,99); assert(ld.release==0)
-- Authored aggro distance alone is not a FULL request. An actual target is.
local a,aa,ad=actor('Monster',0); aa.MonsterAggroRadius=600
players={player(110,0,9)}; step(a,100); step(a,105); assert(ad.release==1)
players={player(91,0,9)}; step(a,106); Demand.Pump(); assert(#queued==0)
players={player(90,0,9)}; step(a,107); Demand.Pump(); dispatch(); step(a,108); assert(aa.Damageable)
-- Any nearby player holds the rig; a distant player's long reach cannot
-- extend the reach of the nearby player. Actual long reach still holds.
local b,ba,bd=actor('NPC',0)
players={player(160,0,9),player(60,0,9)}; step(b,109); step(b,115); assert(bd.release==0)
players={player(160,0,9),player(500,0,420)}; step(b,116); step(b,121); assert(bd.release==1)
players={player(160,0,200)}; step(b,122); Demand.Pump(); dispatch(); step(b,123); assert(ba.Damageable)
players={player(160,0,9)}; b.target={}; step(b,124); step(b,130); assert(bd.release==1)
b.target=nil; step(b,131); step(b,136); assert(bd.release==2)
-- Shared visual distance is 3D, not an XZ-only release radius.
local v,va,vd=actor('Monster',0)
players={player(0,0,9,120)}; step(v,137); step(v,142); assert(vd.release==1)
print('M645 demand oracle: shared FULL thresholds, live per-player reach, mixed admission, 3D distance, pins, retries, timeout and cancellation passed')

-- M729: actual physical sleep on a qualified shell, not a visual-only LOD.
local f,fa,fd=actor('Monster',10000,nil,true,template,true)
players={}; now=150; Demand.Step(f,now,true)
assert(f.root.Anchored and f.physicalSleep and fd.pause==1 and fa.HP==77)
local radius,pin,qualify=Demand.WakeRadius(f)
assert(radius>=222 and not pin and qualify(player(10180,0,9),0) and not qualify(player(10500,0,9),0))
players={player(10180,0,9)}; Demand.Step(f,151,true)
assert(not f.root.Anchored and not f.physicalSleep and fd.resume==1 and fa.Game1MnpcDemandStage=='shell')
players={}; fd.allowPause=false; Demand.Step(f,152,true); assert(not f.root.Anchored)
fd.allowPause=true; ground=false; Demand.Step(f,153,true); assert(not f.root.Anchored)
ground=true; f.root.AssemblyLinearVelocity={Magnitude=4}; Demand.Step(f,154,true); assert(not f.root.Anchored)
f.root.AssemblyLinearVelocity=Vector3.zero; Demand.Step(f,155,true); assert(f.root.Anchored)
Demand.WakePhysical(f.model); assert(not f.root.Anchored and fd.resume==2)
fa.MonsterAggressive=true; f.aggroRadiusOf=function() return 300 end
players={player(10280,0,9)}; Demand.Step(f,156,true); assert(not f.root.Anchored)
players={}; Demand.Step(f,157,true); assert(f.root.Anchored)
Demand.Step(f,158,false); assert(not f.root.Anchored and fd.resume==3)
Demand.Step(f,159,true); assert(f.root.Anchored)
Demand.Remove(f.model); assert(not f.root.Anchored and fd.resume==3 and fd.owner==4 and fa.HP==77)
print('M729 physical sleep: visible ring, support/velocity/route gates, aggro, damage wake, disable and removal passed')
