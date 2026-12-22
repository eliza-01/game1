// Run actual Game1Bridge dock and visibility controllers with disposable Studio doubles.
import { readFileSync } from 'node:fs';
import { LuauState } from 'luau-web';

const read = name => readFileSync(new URL('../studio-plugin/modules/' + name + '.luau', import.meta.url), 'utf8');
const commands = read('StudioActorSpawnCommands');
const gesture = commands.slice(commands.indexOf('    local function beginMonsterPlacement('), commands.indexOf('    local function handleMonsterSpawn('));
const simulation = String.raw`
local function signal()
    local s={handlers={}}
    function s:Connect(callback)
        local entry={live=true, callback=callback}
        table.insert(self.handlers,entry)
        function entry:Disconnect() self.live=false end
        return entry
    end
    function s:Fire(...)
        for _, entry in ipairs(table.clone(self.handlers)) do if entry.live then entry.callback(...) end end
    end
    return s
end
local task={defer=function(fn) fn() end}
local function warn(_) end
local function vector(x,y,z) return {X=x,Y=y,Z=z} end
local Vector2={zero=vector(0,0,0)}
local Vector3={new=vector,zero=vector(0,0,0)}
local UDim={new=function(...) return {...} end}
local UDim2={new=function(...) return {...} end,fromOffset=function(...) return {...} end}
local Color3={fromRGB=function(...) return {...} end}
local Enum=setmetatable({}, {__index=function(_, group)
    return setmetatable({}, {__index=function(_, name) return group.."."..name end})
end})
local DockWidgetPluginGuiInfo={new=function(...) return {...} end}
local methods={}
function methods:GetPropertyChangedSignal(key)
    local changed=self._changed
    changed[key]=changed[key] or signal()
    return changed[key]
end
function methods:IsA(kind)
    return kind==self._kind or (kind=="GuiButton" and self._kind=="TextButton")
        or (kind=="BasePart" and self._kind=="Part")
end
function methods:GetDescendants()
    local result={}
    local function visit(root)
        for _, child in ipairs(root._children) do table.insert(result,child); visit(child) end
    end
    visit(self)
    return result
end
function methods:IsDescendantOf(root)
    local ancestor=self.Parent
    while ancestor do
        if ancestor==root then return true end
        ancestor=ancestor.Parent
    end
    return false
end
function methods:ClearAllChildren()
    for _, child in ipairs(table.clone(self._children)) do child:Destroy() end
end
function methods:Destroy()
    self:ClearAllChildren()
    self.Parent=nil
end
function methods:GetAttribute(key) return self._attributes[key] end
function methods:SetAttribute(key,value) self._attributes[key]=value end
local Instance={}
function Instance.new(kind)
    local node={_kind=kind,_props={},_changed={},_attributes={},_children={}}
    node._props={Name=kind, Visible=true, Enabled=true, LocalTransparencyModifier=0, Activated=signal(),
        InputBegan=signal(), FocusLost=signal(), DescendantAdded=signal()}
    if kind=="BindableEvent" then
        local event=signal()
        node._props.Event=event
        node._props.Fire=function(_,...) event:Fire(...) end
    end
    return setmetatable(node, {
        __index=function(self,key) return methods[key] or self._props[key] end,
        __newindex=function(self,key,value)
            local previous=self._props[key]
            if previous==value then return end
            if key=="Parent" and previous then table.remove(previous._children,table.find(previous._children,self)) end
            self._props[key]=value
            if key=="Parent" and value then
                table.insert(value._children,self)
                local ancestor=value
                while ancestor do ancestor.DescendantAdded:Fire(self); ancestor=ancestor.Parent end
            end
            if self._changed[key] then self._changed[key]:Fire() end
        end,
    })
end
local game={PlaceId=7}
local running=false
local runService=Instance.new("RunService")
function runService:IsRunning() return running end
local selection={value={}, SelectionChanged=signal()}
function selection:Get() return self.value end
function selection:Set(value) self.value=value; self.SelectionChanged:Fire() end
local dock=Instance.new("DockWidgetPluginGui")
dock.Enabled=false
local settings={}
local plugin={Unloading=signal(),GetSetting=function(_,k) return settings[k] end,
    SetSetting=function(_,k,value) settings[k]=value end,
    CreateDockWidgetPluginGui=function(_,id) assert(id=="Game1MonsterSpawnAuthoring_v1"); return dock end}
local tools={}
local toolbar={CreateButton=function(_,id)
    local button={Click=signal(),SetActive=function(self,value) self.active=value end}
    tools[id]=button
    return button
end}
local workspace=Instance.new("Workspace")
local function marker(kind,id,spawnState)
    local root=Instance.new("Model")
    root:SetAttribute(kind,true)
    root:SetAttribute("SpawnId",id)
    root:SetAttribute("SpawnState",spawnState or "registered")
    root.Parent=workspace
    local point=Instance.new("Part"); point.Parent=root
    local billboard=Instance.new("BillboardGui"); billboard.Parent=root
    local ring=Instance.new("CylinderHandleAdornment"); ring.Parent=point
    return root,point,billboard,ring
end
local saved="spawn-alpha-001"
local second="spawn-beta-002"
local marker1,point1,label1,ring1=marker("Game1MonsterSpawnMarker",saved)
local marker2,point2=marker("Game1MonsterSpawnMarker",second)
local _,npc=marker("Game1NpcSpawnMarker","npc")
local _,loc=marker("Game1LocationMarker","location")
local _,preview=marker("Game1MonsterSpawnMarker","","preview")
local function makeRecord(id, name, balanceId)
    return {spawnId=id, monsterName=name, level=1, mapKey="main", placeId=7, balanceId=balanceId,
        rarity="rare", aggressive=true, deathChase=false, enabled=false, maxAlive=3, homeRadiusStuds=85,
        spawnRadius=20, respawnSeconds=14, yawDegrees=37.5, position={x=10,y=20,z=30}, updatedAtUtc="old"}
end
local source=makeRecord(saved,"Toad","monster_001")
local beta=makeRecord(second,"Wolf","monster_005")
local outside=makeRecord("spawn-other-place","Other","monster_004"); outside.placeId=8
local records={source,beta,outside}
local row={id="monster_001",nameEn="Toad",level=1,type="melee",ready=true}
local wolf={id="monster_005",nameEn="Wolf",level=1,type="melee",ready=true}
local species={{nameEn="Toad",nameRu="Toad",key="toad",levels={row}},{nameEn="Wolf",nameRu="Wolf",key="wolf",levels={wolf}}}
local defaults={mapKey="main", spawnRadius=15, maxAlive=2, respawnSeconds=6, homeRadiusStuds=50, enabled=true}
local guid,restores=0,0
local calls, drawn={}, {}
local http={JSONEncode=function(_,data) return data end,JSONDecode=function(_,data) return data end}
function http:GenerateGUID() guid+=1; return "generated-new-"..guid end
function http:RequestAsync(options)
    table.insert(calls,options)
    if options.Method=="GET" then
        return {Success=true,Body={species=species,records=table.clone(records),defaults=defaults,
            monsterRarityLimits={tiers={"origin","rare"}},monsterRarityOffsets={origin=0,rare=19}}}
    end
    assert(options.Url:match("studio%-apply$"))
    local body=options.Body
    if body.action=="delete" then
        assert(body.spawnId==saved and body.expectedUpdatedAtUtc=="old")
        table.remove(records,table.find(records,source))
        return {Success=true,Body={}}
    end
    assert(body.action=="apply" and body.spawnId~=saved and body.position and body.expectedUpdatedAtUtc==nil)
    local result=table.clone(body)
    result.updatedAtUtc="new"
    table.insert(records,result)
    return {Success=true,Body={record=result}}
end
local controller, placementAttempt, cancelled, draftPreview=nil,nil,0,nil
local markerBridge={Restore=function() restores+=1 end,
    UpdatePreview=function(data) draftPreview=data.spawnId end,
    ClearPreview=function(id) if draftPreview==id then draftPreview=nil end end,
    Draw=function(data) table.insert(drawn,data) end,
    Delete=function(id) assert(id==saved); marker1:Destroy() end}
function markerBridge.Place(data, finish, preserveYaw)
    placementAttempt={data=table.clone(data),finish=finish,preserveYaw=preserveYaw}
    return {Cancel=function() cancelled+=1; finish(nil,"Cancelled") end,Update=function() end}
end
local function find(predicate,parent)
    for _, part in ipairs((parent or dock):GetDescendants()) do
        if part:IsA("TextButton") and predicate(part) then return part end
    end
end
local function name(n,parent) return find(function(b) return b.Name==n end,parent) end
local function caption(prefix) return find(function(b) return b.Text:sub(1,#prefix)==prefix end) end
local function click(item) assert(item and item.Parent,"missing control"); item.Activated:Fire() end
local function posts() local count=0 for _, call in ipairs(calls) do if call.Method=="POST" then count+=1 end end return count end
`;
const assertions = String.raw`
local visibility=MarkerVisibility.new(plugin,toolbar,workspace)
visibility:BindMonsterSelection(selection)
controller=Authoring.new({plugin=plugin,toolbar=toolbar,RunService=runService,HttpService=http,
    markers=markerBridge,markerVisibility=visibility,agentBaseUrl="fixture",agentToken=""})
tools.Game1MonsterSpawnAuthoring.Click:Fire()
assert(dock.Enabled and restores==1 and #calls==1 and caption("Toad  Lv.") and not caption("Toad Lvl"))
assert(not caption("Other  Lv."))
local toad=caption("Toad  Lv.").Parent
local wolfRow=caption("Wolf  Lv.").Parent
click(name("ShowAllMonsterMarkers"))
assert(caption("Show all: Off") and point1.LocalTransparencyModifier==1 and label1.Enabled==false and ring1.Visible==false)
assert(npc.LocalTransparencyModifier==0 and loc.LocalTransparencyModifier==0 and preview.LocalTransparencyModifier==0)
selection:Set({point1})
assert(point1.LocalTransparencyModifier==0 and point2.LocalTransparencyModifier==1)
click(name("HideSpawnMarker",toad))
assert(caption("Show all: Mixed") and point1.LocalTransparencyModifier==1 and name("ShowSpawnMarker",toad))
assert(selection:Get()[1]==point1)
click(name("ShowSpawnMarker",wolfRow))
assert(point1.LocalTransparencyModifier==1 and point2.LocalTransparencyModifier==0 and posts()==0 and #calls==1)
click(name("ShowAllMonsterMarkers"))
assert(caption("Show all: On") and point1.LocalTransparencyModifier==0 and point2.LocalTransparencyModifier==0)
click(name("MonstersTab"))
assert(not name("CopySpawn") and not name("ShowAllMonsterMarkers") and caption("Toad Lvl 1"))
click(caption("Toad Lvl 1"))
assert(caption("Lv.1") and not caption("Toad  Lv."))
click(caption("Lv.1"))
assert(name("ShowAllMonsterMarkers") and caption("Place spawn zone") and posts()==0)
click(caption("< Cancel draft"))
assert(caption("Toad  Lv."))

click(name("CopySpawn",caption("Toad  Lv.").Parent))
local first=placementAttempt.data
assert(placementAttempt.preserveYaw and caption("< Cancel copy") and caption("Cancel placement"))
assert(first.spawnId~=saved and first.spawnId:match("^spawn%-generated%-new%-"))
assert(first.position==nil and first.updatedAtUtc==nil and first.expectedUpdatedAtUtc==nil and posts()==0)
for _, key in ipairs({"mapKey","placeId","balanceId","rarity","homeRadiusStuds","yawDegrees","aggressive","deathChase","enabled","maxAlive","spawnRadius","respawnSeconds"}) do
    assert(first[key]==source[key],key)
end
click(name("MonstersTab"))
assert(cancelled==1 and not caption("Cancel placement"))
click(name("SpawnsTab"))
assert(caption("Place spawn zone") and not caption("Apply"))
click(caption("< Cancel copy"))
assert(posts()==0 and source.position.x==10 and #records==3)

click(name("CopySpawn",caption("Toad  Lv.").Parent))
local new=placementAttempt.data.spawnId
assert(new~=first.spawnId)
placementAttempt.finish({position={x=5,y=6,z=7}, yawDegrees=37.5})
assert(posts()==0 and draftPreview==new and caption("Apply"))
click(caption("Apply"))
assert(posts()==1 and #records==4 and #drawn==1 and drawn[1].spawnId==new and drawn[1].yawDegrees==37.5)
assert(drawn[1].position.x==5 and records[1]==source and source.position.x==10)
click(caption("Toad  Lv.1  Rare  PENDING  " .. saved:sub(-8)))
assert(draftPreview==saved)
click(caption("Delete saved zone"))
assert(posts()==1)
click(caption("Confirm delete"))
assert(posts()==2 and #records==3)
assert(npc.LocalTransparencyModifier==0 and loc.LocalTransparencyModifier==0)
plugin.Unloading:Fire()
assert(point2.LocalTransparencyModifier==0)
`;
const nativeGesture = String.raw`
local mouse={Target=true,Hit={Position=vector(10,20,30)},Move=signal(),Button1Down=signal()}
local plugin={Deactivation=signal(),GetMouse=function() return mouse end,
    Activate=function() end,Deactivate=function() end}
local UserInputService={InputBegan=signal()}
local services={RunService=runService}
local function monsterSpawnCameraYaw() return 180 end
local monsterDraftMarker
local function createMonsterSpawnMarker() return {Parent=true,Destroy=function(self) self.Parent=nil end} end
local movedYaw
local function moveMonsterSpawnMarker(_,_,yaw) movedYaw=yaw end
local function updateMonsterZone() end
` + gesture + String.raw`
local result
beginMonsterPlacement({yawDegrees=37.5},function(value) result=value end,true)
mouse.Move:Fire(); assert(movedYaw==37.5)
mouse.Button1Down:Fire(); assert(result.yawDegrees==37.5 and result.position.x==10)
beginMonsterPlacement({yawDegrees=37.5},function(value) result=value end,false)
mouse.Move:Fire(); assert(movedYaw==180)
mouse.Button1Down:Fire(); assert(result.yawDegrees==180)
`;
const state = await LuauState.createAsync();
try {
    const run = state.loadstring(simulation
        + '\nlocal MarkerVisibility=(function()\n' + read('StudioMarkerVisibility') + '\nend)()\n'
        + 'local Authoring=(function()\n' + read('StudioMonsterSpawnAuthoring') + '\nend)()\n'
        + assertions + '\ndo\n' + nativeGesture + '\nend\n', 'studio-monster-spawns', true);
    await run();
    console.log('PASS: actual dock controls, marker isolation/selection, copy/cancel/apply/delete, placement yaw');
} finally {
    state.destroy();
}
