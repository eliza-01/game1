import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const source = readFileSync(new URL('../../src/server/world/EmptyPlotArrival.luau', import.meta.url), 'utf8');
const clearance = readFileSync(new URL('../../src/server/character/CharacterDestinationClearance.luau', import.meta.url), 'utf8');
const destinations = readFileSync(new URL('../../src/server/character/CharacterDestination.luau', import.meta.url), 'utf8');
const skill = readFileSync(new URL('../../src/server/character/SkillService.luau', import.meta.url), 'utf8');
const vm = await LuauState.createAsync();
try {
    const run = vm.loadstring(`
local function token(name)
    return {
        WaitForChild=function(_, child) return token(child) end,
        FindFirstChild=function(_, child) return token(child) end,
        IsA=function(_, class) return class=="ModuleScript" and name=="SkillCatalog" end,
        name=name,
    }
end
local shared = token("shared")
local function vector(x,y,z)
    return setmetatable({ X=x,Y=y,Z=z }, {
        __div=function(a,b) return vector(a.X/b,a.Y/b,a.Z/b) end,
        __sub=function(a,b) return vector(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end,
        __add=function(a,b) return vector(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end,
    })
end
local heading = {}
local function frame(x,y,z)
    return setmetatable({Position=vector(x,y,z),Rotation=heading,
        PointToObjectSpace=function(_,p) return p-vector(2,12,-3) end}, {
        __mul=function(a,b) return {Position=a.Position+b.Position} end,
        __add=function(a,b) return frame(a.Position.X+b.X,a.Position.Y+b.Y,a.Position.Z+b.Z) end,
    })
end
local Vector3 = { new = vector }
local CFrame = { new = frame }
local RaycastParams = { new = function() return {} end }
local OverlapParams = { new = function() return {} end }
local Enum = { RaycastFilterType = { Exclude = "exclude" }, Material = { Water="water" } }
local exactCalls, exactHits, errorInProbe, lastProbe = 0, {}, false, nil
local Instance = {new=function(kind)
    if kind=="Part" then
        lastProbe={Destroy=function(self) self.Parent=nil; self.destroyed=true end}
        return lastProbe
    end
    return {OnServerEvent={Connect=function() end}}
end}
local actor, folder, marker = {}, {}, {}
local kids, ground, obstacle, rayCalls, overlapCalls = {}, nil, false, 0, 0
function folder:GetChildren() return kids end
local volume = {
    Size=vector(14,12,14), CFrame=frame(2,12,-3),
    GetPivot=function() error("volume center is the contract, not pivot offset") end,
}
local houses, houseModels, plotIndex, land, observed
local actorGround = {}
local Terrain = {}
local Workspace = {
    Terrain=Terrain,
    Raycast=function(_, origin, direction, params)
        rayCalls+=1
        assert(params.RespectCanCollide and params.FilterDescendantsInstances[1]==actor)
        if ground and ground.Position.Y<=origin.Y and ground.Position.Y>=origin.Y+direction.Y then
            return ground
        end
    end,
    GetPartsInPart=function(self, probe, params)
        exactCalls+=1
        assert(probe==lastProbe and probe.Parent==self and probe.Anchored and not probe.CanCollide
            and not probe.CanTouch and not probe.CanQuery and not probe.Archivable)
        assert(params.RespectCanCollide and params.FilterDescendantsInstances[1]==actor)
        if errorInProbe then error("query unavailable") end
        return exactHits
    end,
    GetPartBoundsInBox=function(_,query,size,params)
        overlapCalls+=1
        assert(params.RespectCanCollide and params.FilterDescendantsInstances[1]==actor)
        return if obstacle then {{CanCollide=true}} else {}
    end,
}
local Players={
    PlayerAdded={Connect=function() end}, PlayerRemoving={Connect=function() end},
    GetPlayers=function() return {} end,
}
local plot = {FindFirstChild=function(_, name) if name=="31" then return folder end end}
function Workspace:FindFirstChild(name) if name=="Plots" then return plot end end
function folder:FindFirstChild(name) if name=="Houses" then return houses end end
local game={GetService=function(_,service)
    if service=="Workspace" then return Workspace end
    if service=="Players" then return Players end
    return shared
end}
local task={delay=function() end}
local script=token("SkillService")
script.Parent=token("character")
script.Parent.Parent=token("server")
local loaded={}
local function require(module)
    if module.name=="PlotVolumeContract" then
        return {Volume=function(c,ws) return if c==folder and ws==Workspace then volume else nil end}
    elseif module.name=="HouseSpawnOrientation" then
        return {Upright=function(cf,fromBone,offset)
            assert(offset==3 or offset==0)
            if fromBone then observed=cf end
            return frame(cf.Position.X,cf.Position.Y+offset,cf.Position.Z)
        end}
    elseif module.name=="ArrivalPlots" then
        return {OwnedIndex=function() return plotIndex end}
    elseif module.name=="SkillCastState" then
        return {Create=function(_,_,_,_,destination) loaded.destination=destination; return {} end}
    elseif loaded[module.name] then
        return loaded[module.name]
    end
    return {RootAnchorOffset=3,NavigationHipHeight=1.8,NavigationCenterOffset=3,NavigationRootSize=vector(2,4,2)}
end
local Arrival=(function()
${source}
end)()
local Clearance=(function()
${clearance}
end)()
assert(Arrival.Resolve({})==nil and rayCalls==0)
local target, reason, airborne = Arrival.Resolve(folder)
assert(reason==nil and airborne==true and target.Position.X==2 and target.Position.Y==12 and target.Position.Z==-3)
assert(Clearance.IsClear(actor,target,airborne) and rayCalls==0 and overlapCalls==1)
obstacle=true
assert(not Clearance.IsClear(actor,target,airborne) and rayCalls==0 and overlapCalls==2)
obstacle=false
marker.Name, marker.IsA = "plot_spawn_01", function(_,class) return class=="BasePart" end
marker.Position=vector(1,11,1)
marker.CFrame=frame(1,11,1)
kids={marker}
local marked, _, markerAirborne=Arrival.Resolve(folder)
assert(marked.Position.Y==14 and markerAirborne~=true)
assert(not Clearance.IsClear(actor,marked,markerAirborne) and rayCalls==1)
ground={Position=marker.Position,Normal=vector(0,1,0)}
assert(Clearance.IsClear(actor,marked,markerAirborne) and rayCalls==2)
kids={marker,marker}
local ambiguous,ambiguousReason=Arrival.Resolve(folder)
assert(ambiguous==nil and ambiguousReason=="destination_ambiguous")
kids={marker}
marker.Position=vector(99,0,0)
assert(Arrival.Resolve(folder)==nil and rayCalls==2)

loaded.EmptyPlotArrival,loaded.CharacterDestinationClearance=Arrival,Clearance
loaded.CharacterDestination=(function()
${destinations}
end)()
local service=(function()
${skill}
end)()
service.Start()
local destination=loaded.destination
local player={Character=actor,Parent=Players}
local function plotDestination() return destination(player,actor,"plot") end
local floor={Name="house_floor_01_spawn_socket", IsA=function(_, class) return class=="Bone" end,
    TransformedWorldCFrame=frame(99,99,99)}
-- Saved L1 socket foot on debug plot 31 is about 0.94 stud below the plot base.
land={Name="land_spawn_01_socket", IsA=floor.IsA, TransformedWorldCFrame=frame(511.01,-55.14,-369.68)}
local nodes={floor,land}
local house={IsA=function(_, class) return class=="Model" end,
    GetAttribute=function(_, key) if key=="Game1PlotIndex" then return 31 end end,
    GetDescendants=function() return nodes end,
    GetPivot=function() error("owned house pivot is never the destination") end,
}
local decor={IsA=house.IsA, GetAttribute=function(_, key)
    if key=="Game1PlotIndex" then return 31 elseif key=="Game1SettlementDecoration" then return true end
end, GetDescendants=function() error("never select decoration socket") end}
houses={GetChildren=function() return houseModels end}
houseModels={house,decor}
ground={Position=vector(511.01,-54.20,-369.68),Normal=vector(0,1,0),Instance=Terrain}
assert(plotDestination()==nil) -- no ownership, even when a house exists
plotIndex=31
assert(not Clearance.IsClear(actor,frame(511.01,-52.14,-369.68),false)) -- old short ray fails
assert(loaded.CharacterDestination.HasHome(player))
assert(loaded.CharacterDestination.Resolve(player,actor,"home"))
local landed=assert(plotDestination())
assert(observed==land.TransformedWorldCFrame and landed.Position.X==511.01
    and math.abs(landed.Position.Y+51.2)<0.001 and landed.Position.Z==-369.68
    and landed.Rotation==heading and exactCalls==0)
-- A coarse-box false positive is allowed after the exact query; solid overlap is not.
obstacle=true
assert(plotDestination() and exactCalls==1 and lastProbe.destroyed)
exactHits={{CanCollide=true}}
local blocked, blockReason=plotDestination()
assert(blocked==nil and blockReason=="destination_blocked" and exactCalls==2 and lastProbe.destroyed)
errorInProbe=true
assert(plotDestination()==nil and exactCalls==3 and lastProbe.destroyed)
errorInProbe,obstacle=false,false
ground.Instance=actorGround
assert(plotDestination()==nil) -- not on a moving body
ground.Instance,ground.Material=Terrain,"water"
assert(plotDestination()==nil)
ground.Material=nil
ground.Position=vector(511.01,-57.15,-369.68)
assert(plotDestination()==nil) -- do not land a floor below the socket
ground.Position=vector(511.01,-53.32,-369.68)
assert(plotDestination()==nil) -- just outside allowed rise
ground.Position=vector(511.01,-54.20,-369.68)
ground.Normal=vector(0,0.65,0)
assert(plotDestination()==nil)
ground.Normal=vector(0,1,0)
nodes={floor}
local missing, missingReason=plotDestination()
assert(missing==nil and missingReason=="destination_unavailable")
nodes={land,land}
local duplicate, duplicateReason=plotDestination()
assert(duplicate==nil and duplicateReason=="destination_ambiguous")
kids={}
houseModels={decor}
assert(loaded.CharacterDestination.HasHome(player))
local empty=assert(plotDestination())
local home=assert(loaded.CharacterDestination.Resolve(player,actor,"home"))
assert(empty.Position.X==2 and empty.Position.Y==12 and empty.Position.Z==-3)
assert(home.Position.X==2 and home.Position.Y==12 and home.Position.Z==-3)
obstacle=true
assert(loaded.CharacterDestination.HasHome(player)) -- clearance is checked at selection, not visibility
assert(loaded.CharacterDestination.Resolve(player,actor,"home")==nil)
obstacle=false
houseModels={house}; nodes={floor}
assert(not loaded.CharacterDestination.HasHome(player)) -- malformed owned house must not fall back
assert(loaded.CharacterDestination.Resolve(player,actor,"home")==nil)
houseModels={decor};plotIndex=nil
assert(not loaded.CharacterDestination.HasHome(player))
assert(loaded.CharacterDestination.Resolve(player,actor,"home")==nil)
return true
`, 'empty-plot-arrival', true);
    assert.deepEqual(await run(), [true]);
    console.log('PASS: empty plot policy and owned land-socket clearance');
} finally { vm.destroy(); }
