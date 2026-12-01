-- Exercise real scheduler, queue, activity policy and player spatial index.
table.freeze=function(t) return t end
local now=0
local function signal() return {Connect=function(self,callback) self.callback=callback; return {Disconnect=function() end} end} end
local heartbeat=signal()
local players={PlayerAdded=signal(),PlayerRemoving=signal()}
local roster, snapshots={},0
function players:GetPlayers() snapshots=snapshots+1; return roster end
local function position(x,z) return {X=x,Z=z,Y=0} end
local function root(x,z)
    return {Parent=true,Anchored=true,Position=position(x,z),IsA=function(_,kind) return kind=='BasePart' end}
end
local function player(x,z,reach)
    local r=root(x,z)
    return {reach=reach or 9,Character={FindFirstChild=function(_,name) if name=='RootCollider' then return r end end,root=r}}
end
local stub={WaitForChild=function(_,name) return name end}
local shared={WaitForChild=function(_,name) if name=='world' then return stub else return name end end}
local storage={WaitForChild=function() return shared end}
local modules={
    GameOptions={AdaptiveAISettings=function() return {enabled=true,dormantSeconds=2} end},
    SpatialEnvelopeGrid=dofile('src/shared/world/SpatialEnvelopeGrid.luau'),
    ActorAIScheduleQueue=dofile('src/server/actor/ActorAIScheduleQueue.luau'),
    PlayerSpatialGrid=dofile('src/server/actor/PlayerSpatialGrid.luau'),
    ActorTargetRoot=dofile('src/server/actor/ActorTargetRoot.luau'),
    NavigationScheduler={Pump=function() end},
}
modules.MnpcDemandLifecycle={
    Step=function(a) a.demandSteps=(a.demandSteps or 0)+1 end, Pump=function() end, Remove=function() end,
    PlayerWakeReach=function(p) return p.reach end,
    WakeRadius=function(a)
        if a.busy then return nil,true end
        if a.shell then return 420,false,function(p,margin)
            local ppos=p.Character.root.Position
            local dx,dz=ppos.X-a.root.Position.X,ppos.Z-a.root.Position.Z
            return dx*dx+dz*dz<=math.max(100+margin,p.reach+margin)^2
        end,100 end
    end,
}
local env=setmetatable({game={GetService=function(_,name) return assert(({Players=players,RunService={Heartbeat=heartbeat},ReplicatedStorage=storage})[name],name) end},script={Parent=stub},require=function(name) return assert(modules[name],name) end,os={clock=function() return now end},task={spawn=function(fn,...) fn(...) end},warn=function(message) error(message) end},{__index=_G})
for _,name in ipairs({'PlayerSpatialIndex','ActorActivityPolicy','ActorSpatialWake','ActorAIScheduler'}) do
    modules[name]=assert(loadfile('src/server/actor/'..name..'.luau','t',env))()
end
local scheduler,policy=modules.ActorAIScheduler,modules.ActorActivityPolicy
local function actor(x,z,aggressive,shell)
    local attrs={LifeState='Alive',MonsterAggressive=aggressive}
    local a={root=root(x,z),active=true,state='Idle',nextTargetScanAt=0,shell=shell,aggroRadiusOf=function() return 16 end,steps=0}
    a.model={Parent=true,GetAttribute=function(_,key) return attrs[key] end}
    a.attrs=attrs
    scheduler.Register(a,.1,.1,function(agent,t)
        agent.steps=agent.steps+1; agent.nextTargetScanAt=t+.3
    end,nil,false,policy.MonsterDelay)
    return a
end
local function pump(t) now=t; heartbeat.callback() end
local far={}
for i=1,300 do far[i]=actor(1000+i*40,1000,true,false) end
local near=actor(0,0,true,false)
local shell=actor(0,300,false,true)
local active=actor(0,1000,true,false); active.state='Chase'; active.target={}
local human=player(0,0,9); roster={human}
pump(.1); assert(near.steps==1 and shell.steps==1 and active.steps==1)
for i=2,10 do pump(i*.1+.00001) end
assert(active.steps>=6 and near.steps>=3 and near.steps<=4)
for _,a in ipairs(far) do assert(a.steps==1) end
assert(shell.steps==1) -- inside maximum aim reach, but not real melee reach
-- Movement into far actor envelope (horizontal exact) wakes before fallback.
local f=far[1]; human.Character.root.Position=position(f.root.Position.X+15,f.root.Position.Z)
pump(1.11); pump(1.22); assert(f.steps==2 and far[2].steps==1)
-- Teleport within the same batch invalidates snapshot; no duplicate queue entry.
modules.PlayerSpatialIndex.Invalidate()
-- Equip a ranged weapon while outside the shell's FULL envelope; player query
-- expands by its own reach, not by indexing every shell across 420 studs.
human.Character.root.Position=position(0,0); human.reach=320
pump(1.33); pump(1.44); assert(shell.steps==2 and shell.demandSteps==2)
-- Explicit combat/retaliation wakes a dormant agent without any player nearby.
local damaged=far[3]; damaged.state='Aggro'; damaged.target={}; scheduler.Wake(damaged)
pump(1.55); assert(damaged.steps==2)
-- Removal does not leave a sleeping registration or dispatch another step.
local deleted=far[4]; scheduler.Remove(deleted)
human.Character.root.Position=deleted.root.Position
pump(1.66); pump(1.77); assert(deleted.steps==1)
-- Far fallback at two seconds, even with no players.
roster={}; pump(2.11); assert(far[5].steps==2)
-- Large or physically displaced profiles keep normal cadence instead of an unsafe envelope.
local Wake=modules.ActorSpatialWake.new(modules.PlayerSpatialIndex,function() end,function() return 0 end)
local a=far[6]; assert(Wake:Defer(a,1000,nil,nil,nil,.3,2,.1)==.1)
a.root.Anchored=false; a.root.AssemblyLinearVelocity={Magnitude=5}
assert(Wake:Defer(a,16,nil,nil,nil,.3,2,.1)==.1)
assert(Wake.grid.count==0)
print('M728 actual scheduler: 300 far actors, active cadence, local aggro wake, weapon reach shell wake, retaliation, removal, bounded fallback OK; snapshots='..snapshots)
