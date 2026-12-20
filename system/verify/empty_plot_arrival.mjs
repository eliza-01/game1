import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const { LuauState } = await import(process.env.LUAU_WEB_MODULE || 'luau-web');
const source = readFileSync(new URL('../../src/server/world/EmptyPlotArrival.luau', import.meta.url), 'utf8');
const clearance = readFileSync(new URL('../../src/server/character/CharacterDestinationClearance.luau', import.meta.url), 'utf8');
const vm = await LuauState.createAsync();
try {
    const run = vm.loadstring(`
local function token(name) return { WaitForChild = function(_, child) return token(child) end, name = name } end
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
    })
end
local Vector3 = { new = vector }
local CFrame = { new = frame }
local RaycastParams = { new = function() return {} end }
local OverlapParams = { new = function() return {} end }
local Enum = { RaycastFilterType = { Exclude = "exclude" } }
local actor, folder, marker = {}, {}, {}
local kids, ground, obstacle, rayCalls, overlapCalls = {}, nil, false, 0, 0
function folder:GetChildren() return kids end
local volume = {
    Size=vector(14,12,14), CFrame=frame(2,12,-3),
    GetPivot=function() error("volume center is the contract, not pivot offset") end,
}
local Workspace = {
    Raycast=function() rayCalls+=1; return ground end,
    GetPartBoundsInBox=function(_,query,size,params)
        overlapCalls+=1
        assert(params.RespectCanCollide and params.FilterDescendantsInstances[1]==actor)
        return if obstacle then {{CanCollide=true}} else {}
    end,
}
local game = { GetService = function(_,service) return if service=="Workspace" then Workspace else shared end }
local function require(module)
    if module.name=="PlotVolumeContract" then
        return {Volume=function(c,ws) return if c==folder and ws==Workspace then volume else nil end}
    elseif module.name=="HouseSpawnOrientation" then
        return {Upright=function(cf,fromBone,offset)
            assert(not fromBone and (offset==3 or offset==0))
            return frame(cf.Position.X,cf.Position.Y+offset,cf.Position.Z)
        end}
    end
    return {RootAnchorOffset=3,NavigationCenterOffset=3,NavigationRootSize=vector(2,4,2)}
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
return true
`, 'empty-plot-arrival', true);
    assert.deepEqual(await run(), [true]);
    console.log('PASS: empty plot center, airborne clearance and marker policy');
} finally { vm.destroy(); }
