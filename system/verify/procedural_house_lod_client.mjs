import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const read=name=>readFileSync(new URL('../../'+name,import.meta.url),'utf8');
const source=read('src/client/world/HouseVisualAdapter.luau');
const candidates=read('src/client/world/LocationLodCandidates.luau');
const code=source.slice(source.indexOf('function Adapter:BindSettlement'),source.indexOf('function Adapter:_warn'));
const vm=await LuauState.createAsync();
const test=`local Adapter={}
${code}
local Candidates=(function()
${candidates}
end)()
local marker={values={},callbacks={}}
function marker:GetAttribute(k)return self.values[k]end
function marker:GetAttributeChangedSignal(k)return {Connect=function(_,f) self.callbacks[k]=f;return {} end}end
function marker:set(k,v)self.values[k]=v;self.callbacks[k]()end
local a,b={slug="a",houseActive=false,generation=0,actual="UNLOADED"},{slug="b",houseActive=false,generation=0,actual="UNLOADED"}
local adapter={settlementRecords={[1]={a,b}},settlementConnections={},requests={Invalidate=function()end},bindings={Unwatch=function()end},_unbind=function()end}
local changes,retired=0,0
Adapter.BindSettlement(adapter,marker,function()changes+=1 end,function()retired+=1 end)
marker:set("Game1SettlementHouse01","a");assert(a.houseActive and not b.houseActive and a.desired=="UNLOADED")
local index={Query=function()return {a,b}end};local c=Candidates.new(index);local pos={X=0,Y=0,Z=0};local found=c:Collect(pos,true);assert(#found==1 and found[1]==a)
a.actual="FULL";a.part={};marker:set("Game1SettlementHouse01","b");assert(not a.houseActive and b.houseActive and a.part==nil and a.actual=="UNLOADED" and retired==1)
found=c:Collect(pos,true);assert(#found==1 and found[1]==b)
marker:set("Game1SettlementHouse01",nil);found=c:Collect(pos,true);assert(#found==0)
assert(changes==4);return true`;
const rig = read('src/shared/world/HouseHingeRig.luau');
const controller = read('src/client/world/HouseHingeVisualController.luau');
const skinLifecycle = `
local Workspace = {GetServerTimeNow=function() return 100 end}
local CFrame = {fromAxisAngle=function(_, angle) return angle end}
local Contract, Registry, Collision = {}, {real_estate={}}, {Visual="Game1HouseHingeVisual"}
local Hinge = (function()
${rig.slice(rig.indexOf('local Rig = {}'))}
end)()
local HingeVisuals = (function()
${controller.slice(controller.indexOf('local Controller = {}'))}
end)()
local Policy = (function()
${read('src/shared/world/LocationLodDistancePolicy.luau')}
end)()
local Work = (function()
${read('src/client/world/LodRuntimeWork.luau')}
end)()
local attribute = Hinge.Attribute(Hinge.Door)
local house = {transition=90}
function house:GetAttribute(name) if name==attribute then return self.transition end end
local liveConnections = 0
house.AttributeChanged = {Connect=function(_, callback)
    liveConnections+=1
    house.callback=callback
    return {Disconnect=function() liveConnections-=1 end}
end}
local function makePart(class, parent)
    local part = {Parent=parent, CFrame={}, IsA=function(_, c) return c==class end,
        IsDescendantOf=function(self) return self.Parent~=nil end,
        GetAttribute=function(_, key) return key==Collision.Visual and class=="Part" end,
        Destroy=function(self) self.destroyed=true end}
    local up = {Dot=function() return 1 end}
    local position = setmetatable({}, {__sub=function() return {Magnitude=0} end})
    local bone = {Parent=part, Name=Hinge.Door, IsA=function(_, c) return c=="Bone" end,
        WorldCFrame={VectorToObjectSpace=function(_, axis) return axis end, UpVector=up, Position=position}}
    function part:GetDescendants() return {bone} end
    return part, bone
end
local proxy, serverBone = makePart("Part", house)
assert(Hinge.BindHouse(proxy)[Hinge.Door]==nil)
assert(Hinge.BindHouse(proxy,true)[Hinge.Door].joints[1].bone==serverBone)
local DebugIdentity = {Mark=function() end, HouseKey=function() return "" end}
function Workspace:GetFullName() return "Workspace" end
local Adapter = {}
local function customAppearance() end
${source.slice(source.indexOf('function Adapter:_unbind'),source.indexOf('-- Moving meshes'))}
${source.slice(source.indexOf('function Adapter:Commit'),source.indexOf('function Adapter:FollowMoving'))}
local work=Work.new()
local adapter=setmetatable({folder={},bindings={Watch=function()end,Unwatch=function()end},
    _proxy=function() return proxy end}, {__index=Adapter})
local visual={slug="house_level2_01",path={"01"},spec={name="door",skinned=true,moving=true,path={"door"}}}
local config={mode="full",lod1=150,hide=400,hysteresis=10}
local function approach()
    local part, bone=makePart("MeshPart",nil)
    visual.desired=Policy.ResolveHouse(390,"UNLOADED",config)
    assert(visual.desired=="FULL")
    assert(adapter:Commit({record=visual,variant="FULL"},{bundle=part,proxy=proxy,Release=function()end},work))
    assert(bone.Transform==math.pi/2 and part.Parent==adapter.folder and liveConnections==1)
    return part,bone
end
local part,bone=approach()
house.transition=-90
house.callback(attribute)
assert(bone.Transform==0 and serverBone.Transform==nil)
visual.desired=Policy.ResolveHouse(410,"FULL",config)
assert(visual.desired=="UNLOADED")
assert(adapter:Commit({record=visual,variant="UNLOADED"},nil,work))
assert(part.Parent==nil and visual.part==nil and liveConnections==0)
work:Cleanup(8)
assert(part.destroyed)
house.transition=90
local reloaded=approach()
assert(reloaded~=part)
return true
`;
try {
    for (const p of ['src/client/world/HouseVisualAdapter.luau','src/client/world/LocationWorldStreamer.luau','src/client/world/LocationLodCandidates.luau','src/server/world/ProceduralSettlement.luau','src/shared/world/LocationRuntimeManifestContract.luau']) {
        vm.loadstring(read(p),p,true);
    }
    assert.deepEqual(await vm.loadstring(test,'house active type lifecycle',true)(),[true]);
    assert.deepEqual(await vm.loadstring(skinLifecycle,'skinned house hide and return',true)(),[true]);
    console.log('PASS: settlement replacement, native carrier binding, skinned FULL -> UNLOADED -> FULL, instance destruction and restored hinge pose.');
} finally {
    vm.destroy();
}
