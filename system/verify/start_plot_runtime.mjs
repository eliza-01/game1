// Actual Luau gateway and reservation policy, with engine and roster doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const checkout=new URL('../../',import.meta.url);
const read=name=>{try{return readFileSync(new URL(name,checkout),'utf8')}catch(error){
  if(!process.env.GAME1_START_PLOT_BASE_ROOT||error.code!=='ENOENT')throw error;
  return readFileSync(resolve(process.env.GAME1_START_PLOT_BASE_ROOT,name),'utf8');
}};
const vm=await LuauState.createAsync();
const modules={
  GameOptions:'src/shared/GameOptions.luau',
  Gateway:'src/server/character/CharacterCreationGateway.luau',
  ArrivalPlots:'src/server/world/ArrivalPlots.luau',
  PlotSelectionView:'src/client/character/PlotSelectionView.luau',
  CharacterCreationController:'src/client/character/CharacterCreationController.luau',
  CharacterService:'src/server/character/CharacterService.luau'
};
const code=Object.fromEntries(Object.entries(modules).map(([m,p])=>[m,read(p)]));
for(const [m,s] of Object.entries(code))vm.loadstring(s,m,true);
const bootstrap=`
local function tree()
    local t={}
    t.Parent=t
    local find=function(_,name)return setmetatable({key=name},{__index=t})end
    t.WaitForChild=find
    return t
end
local t=tree()
local script={Parent=t}
local Players={}
local studio=false
local RunService={IsStudio=function()return studio end}
local function lookup(items)
    return {FindFirstChild=function(_,name)return items[name]end}
end
local workspacePlots={}
for i=1,3 do
    local p=lookup({})
    p.volume={CFrame="world frame "..i,Size="world size "..i}
    workspacePlots[string.format("%02d",i)] = p
end
local Workspace=lookup({Plots=lookup(workspacePlots)})
local game={GetService=function(_,name)
    if name=="RunService" then return RunService end
    if name=="Workspace" then return Workspace end
    if name=="Players" then return Players end
    return t
end}
local modules, cache={},{}
local function require(ref)
    local n=if type(ref)=="table" then ref.key else ref
    if cache[n]==nil then cache[n]=assert(modules[n],n)() end
    return cache[n]
end
local now=100
local os={clock=function()return now end}
local task={spawn=function(fn)fn()end,defer=function(fn,...)fn(...)end}
local Instance={new=function(name)return {IsA=function(_,value)return name==value end} end}
local function makePlayer(record)
    local attrs={}
    return {Parent=Players,record=record,profileOps=0,spawns=0,keys=0,spawned=false,
        GetAttribute=function(_,n)return attrs[n]end,SetAttribute=function(_,n,v)attrs[n]=v end,
        FindFirstChildOfClass=function()return nil end}
end
local registry={characterCreation={enabled=false}}
local placed={}
cache.GameOptionsRegistry=registry
cache.CharacterRosterGateway={Bind=function()end,Publish=function()end}
cache.CharacterCreationSavedColorStore={Bind=function()end,Forget=function()end}
cache.HouseKeys={Grant=function(p) p.keys+=1 end,Clear=function()end,Forget=function()end}
cache.PlotVolumeContract={Volume=function(f)return f and f.volume end}
cache.StarterPlotRegistry={[1]=true,[2]=true,[3]=true}
cache.ProceduralSettlement={Start=function()end,CanPlace=function(i,slug)
    return if slug=="house_level2_01" then i<=2 elseif slug=="house_level1_01" then i==3 or i==4
        else slug=="saved_house" and i<=3 and i~=2
end,Build=function(i,slug)return {index=i,slug=slug,Destroy=function() end}end,RemoveDecoration=function()end,PlaceOwned=function(i,slug)placed[i]=slug;return true end,
IsDecoration=function()return false end,Fill=function(i)placed[i]=nil end}
local profile={
    Ready=function(p)p.profileOps+=1;return p.record~=nil end,
    Load=function(p)p.profileOps+=1;if p.storageUnavailable then return nil,false,false end;return p.record,true,true end,
    Create=function(p,archetype,appearance)p.profileOps+=1;p.record={id="auto",archetype=archetype,appearance=appearance};return true,true end,
    Get=function(p)p.profileOps+=1;return p.record end,
    SetValidatedAppearance=function()end,
    SpawnFrame=function()return "saved_position" end,
}
local function invoke(gateway,field,player,...)
    now+=2
    return gateway[field].OnServerInvoke(player,...)
end
`;
const main=`
local Shared=require("GameOptions")
local Gateway=require("Gateway")
local Arrival=require("ArrivalPlots")
assert(Shared.StartPlotSettings().selectionEnabled==false)
registry.characterCreation.enabled=true
assert(Shared.StartPlotSettings().selectionEnabled and Shared.StartPlotSettings().debugEnabled)
assert(Shared.StartPlotSettings().debugHouseSlug=="house_level2_01")
registry.startPlot={selectionEnabled=false,debugEnabled=false,debugPlotIndex=2.5}
assert(not Shared.StartPlotSettings().selectionEnabled and Shared.StartPlotSettings().debugPlotIndex==0)
registry.characterCreation.enabled=false
registry.startPlot={selectionEnabled=true,debugEnabled=true,debugPlotIndex=2}
assert(Shared.StartPlotSettings().selectionEnabled and Shared.StartPlotSettings().debugPlotIndex==2)

local function open(creation,selection,debug,preferred, house, automatic)
    registry.characterCreation.enabled=creation
    registry.startPlot={selectionEnabled=selection,debugEnabled=debug,debugPlotIndex=preferred,debugHouseSlug=house}
    local g=Gateway.new(creation,function()return true end,function(p,archetype,appearance,frame)
        p.spawns+=1
        if p.failSpawn then return nil end
        p.spawnRecord={id=archetype,appearance=appearance,frame=frame}
        p.Character={};p.spawned=true
        return p.Character
    end,function(_,value)return value end,profile,function(p)p.Character=nil end,Shared.StartPlotSettings(),if automatic then function()return "human_male" end else nil)
    local remotes={FindFirstChild=function()return nil end}
    local fields={}
    local realNew=Instance.new
    Instance.new=function(name)
        return setmetatable(realNew(name),{__newindex=function(obj,k,v)
            rawset(obj,k,v); if k=="Name" then fields[v]=obj end
        end})
    end
    g:Bind(remotes)
    Instance.new=realNew
    return g,fields
end
local function standard(id,house)
    return {id=id,archetype="human_male",appearance={saved=true},houseSlug=house}
end
local g,r=open(false,false,true,2)
local legacy=makePlayer()
g:Join(legacy)
assert(legacy.spawned and legacy.profileOps==0 and legacy:GetAttribute("Game1OwnedPlotIndex")==nil)
assert(not invoke(r,"CharacterArrivalPlot",legacy,"list").ok)

-- No roster: same authority, no pre-spawn / profile reads / return to characters.
studio=true
g,r=open(false,true,true,2)
local one,two=makePlayer(),makePlayer()
g:Join(one);g:Join(two)
assert(one:GetAttribute("CharacterCreationStatus")=="plot_selection" and not one.spawned and one.profileOps==0)
assert(not invoke(r,"CharacterCreationEnter",one,"fake").ok)
assert(invoke(r,"CharacterArrivalPlot",one,"back").error=="no_character_selection")
local list=invoke(r,"CharacterArrivalPlot",one,"list")
assert(list.ok and list.preferredPlot==2 and #list.plots==2 and one.spawns==0 and one.profileOps==0)
assert(invoke(r,"CharacterArrivalPlot",one,"view",2).hasHouse==true)
assert(invoke(r,"CharacterArrivalPlot",two,"claim",2).ok)
assert(two.spawnRecord.id=="" and two.spawnRecord.frame==nil and two.keys==1 and placed[2]=="house_level2_01")
assert(two:GetAttribute("CharacterCreationStatus")=="world" and two:GetAttribute("Game1OwnedPlotIndex")==2)
assert(not invoke(r,"CharacterArrivalPlot",two,"claim",1).ok and two.spawns==1)
assert(invoke(r,"CharacterArrivalPlot",one,"list").preferredPlot==nil)
assert(invoke(r,"CharacterArrivalPlot",one,"claim",2).error=="plot_taken")
one.failSpawn=true
assert(invoke(r,"CharacterArrivalPlot",one,"claim",1).error=="spawn_failed")
assert(one:GetAttribute("CharacterCreationStatus")=="plot_selection" and one:GetAttribute("Game1OwnedPlotIndex")==nil)
assert(table.find(invoke(r,"CharacterArrivalPlot",one,"list").plots,1)==1)
one.failSpawn=false
assert(invoke(r,"CharacterArrivalPlot",one,"claim",1).ok and one.profileOps==0)
g:Leave(one);g:Leave(two)

-- Preferred Studio plot is independent of the test house and cannot override normal availability.
g,r=open(false,true,false,3)
local independent=makePlayer()
g:Join(independent)
list=invoke(r,"CharacterArrivalPlot",independent,"list")
assert(list.preferredPlot==3 and #list.plots==3)
assert(invoke(r,"CharacterArrivalPlot",independent,"view",3).hasHouse==false)
g:Leave(independent)

-- Explicit house uses only its compatible starter plots; an occupied one never swaps houses.
local outside=lookup({});outside.volume={CFrame="outside starter list",Size="volume"};workspacePlots["04"]=outside
g,r=open(false,true,true,4,"house_level1_01")
local tester=makePlayer()
local previewGui={}
tester.FindFirstChildOfClass=function(_,class)assert(class=="PlayerGui");return previewGui end
g:Join(tester)
list=invoke(r,"CharacterArrivalPlot",tester,"list")
assert(list.ok and #list.plots==1 and list.plots[1]==3 and list.preferredPlot==nil and not list.debugHouseUnavailable)
assert(invoke(r,"CharacterArrivalPlot",tester,"claim",4).error=="plot_taken" and not tester.spawned)
local viewed=invoke(r,"CharacterArrivalPlot",tester,"view",3)
assert(viewed.ok and viewed.debugHouseSlug=="house_level1_01")
assert(viewed.hasHouse and tester:GetAttribute("Game1OwnedPlotIndex")==nil)
assert(invoke(r,"CharacterArrivalPlot",tester,"claim",3).ok and placed[3]=="house_level1_01")
local waiting=makePlayer()
g:Join(waiting)
list=invoke(r,"CharacterArrivalPlot",waiting,"list")
assert(#list.plots==0 and not list.debugHouseUnavailable and not waiting.spawned)
g:Leave(tester);g:Leave(waiting)
assert(Shared.StartPlotSettings().debugHouseSlug=="house_level1_01")

-- Only stale/invalid configuration opens ordinary plots (with notice), never another test house.
for _, slug in ipairs({"missing_house","INVALID / path",""}) do
    g,r=open(false,true,true,2,slug)
    local fallback=makePlayer()
    g:Join(fallback)
    list=invoke(r,"CharacterArrivalPlot",fallback,"list")
    assert(list.debugHouseUnavailable and list.preferredPlot==2 and #list.plots==3)
    viewed=invoke(r,"CharacterArrivalPlot",fallback,"view",2)
    assert(viewed.ok and not viewed.hasHouse and viewed.debugHouseSlug==nil)
    assert(invoke(r,"CharacterArrivalPlot",fallback,"claim",2).ok and placed[2]==nil and fallback.keys==0)
    g:Leave(fallback)
end
g,r=open(true,true,true,3,"missing_house")
local fallbackOwner=makePlayer(standard("owned","saved_house"))
g:Join(fallbackOwner)
assert(invoke(r,"CharacterCreationEnter",fallbackOwner,"owned").ok)
assert(invoke(r,"CharacterArrivalPlot",fallbackOwner,"list").debugHouseUnavailable)
viewed=invoke(r,"CharacterArrivalPlot",fallbackOwner,"view",3)
assert(viewed.ok and viewed.hasHouse and viewed.debugHouseSlug==nil)
assert(invoke(r,"CharacterArrivalPlot",fallbackOwner,"claim",3).ok and placed[3]=="saved_house")
g:Leave(fallbackOwner)

-- Roster + no plot picker: existing profile and saved-world position, no Arrival reservation.
g,r=open(true,false,true,1)
local direct=makePlayer(standard("roster","saved_house"))
g:Join(direct);assert(not direct.spawned and direct:GetAttribute("CharacterCreationStatus")=="selection")
assert(not invoke(r,"CharacterCreationEnter",direct,"wrong").ok)
assert(invoke(r,"CharacterCreationEnter",direct,"roster").ok)
assert(direct.spawned and direct.spawnRecord.id=="human_male" and direct.spawnRecord.frame=="saved_position"
    and direct.keys==0 and direct:GetAttribute("Game1OwnedPlotIndex")==nil)
assert(not invoke(r,"CharacterArrivalPlot",direct,"claim",1).ok)

-- Published automatic-entry: creation UI disabled, profile still loaded.
studio=false
g,r=open(false,false,false,0,nil,true)
local auto=makePlayer(standard("existing","saved_house"))
g:Join(auto)
assert(auto.spawned and auto.profileOps>0 and auto.spawnRecord.id=="human_male" and auto.spawnRecord.frame=="saved_position")
assert(auto:GetAttribute("CharacterCreationStatus")=="world" and auto:GetAttribute("CharacterProfilePersisted")==true)
local freshAuto=makePlayer()
g:Join(freshAuto)
assert(freshAuto.spawned and freshAuto.record.id=="auto" and freshAuto.spawnRecord.appearance==nil)
local failedAuto=makePlayer();failedAuto.storageUnavailable=true;g:Join(failedAuto)
assert(not failedAuto.spawned and failedAuto:GetAttribute("CharacterCreationStatus")=="storage_unavailable")
g,r=open(false,true,false,0,nil,true)
local autoPlot=makePlayer(standard("existing","saved_house"));g:Join(autoPlot)
assert(not autoPlot.spawned and autoPlot:GetAttribute("CharacterCreationStatus")=="plot_selection")
assert(invoke(r,"CharacterArrivalPlot",autoPlot,"claim",1).ok and autoPlot.spawnRecord.frame=="saved_position")
g:Leave(autoPlot)

-- Published mode: ignore both debug settings and use the resident's own compatible house.
studio=false
g,r=open(true,true,true,2,"house_level1_01")
local saved=makePlayer(standard("saved","saved_house"))
g:Join(saved)
assert(invoke(r,"CharacterCreationEnter",saved,"saved").ok)
assert(invoke(r,"CharacterArrivalPlot",saved,"back").ok)
assert(not saved.spawned and saved:GetAttribute("CharacterCreationStatus")=="selection")
assert(invoke(r,"CharacterCreationEnter",saved,"saved").ok)
list=invoke(r,"CharacterArrivalPlot",saved,"list")
assert(list.preferredPlot==nil and #list.plots==2 and not table.find(list.plots,2) and not list.debugHouseUnavailable)
assert(invoke(r,"CharacterArrivalPlot",saved,"view",1).hasHouse)
assert(invoke(r,"CharacterArrivalPlot",saved,"claim",1).ok and placed[1]=="saved_house" and saved.keys==1)
assert(saved.spawnRecord.frame=="saved_position")
g:Leave(saved)
return true
`;
try {
  const full=bootstrap+Object.entries(code).slice(0,3).map(([n,s])=>`\nmodules.${n}=function()\n${s}\nend\n`).join('')+main;
  try {assert.deepEqual(await vm.loadstring(full,'start-plot-gateway',true)(),[true]);}
  catch(e){const line=Number(String(e).match(/:(\d+):/)?.[1]);if(line)console.error(full.split('\n').slice(line-2,line+1));throw e;}
  const tail=code.PlotSelectionView.slice(code.PlotSelectionView.indexOf('function View.StartStandalone('));
  const client=`
local function signal()
    local callback
    return {Connect=function(_,f)callback=f;return {Disconnect=function()callback=nil end}end,
        Once=function(_,f)callback=f end,Fire=function()if callback then callback() end end}
end
local playerGui={blocked=true,SetAttribute=function(self,k,v)assert(k=="Game1CharacterSceneInputBlocked");self.blocked=v end}
local gui={Parent=playerGui,Destroying=signal()}
function gui:Destroy()self.Destroying.Fire();self.Parent=nil end
local changed=signal()
local player={status=nil,GetAttribute=function(self)return self.status end,GetAttributeChangedSignal=function()return changed end}
local picked,covers,clears={}, {}, 0
local View={Create=function(target,_remote,_cover,back)
    assert(target==gui and back==false)
    return {SetVisible=function(visible)table.insert(picked,visible)end}
end}
local task={spawn=function(fn)fn()end,wait=function()end}
local rootReady=false
local RunService={RenderStepped={Wait=function()rootReady=true end}}
local Camera={ClearCreationView=function()clears+=1;return rootReady end}
local module=(function()
`+tail+`
end)()
module.StartStandalone(gui,player,playerGui,function()end,function(opaque)table.insert(covers,opaque)end)
assert(#picked==0 and gui.Parent and playerGui.blocked)
player.status="plot_selection";changed.Fire();changed.Fire()
assert(#picked==1 and picked[1] and playerGui.blocked)
player.status="world";changed.Fire()
assert(#picked==2 and not picked[2] and #covers==2 and covers[1] and not covers[2])
assert(clears==2 and gui.Parent==nil and not playerGui.blocked)
return true
`;
  assert.deepEqual(await vm.loadstring(client,'independent-start-plot-client',true)(),[true]);
  const copy = JSON.parse(read('assets/manifests/game-localization.json')).groups.creation;
  const localeRows = ['ru-ru','en-us','de-de'].map(locale=>
    '['+JSON.stringify(locale)+']={'+['plot_number','plot_claim','plot_back'].map(id=>{
      const key='creation.'+id;
      return '['+JSON.stringify(key)+']='+JSON.stringify(copy[key].translations[locale]);
    }).join(',')+'}').join(',');
  const pickerClient = [
    String.raw`
local function signal()
    local callback
    return {Connect=function(_,f)callback=f;return {Disconnect=function()callback=nil end}end,
        Once=function(_,f)callback=f end,Fire=function()if callback then callback() end end}
end
local v={new=function(a,b)return {X=a,Y=b}end}
local Vector2, UDim, UDim2=v,v,{}
function UDim2.new(sx,ox,sy,oy) return {X={Scale=sx,Offset=ox},Y={Scale=sy,Offset=oy}} end
function UDim2.fromOffset(x,y) return UDim2.new(0,x,0,y) end
local Color3={fromRGB=function(r,g,b) return string.format("%d/%d/%d",r,g,b) end}
local Enum={Font={GothamMedium="GothamMedium",GothamBold="GothamBold"},ApplyStrokeMode={Border="Border"}}
local objects, byClass={},{}
local Instance={new=function(class)
    local o={Activated=signal(),IsA=function(_,value)return class==value end,SetAttribute=function()end}
    byClass[class]=o
    return setmetatable(o,{__newindex=function(self,key,value)
        if key=="Name" then objects[value]=self end
        rawset(self,key,value)
    end})
end}
local sourceSlug="house_level2_01"
local source={IsA=function(_,value)return value=="Model" end,GetAttribute=function(_,name)
    return if name=="Game1PlotIndex" then 40 elseif name=="Game1RealEstateSlug" then sourceSlug else nil
end}
local playerGui={FindFirstChild=function(_,name)assert(name=="Game1ArrivalHousePreview");return source end}
local gui={Parent=playerGui,Destroying=signal()}
local function node(n)return {Name=n,WaitForChild=function(_,k)return node(k)end,FindFirstChild=function()return nil end}end
local script={Parent=node("Character")};script.Parent.Parent=node("Client")
local function typeof(value)return if type(value)=="table" then value.kind else type(value) end
local anyKind,frame={kind="Vector3"},{kind="CFrame"}
local folder=node("40")
folder.FindFirstChild=function(_,name) if name=="Houses" then return {} end end
local plotRoot={FindFirstChild=function(_,name)assert(name=="40");return folder end}
local workspace={FindFirstChild=function(_,name)assert(name=="Plots");return plotRoot end}
local game={GetService=function(_,n)return if n=="Workspace" then workspace else node(n) end}
local clock=0
local os={clock=function()return clock end}
local task={spawn=function(fn)fn()end,wait=function(s)clock+=s or .01 end}
local covers={}
local expectedDebug="house_level1_01"
local notice=false
local requests={}
local language="en-us"
local localized=false
local localeText={`+localeRows+String.raw`}
local cameraCalls, shown=0,{}
local cache={
    CameraController={ShowPlotView=function(f,s) assert(f==frame and s==anyKind);cameraCalls+=1;return true end},
    PlotVolumeContract={Volume=function(f) if f then return {} end end},
    PlotHousePreview={Create=function()return {Clear=function()end,Show=function(_,preview)
        table.insert(shown,preview and preview:GetAttribute("Game1RealEstateSlug") or "no house")
    end}end},
    CharacterCreationRequest={Invoke=function(_,isCurrent,_,action,index)
        assert(isCurrent());table.insert(requests,action)
        if action=="list" then return true,{ok=true,plots={40},preferredPlot=40,debugHouseUnavailable=notice} end
        assert(index==40)
        if action=="view" then return true,{ok=true,frame=frame,size=anyKind,hasHouse=expectedDebug~=nil,debugHouseSlug=expectedDebug} end
        assert(action=="claim");return true,{ok=true}
    end},
    LanguageState={Changed=signal(),Current=function()return language end,Translate=function(key,params)
        local text=if localized then localeText[language][key] or key else key
        return if params then (text:gsub("{number}",params.number)) else text
    end},
}
local function require(ref)return assert(cache[ref.Name],ref.Name)end
local function picker()
`,
    code.PlotSelectionView,
    String.raw`
end
local view=picker().Create(gui,function(n)assert(n=="CharacterArrivalPlot");return {} end,function(v)table.insert(covers,v)end,false)
view.SetVisible(true)
assert(cameraCalls==0 and #shown==0 and #requests==2 and objects.ClaimPlot.Text=="creation.retry")
assert(objects.PlotStatus.Text=="creation.plot_failed") -- wrong L2 from replication cannot replace selected L1
sourceSlug="house_level1_01"
objects.ClaimPlot.Activated:Fire()
assert(cameraCalls==1 and shown[1]=="house_level1_01" and requests[3]=="list" and requests[4]=="view")
assert(objects.ClaimPlot.Text=="creation.plot_claim")
objects.ClaimPlot.Activated:Fire()
assert(requests[5]=="claim" and covers[#covers]==true)
assert(not objects.ClaimPlot.Interactable and byClass.UIStroke.Transparency==.55)
expectedDebug,notice=nil,true
view.SetVisible(false);view.SetVisible(true)
assert(cameraCalls==2 and shown[2]=="no house" and objects.PlotStatus.Text=="Test house unavailable. Showing standard plots.")
assert(objects.ClaimPlot.Text=="creation.plot_claim")
assert(not objects.BackToCharacters and objects.ArrivalPlotPicker.Size.Y.Offset==124)
local backPicker=picker().Create(gui,function(n)assert(n=="CharacterArrivalPlot");return {} end,function()end,true)
backPicker.SetVisible(true)
local panel=objects.ArrivalPlotPicker
assert(panel.Size.X.Scale==1 and panel.Size.X.Offset==-28 and panel.Size.Y.Offset==162)
assert(byClass.UISizeConstraint.MaxSize.X==490 and byClass.UIStroke.Parent==objects.ClaimPlot)
assert(byClass.UIStroke.Color=="215/179/115" and byClass.UIStroke.Transparency==0 and objects.ClaimPlot.BackgroundColor3=="17/24/30")
for _,id in ipairs({"PlotTitle","PlotStatus","PreviousPlot","NextPlot","ClaimPlot","BackToCharacters"}) do
    local object=assert(objects[id])
    assert(object.Font=="GothamBold" and object.TextColor3=="215/179/115" and object.TextWrapped)
end
assert(not objects.PreviousPlot.Interactable and objects.PreviousPlot.BackgroundTransparency==.55)
assert(not objects.NextPlot.Interactable and objects.NextPlot.BackgroundTransparency==.55)
for _,width in ipairs({320,1280}) do
    local current=math.min(width*panel.Size.X.Scale+panel.Size.X.Offset,490)
    local previous,nextButton=objects.PreviousPlot,objects.NextPlot
    local claim,backButton=objects.ClaimPlot,objects.BackToCharacters
    local right=function(o) return (o.Position.X.Scale+o.Size.X.Scale)*current+o.Position.X.Offset+o.Size.X.Offset end
    local left=function(o) return o.Position.X.Scale*current+o.Position.X.Offset end
    assert(right(previous)<left(claim) and right(claim)<left(nextButton))
    assert(claim.Size.X.Scale*current+claim.Size.X.Offset>=154 and claim.Size.Y.Offset==44 and right(backButton)<current)
end
localized=true
for _,locale in ipairs({"ru-ru","en-us","de-de"}) do
    language=locale
    cache.LanguageState.Changed.Fire()
    assert(objects.PlotTitle.Text==(localeText[locale]["creation.plot_number"]:gsub("{number}","40")))
    assert(objects.ClaimPlot.Text==localeText[locale]["creation.plot_claim"])
    assert(objects.BackToCharacters.Text==localeText[locale]["creation.plot_back"])
end
return true
`
  ].join('\n');
  try { assert.deepEqual(await vm.loadstring(pickerClient,'actual-plot-picker',true)(),[true]); }
  catch(e){const line=Number(String(e).match(/:(\d+):/)?.[1]);if(line) console.error(pickerClient.split('\n').slice(line-2,line+1));throw e;}
  console.log('PASS: actual picker waits for matching house and then claims; wrong replicated preview is ignored; fallback visibly labeled.');
  const projections=[process.env.GAME1_START_PLOT_OPTIONS_REGISTRY,process.env.GAME1_START_PLOT_OPTIONS_REGISTRY_SECOND].filter(Boolean);
  for(const projection of projections) {
    const registrySrc=readFileSync(projection,'utf8');
    const serial=read('src/server/world/SettlementBindings.luau').match(/\[=\[(.*?)\]=\]/s)[1];
    const bindings=JSON.parse(serial);
    const starter=read('src/server/world/StarterPlotRegistry.luau');
    const house=registrySrc.match(/debugHouseSlug\s*=\s*"([^"]+)"/)?.[1]??'house_level2_01';
    const preferred=Number(registrySrc.match(/debugPlotIndex\s*=\s*(\d+)/)?.[1]);
    const starterIndices=Array.from(starter.matchAll(/\[(\d+)\] = true/g),m=>Number(m[1]));
    const allIndices=Object.keys(bindings).map(Number);
    const expected=allIndices.filter(i=>starterIndices.includes(i)&&bindings[i][house]);
    assert.ok(expected.includes(preferred),'the actual projection prefers a bound starter plot');
    const exact=bootstrap+Object.entries(code).slice(0,3).map(([m,s])=>'\nmodules.'+m+'=function()\n'+s+'\nend\n').join('')+
      '\ncache.GameOptionsRegistry=(function()\n'+registrySrc+'\nend)()\n'+[
      'local opts=require("GameOptions")',
      'local settings=opts.StartPlotSettings()',
      'local house,preferred='+JSON.stringify(house)+','+preferred,
      'assert(not opts.CharacterCreationSettings().enabled and settings.selectionEnabled and settings.debugEnabled and settings.debugPlotIndex==preferred and settings.debugHouseSlug==house)',
      'cache.StarterPlotRegistry={'+starterIndices.map(i=>'['+i+']=true').join(',')+'}',
      'local bound={'+allIndices.filter(i=>bindings[i][house]).map(i=>'['+i+']=true').join(',')+'}',
      'for _,i in ipairs({'+allIndices.join(',')+'}) do local plot=lookup({});plot.volume={CFrame="published #"..i,Size="volume"};workspacePlots[string.format("%02d",i)]=plot end',
      'cache.ProceduralSettlement.CanPlace=function(n,slug)return bound[n]==true and slug==house end',
      'local player=makePlayer();player.FindFirstChildOfClass=function()return {}end',
      'local g=require("Gateway").new(false,function()return true end,function(p)',
      '    p.spawned=true;p.Character={};return p.Character',
      'end,function()error("guest cannot validate saved appearance")end,profile,function()end,settings)',
      'local loader=Instance.new;local remotes={}',
      'Instance.new=function(name)return setmetatable(loader(name),{__newindex=function(obj,k,v)',
      '    rawset(obj,k,v); if k=="Name" then remotes[v]=obj end',
      'end}) end',
      'studio=true;g:Bind({FindFirstChild=function()return nil end});g:Join(player)',
      'assert(not player.spawned and player:GetAttribute("CharacterCreationStatus")=="plot_selection")',
      'local list=invoke(remotes,"CharacterArrivalPlot",player,"list")',
      'assert(list.preferredPlot==preferred and #list.plots=='+expected.length+' and not player.spawned)',
      'for _,i in ipairs(list.plots) do assert(cache.StarterPlotRegistry[i] and bound[i]) end',
      'local view=invoke(remotes,"CharacterArrivalPlot",player,"view",preferred)',
      'assert(view.ok and view.hasHouse and view.debugHouseSlug==house and view.frame=="published #"..preferred)',
      'assert(not player.spawned and player:GetAttribute("Game1OwnedPlotIndex")==nil)',
      'assert(invoke(remotes,"CharacterArrivalPlot",player,"claim",preferred).ok)',
      'assert(player.spawned and player.profileOps==0 and player:GetAttribute("Game1OwnedPlotIndex")==preferred and placed[preferred]==house)',
      'return true'
    ].join('\n');
    assert.deepEqual(await vm.loadstring(exact,'actual-options-projection',true)(),[true]);
    console.log('PASS: exact Options API projection selects '+house+' in real starter/bind #'+preferred+'; preview and committed house agree.');
  }
  console.log('PASS: independent roster/plot, guest camera and input lifecycle, legacy default, Studio preferred/house, published ownership, occupied plot, rollback, replay and saved spawn.');
} finally {vm.destroy();}
