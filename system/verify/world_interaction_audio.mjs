// Real world audio modules and policy, ad-hoc objects for deterministic stream/state cases.
import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {join} from 'node:path';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const paths={
 Grid:'src/shared/world/SpatialEnvelopeGrid.luau',
 Cues:'src/shared/audio/WorldInteractionCues.luau',
 Events:'src/server/audio/WorldInteractionEvents.luau',
 Loops:'src/client/audio/WorldInteractionLoops.luau',
 Torches:'src/server/world/TorchAudioSourceService.luau',
 Controller:'src/client/audio/WorldInteractionSoundController.luau',
 Actions:'src/server/world/HouseDoorActions.luau',
 Padlock:'src/server/world/HousePadlockService.luau',
};
const read=p=>{
 const base=process.env.GAME1_WORLD_AUDIO_BASE;
 const local=base?join(base,p):new URL('../../'+p,import.meta.url);
 const staging=process.env.GAME1_WORLD_AUDIO_STAGE;
 const staged=staging&&join(staging,p);
 return readFileSync(staged&&existsSync(staged)?staged:local,'utf8');
};
const extract=(body,start,end)=>{
 const a=body.indexOf(start),b=body.indexOf(end,a+start.length);
 assert(a>=0&&b>a, 'missing '+start);
 return body.slice(a,b);
};
const house=read('src/server/world/HouseSocketService.luau');
const fire=read('src/server/world/HouseFireplaceService.luau');
const pool=read('src/client/audio/SpatialSoundPool.luau');
assert.ok(house.includes('WorldAudio.Start(folder)'));
assert.match(pool,/point and channel=="Objects" and not sound\.IsLoaded then\s+--[^\n]*\n\s+--[^\n]*\n\s+voice\.pendingLoad=now\+WORLD_ACTION_LOAD_WINDOW/);
assert.match(pool,/elseif point and not sound\.IsLoaded then\s+voice\.pendingImpact=now\+IMPACT_LOAD_WINDOW/);
assert.ok(read('src/client/init.client.luau').includes('WaitForChild("WorldInteractionSoundController")).Start()'));
const ids=['door_open','door_close','shutter_open','shutter_close','chest_open','chest_close','lock','unlock','fire_ignite','fire_extinguish','pot_place','pot_remove','cook_start','cook_ready','meal_collect','fire_crackle_loop','cook_boil_loop'];
const data={
 interactions:Object.fromEntries(ids.map(s=>[s,'interaction|'+s])),
 cues:Object.fromEntries(ids.map((s,i)=>['interaction|'+s,{event:s,group:':'+s+':hit',variants:[{assetId:String(1000+i),key:s,volume:.5,distance:32,pitch:0,duration:1}]}])),
};
const artifact=process.env.GAME1_WORLD_AUDIO_PROJECTION;
const author=artifact&&JSON.parse(readFileSync(artifact,'utf8').match(/\[=\[(.*?)\]=\]/s)[1]);
if(author){
 assert.deepEqual(Object.keys(author.interactions??{}).sort(),ids.toSorted());
 for(const key of ids) assert.equal(author.cues[author.interactions[key]]?.event,key);
}
const lua=d=>{
 if(Array.isArray(d)) return '{'+d.map(lua).join(',')+'}';
 if(d&&typeof d==='object')return '{'+Object.entries(d).map(([k,v])=>'['+JSON.stringify(k)+']='+lua(v)).join(',')+'}';
 return JSON.stringify(d);
};
const modules=Object.entries(paths).map(([name,p])=>"local function "+name+"Source()\n"+read(p)+"\nend").join('\n');
const houseSection=extract(house,'local function handleInteraction','local function clear(house');
const windmill=extract(read('src/server/world/WindmillDoorService.luau'),'    local function interact(player','    entry.interact = interact');
// Keep real cooking authorization, transaction and lifecycle. Only engine
// particles and light/steam rendering are replaced by test doubles.
const fireVisual=extract(fire,'local function ensureFireVisual','local function notify');
const runtimeModules=[
 ['RecipeBookSource','src/server/world/FireplaceRecipeBook.luau'],
 ['CookQueueSource','src/server/world/FireplaceCookQueue.luau'],
 ['StackInventorySource','src/server/inventory/ItemStackInventory.luau'],
 ['FireAccessSource','src/server/world/FireplaceCookingAccess.luau'],
 ['FireplaceSource',null],
].map(([name,p])=>"local function "+name+(p?"()":"(os)")+"\n"+(p?read(p):fire.replace(fireVisual,
 "local function ensureFireVisual()end\nlocal function ensureSteam()end\n"))+"\nend").join('\n');
const vm=await LuauState.createAsync();
try{
 const source=[
"local Data="+lua(author||data),
'local expected='+lua(ids),
'local Empty={interactions={}, cues={}}',
`local function signal()
 local rows={}
 local s={}
 function s:Connect(cb) rows[cb]=true;return {Disconnect=function()rows[cb]=nil end}end
 function s:Fire(...)for cb in pairs(table.clone(rows))do cb(...)end end
 return s
end
local vmt={}
local function v(x,y,z) return setmetatable({X=x,Y=y,Z=z,Magnitude=math.sqrt(x*x+y*y+z*z)},vmt) end
vmt.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
local builtin=typeof
local function typeof(x)
 if getmetatable(x)==vmt then return "Vector3" end
 if type(x)=="table" and x.__instance then return "Instance" end
 return builtin(x)
end
local pending,timers,cancelled={},{},{}
local task={
 defer=function(cb)table.insert(pending,cb)end, spawn=function(cb)cb()end,
 delay=function(_,cb)table.insert(timers,cb);return cb end,
 cancel=function(cb)cancelled[cb]=true end,
}
local function flush()while #pending>0 do local list=pending;pending={};for _,cb in ipairs(list)do cb()end end end
local function mount(class, parent)
 local props={Parent=parent,ClassName=class}
 local o={__instance=true,AncestryChanged=signal(),OnClientEvent=signal(),children={},attrs={},changed={}}
 function o:IsA(k)return class==k or (class=="Bone" and k=="Attachment") end
 function o:FindFirstChild(name) for _,n in ipairs(self.children) do if n.Name==name then return n end end end
 function o:WaitForChild(name) return self:FindFirstChild(name) or setmetatable({},{__index=function(_,k)
    return if k=="moduleName" then name elseif k=="WaitForChild" then self.WaitForChild elseif k=="FindFirstChild" then self.FindFirstChild elseif k=="children" then {} else nil
 end}) end
 function o:IsDescendantOf(root)
  local p=self.Parent
  while p do if p==root then return true end;p=p.Parent end
  return false
 end
 function o:FindFirstAncestorWhichIsA(kind)
  local p=self.Parent;while p do if p:IsA(kind) then return p end;p=p.Parent end
 end
 function o:GetPropertyChangedSignal(k)
  if not self.changed[k] then self.changed[k]=signal() end
  return self.changed[k]
 end
 function o:GetAttributeChangedSignal(k)return self:GetPropertyChangedSignal("attr_"..k)end
 function o:SetAttribute(k,val)self.attrs[k]=val;self:GetAttributeChangedSignal(k):Fire()end
 function o:GetAttribute(k)return self.attrs[k]end
 function o:FireClient(player, ...) if player.localClient then self.OnClientEvent:Fire(...) end;table.insert(player.received,{...}) end
 function o:Destroy() self.Parent=nil end
 return setmetatable(o,{__index=props,__newindex=function(_,k,v)
  if k=="Parent" then
   if props.Parent then local i=table.find(props.Parent.children,o);if i then table.remove(props.Parent.children,i) end end
   props.Parent=v;if v then table.insert(v.children,o)end
   o.AncestryChanged:Fire()
  else props[k]=v;o:GetPropertyChangedSignal(k):Fire() end
 end})
end
local Instance={new=mount}
local WS=mount("Workspace")
WS.CurrentCamera=mount("Camera")
WS.CurrentCamera.CFrame={Position=v(0,0,0)}
function WS:GetServerTimeNow() return 100 end
local RS=mount("ReplicatedStorage")
local folder=mount("Folder");folder.Name="Game1Remotes";folder.Parent=RS
local function player(x,yes)
 return {Character={root={Position=v(x,0,0)}},CharacterRemoving=signal(),CharacterAdded=signal(),localClient=yes,received={}}
end
local near=player(0,true)
local distant=player(500,false)
local tied=player(20,false)
local players={near,distant,tied}
local tags,added,removed={},{},{}
local function tagSignal(bank,k) if not bank[k] then bank[k]=signal() end;return bank[k] end
local Collection={
 GetInstanceAddedSignal=function(_,k)return tagSignal(added,k) end, GetInstanceRemovedSignal=function(_,k)return tagSignal(removed,k) end,
 GetTagged=function(_,k)local list={};for q,t in pairs(tags)do if t==k then table.insert(list,q) end end;return list end,
 AddTag=function(_,o,k)if not tags[o] then tags[o]=k;tagSignal(added,k):Fire(o)end end,
 RemoveTag=function(_,o,k)if tags[o]==k then tags[o]=nil;tagSignal(removed,k):Fire(o)end end,
}
local game={GetService=function(_,k)return ({Workspace=WS,Players={LocalPlayer=near},ReplicatedStorage=RS,CollectionService=Collection})[k]end}
local modules,shots,startedLoops,stoppedLoops,warm,live={},{},{},{},{},{}
local script=mount("ModuleScript")
script.Parent=mount("Folder");script.Parent.Parent=mount("Folder")
local function require(ref)local t=modules[ref.Name or ref.moduleName];assert(t,tostring(ref.Name or ref.moduleName));return t end
modules.SoundEngine={
 Priority={Ambient=1,Character=2},
 WarmCues=function(cues) table.insert(warm,#cues) end,
 PlaySpatial=function(position,cue,bus,priority,listener)
  assert(typeof(position)=="Vector3" and bus=="Objects" and priority==2 and listener==WS.CurrentCamera.CFrame.Position)
  table.insert(shots,{cue.event,position.X})
 end,
 StartLoop=function(key,source,cue,bus,priority)
  assert(bus=="Objects" and priority==1 and live[key]==nil)
  table.insert(startedLoops,{key,source,cue.event});live[key]=source
 end,
 StopLoop=function(key)assert(live[key]);live[key]=nil;table.insert(stoppedLoops,key)end,
 LoopState=function(key)return if live[key] then "ready" else nil end,
}
modules.PlayerSpatialIndex={Query=function(position,radius) return players end}
modules.ActorTargetRoot={Get=function(character)return character and character.root end}
modules.HouseKeys={Has=function(p)return p.owns==true end}
`,
modules,
`modules.SpatialEnvelopeGrid=GridSource()
modules.SoundEnvironmentData=Empty
modules.WorldInteractionCues=CuesSource()
local silent=EventsSource()
silent.Start(folder)
assert(not folder:FindFirstChild("WorldInteractionSound"))
ControllerSource().Start()
assert(#warm==0)
modules.SoundEnvironmentData=Data
modules.WorldInteractionCues=CuesSource()
local WorldAudio=EventsSource()
WorldAudio.Start(folder)
local remote=assert(folder:FindFirstChild("WorldInteractionSound"))
assert(remote:IsA("UnreliableRemoteEvent"))
modules.WorldInteractionLoops=LoopsSource()
ControllerSource().Start()
assert(table.find(warm,15) and table.find(warm,2))
local function socketAt(x)
 local carrier=mount("BasePart");carrier.Parent=WS
 local s=mount("Attachment");s.Parent=carrier;s.WorldPosition=v(x,0,0)
 return s
end
local left,right=socketAt(4),socketAt(10)
local function state(s,fuel,cooking)
 s:SetAttribute("Game1FireplaceFuelState",fuel)
 s:SetAttribute("Game1FireplaceCookState",cooking)
end
state(left,"empty","idle");WorldAudio.SetFireSource(left,true);flush()
assert(#startedLoops==0 and #shots==0)
WorldAudio.Emit("unknown",left);WorldAudio.Emit("cook_boil_loop",left)
assert(#near.received==0)
WorldAudio.Emit("door_open",left)
assert(#near.received==1 and #tied.received==1 and #distant.received==0 and shots[1][1]=="door_open")
remote.OnClientEvent:Fire("door_open",v(300,0,0))
remote.OnClientEvent:Fire("door_open",nil)
remote.OnClientEvent:Fire("cook_boil_loop",v(0,0,0))
assert(#shots==1)
state(left,"fire","cooking");flush()
assert(live["world:fire_crackle_loop"]==left and live["world:cook_boil_loop"]==left and #shots==1)
state(right,"fire","cooking");WorldAudio.SetFireSource(right,true);flush()
assert(#startedLoops==2)
WS.CurrentCamera.CFrame={Position=v(6,0,0)};flush()
assert(#startedLoops==2)
WS.CurrentCamera.CFrame={Position=v(10,0,0)};flush()
assert(live["world:fire_crackle_loop"]==right and live["world:cook_boil_loop"]==right and #startedLoops==4)
WorldAudio.SetFireSource(right,false);right.Parent=nil;flush()
assert(live["world:fire_crackle_loop"]==left and #shots==1)
state(left,"embers","ready");flush();assert(not next(live))
state(left,"fire","cooking");flush();assert(next(live))
WS.CurrentCamera.CFrame={Position=v(400,0,0)};flush();assert(not next(live))
WS.CurrentCamera.CFrame={Position=v(0,0,0)};flush();assert(next(live))
near.CharacterRemoving:Fire(near.Character);flush();assert(not next(live))
near.CharacterAdded:Fire(near.Character);flush();assert(next(live) and #shots==1)
WorldAudio.SetFireSource(left,false);flush();assert(not next(live))
local function expect(name) assert(shots[#shots][1]==name, "expected "..name.." got "..shots[#shots][1]) end

`,runtimeModules,
`local testTime=100
function WS:GetServerTimeNow() return testTime end
local inventorySeed = {[near]={[1]=20,[49]=2,[50]=2,[55]=2,[51]=2,[52]=2,[58]=2,[53]=2},[tied]={[1]=8,[53]=1}}
local stageOwner, proximity, mountFail, writable = true, true, false, true
local took, granted, discarded, feedbackEvents, feedbackRecipients = 0,0,0,{},{}
local onMount
local Players={LocalPlayer=near,PlayerRemoving=signal()}
near.Parent,tied.Parent=Players,Players
local baseService=game.GetService
game.GetService=function(self,k) return ({Players=Players,HttpService={}})[k] or baseService(self,k) end
modules.HouseSocketAssetMount={Spawn=function(slug, _, socket)
 if mountFail then return nil end
 local m=mount("Model")
 local anchor=mount("Attachment");anchor.Parent=m
 if onMount then local run=onMount; onMount=nil;run() end
 return m,anchor
end}
modules.WorldInteractionEvents=WorldAudio
modules.BlockFireProfile={}
modules.FireplaceMechanicsConfig={FuelDurationSeconds=10,CampfireDurationSeconds=10,EmbersDurationSeconds=5,
 CookingSecondsOnFire=4,WoodRequired=5}
modules.ItemCatalog={}
local idCatalog,catalogIds={},{}
for id,slug in pairs({[1]="wood",[42]="blueberry",[43]="chicken_roasted",[44]="fried_eggs",[45]="soup",[47]="vegetable_salad",[49]="cabbage",
 [50]="carrot",[51]="chicken_raw",[52]="cucumber",[53]="eggs",[55]="onion",[58]="tomato"}) do
 local item={id=id,kind="material",slug=slug,name=slug,iconKey=slug,maxStack=if id==1 then 9999 else 1}
 idCatalog[slug],catalogIds[id]=item,item
end
function modules.ItemCatalog.GetBySlug(slug) return idCatalog[slug] end
-- Exercise the shipped inventory plan/commit and slot allocator, not a
-- count-only fake. This adapter leaves Roblox network/receipts unmounted.
local bagSize=20
local stack=StackInventorySource().Create({Get=function(id)return catalogIds[id]end},bagSize,nil,{
 IsStack=function(item)return item.kind=="material"end, IsUnique=function()return false end,
})
local function adjust(p, take, give) return stack.Apply({[p]={take=take,give=give}})end
local balances={}
for owner,items in pairs(inventorySeed) do
 assert(adjust(owner,{},items))
 balances[owner]=setmetatable({},{
  __index=function(_,id)return stack.Count(owner,id)end,
  __newindex=function(_,id,target)
   local delta=target-stack.Count(owner,id)
   if delta<0 then assert(adjust(owner,{[id]=-delta},{})) elseif delta>0 then assert(adjust(owner,{},{[id]=delta})) end
  end,
 })
end
modules.ItemInventoryService={
 IsTransactionalAvailable=function()return writable end,
 Count=stack.Count,
 Take=function(p,cost)
  local ok,_,reason=adjust(p,cost,{})
  if ok then took+=1 end
  return ok,reason
 end,
 Grant=function(p,amount)
  local ok,_,reason=adjust(p,{},amount)
  if ok then granted+=1 end
  return ok,reason
 end,
}
modules.CharacterSpatialRoot={Get=function(player)return player.Character and player.Character.root end}
modules.ArrivalPlots={OwnedIndex=function(p)return if p==near and stageOwner then 1 else nil end}
modules.PlotVolumeContract={FolderIndex=function(plot)return if plot then 1 else nil end}
modules.SocketVolumeGeometry={Contains=function()return proximity end}
modules.SocketVolumeBindings={
 Resolve=function(owner,key)return {anchor=owner:FindFirstChild(key)} end,
 Activation=function(row)return {frame=true},{size=true} end,
 Use=function()return proximity end,
 PlotFolder=function(owner)return if owner:GetAttribute("PlotOwned") then {} else nil end,
}
modules.FireplaceRecipeBook=RecipeBookSource()
modules.FireplaceCookingAccess=FireAccessSource()
modules.FireplaceCookQueue=CookQueueSource()
local requestTime=5
local Fireplace=FireplaceSource({clock=function()requestTime+=.2;return requestTime end})
Fireplace.StartCookingRemote(folder)
Fireplace.SetFeedbackRemote({FireClient=function(_, player, message)
 table.insert(feedbackEvents,message)
 if type(message)=="table" then feedbackRecipients[message]=player end
end})
local cookRemote=assert(folder:FindFirstChild("CampfireCookingRequest"))
local function fixture(kind)
 local fireHouse=mount("Model")
 fireHouse.GetPivot=function()return {LookVector=v(0,0,1)}end
 fireHouse.Parent=WS
 if kind=="house" then fireHouse:SetAttribute("PlotOwned",true);fireHouse:SetAttribute("Game1PlotIndex",1)end
 local fireSocket=mount("Attachment")
 fireSocket.Name=if kind=="house" then "fireplace_01_socket" else "fire_socket"
 fireSocket.Parent=fireHouse;fireSocket.WorldPosition=v(3,0,0)
 local potSocket=mount("Attachment")
 potSocket.Name="cooking_pot_01_socket";potSocket.Parent=fireHouse;potSocket.WorldPosition=v(4,0,0)
 local p=mount("ProximityPrompt");p.Name="Game1HouseInteraction";p.Parent=fireSocket
 local f=mount("ProximityPrompt");f.Name="Game1HouseInteractionAlternate";f.Parent=fireSocket
 if kind=="house" then Fireplace.Register(fireHouse,fireSocket) else Fireplace.RegisterCampfire(fireHouse,fireSocket,potSocket) end
 Fireplace.BindPrompts(fireHouse,fireSocket,p,f)
 return fireHouse,fireSocket,p,f,potSocket
end
local house,fireSocket,p,f,potSocket=fixture("campfire")
local function request(player,what,socket,recipe)
 return cookRemote.OnServerInvoke(player,what,socket or fireSocket,recipe)
end
local function fireAction(firehouse,player,key,expectedSounds)
 local n=#shots; Fireplace.Interact(firehouse,player,key)
 for _,event in ipairs(expectedSounds or {})do n+=1;assert(shots[n] and shots[n][1]==event, event)end
 assert(#shots==n,"unexpected shot during "..key)
end
assert(p.Enabled and p:GetAttribute("Game1MobileInteractionIcon")==idCatalog.wood.iconKey and not f.Enabled)
assert(request(near,"inspect",{},nil).error=="invalid_source")
assert(request(near,"cook",fireSocket,"soup").error=="not_ready")
fireAction(house,near,"F")
writable=false
fireAction(house,near,"E");assert(took==0)
writable=true
balances[near][1]=4;fireAction(house,near,"E");assert(took==0)
balances[near][1]=20;fireAction(house,near,"E",{"fire_ignite"});assert(took==1 and balances[near][1]==15)
local mature=timers[#timers]
assert(p.Enabled and p:GetAttribute("Game1WorldInteractionAction")=="cook_menu"
 and p:GetAttribute("Game1MobileInteractionIcon")=="Cooking" and not f.Enabled)
local beforeShots=#shots
local inspected=request(near,"inspect",fireSocket)
assert(inspected.ok and inspected.state=="ready" and inspected.canCook and inspected.queue.totalSeconds==0
 and #inspected.recipes==4 and took==1 and #shots==beforeShots)
assert(inspected.recipes[1].result.itemId==43 and inspected.recipes[1].ingredients[1].itemId==51)
assert(inspected.recipes[2].result.itemId==47 and #inspected.recipes[2].ingredients==2)
assert(inspected.recipes[3].result.itemId==45 and #inspected.recipes[3].ingredients==3)
assert(inspected.recipes[4].result.itemId==44 and inspected.recipes[4].ingredients[1].owned==2)
fireAction(house,near,"E");fireAction(house,near,"F");assert(took==1)
assert(request(near,"cook",fireSocket,"potato").error=="invalid_recipe")
assert(request(tied,"cook",fireSocket,"fried_eggs").error=="not_ready" and took==1)
proximity=false
assert(request(near,"inspect",fireSocket).error=="out_of_range")
proximity=true
local function tryCook(recipe)
 return request(near,"cook",fireSocket,recipe)
end
balances[near][50]=0
assert(tryCook("soup").error=="insufficient_ingredients" and took==1)
balances[near][50]=2
mountFail=true;assert(tryCook("soup").error=="temporarily_unavailable" and took==1);mountFail=false
onMount=function()proximity=false end
assert(tryCook("soup").error=="out_of_range" and took==1);proximity=true
onMount=function() assert(tryCook("soup").error=="busy" and took==1) end
local first=tryCook("soup")
assert(first.ok and first.canCook and first.queue.activeId=="soup" and took==2 and #shots==beforeShots+2)
assert(first.queue.byRecipe.soup.total==1 and first.queue.byRecipe.soup.ready==0 and first.queue.activeEndsAt==104)
assert(shots[#shots-1][1]=="pot_place" and shots[#shots-1][2]==4 and shots[#shots][1]=="cook_start")
local staleSoup=timers[#timers]
local second=tryCook("soup")
assert(second.ok and took==3 and second.queue.byRecipe.soup.total==2 and second.queue.totalSeconds==8
 and second.queue.activeEndsAt==104 and #shots==beforeShots+2)
assert(tryCook("soup").error=="insufficient_ingredients" and took==3)
assert(p.Enabled and p:GetAttribute("Game1WorldInteractionAction")=="cook_menu" and not f.Enabled)
assert(fireSocket:GetAttribute("Game1FireplaceQueueActive")==true and fireSocket:GetAttribute("Game1FireplaceQueueTotalSeconds")==8)
assert(request(tied,"inspect",fireSocket).error=="busy" and (request(tied,"collect",fireSocket,"soup")).error=="busy")
testTime=101
assert(tryCook("fried_eggs").ok and took==4)
local changed=request(near,"prioritize",fireSocket,"fried_eggs")
assert(changed.ok and changed.queue.activeId=="fried_eggs" and changed.queue.activeEndsAt==105)
assert(changed.queue.byRecipe.soup.remainingSeconds==3 and changed.queue.byRecipe.soup.activeEndsAt==nil)
assert(changed.queue.totalRemainingSeconds==11 and changed.queue.totalSeconds==12)
local eggTimer=timers[#timers]
assert(cancelled[staleSoup] and not cancelled[eggTimer])
testTime=104
local n=#shots;staleSoup();assert(#shots==n,"stale replaced timer must be harmless")
testTime=105
local feedbackBefore=#feedbackEvents
eggTimer();assert(shots[#shots-1][1]=="cook_ready" and shots[#shots][1]=="cook_start")
local readyFeedback=feedbackEvents[#feedbackEvents]
assert(#feedbackEvents==feedbackBefore+1 and readyFeedback.kind=="meal_ready" and readyFeedback.itemId==44 and readyFeedback.text==nil)
local current=request(near,"inspect",fireSocket)
assert(current.queue.activeId=="soup" and current.queue.activeEndsAt==108 and current.queue.byRecipe.fried_eggs.ready==1)
assert(current.queue.byRecipe.soup.remainingSeconds==3)
local soupTimer=timers[#timers]

-- A genuinely packed inventory must not consume the ready result.
local freeSlots=bagSize-#stack.Snapshot(near)
assert(freeSlots>0 and adjust(near,{},{[42]=freeSlots}))
testTime=106
local busyGrant=request(near,"collect",fireSocket,"fried_eggs")
assert(not busyGrant.ok and busyGrant.error=="inventory_full" and granted==0 and busyGrant.queue.byRecipe.fried_eggs.ready==1)
assert(adjust(near,{[42]=freeSlots},{}))
local egg=request(near,"collect",fireSocket,"fried_eggs")
assert(egg.ok and granted==1 and balances[near][44]==1 and egg.queue.activeId=="soup"
 and fireSocket:GetAttribute("Game1FireplacePotPresent"))
expect("meal_collect")
assert(request(near,"collect",fireSocket,"fried_eggs").error=="not_ready" and granted==1)
assert(tryCook("chicken_roasted").ok and took==5)
testTime=108
soupTimer()
local afterSoup1=request(near,"inspect",fireSocket)
assert(afterSoup1.queue.activeId=="soup" and afterSoup1.queue.activeEndsAt==112 and afterSoup1.queue.byRecipe.soup.ready==1)
local secondSoupTimer=timers[#timers]
testTime=110
mature();expect("fire_extinguish")
local cold=request(near,"inspect",fireSocket)
assert(cold.ok and not cold.canCook and cold.queue.activeId=="soup" and cold.queue.byRecipe.soup.remainingSeconds==2)
assert(p.Enabled and p:GetAttribute("Game1MobileInteractionIcon")==idCatalog.wood.iconKey
 and p:GetAttribute("Game1WorldInteractionAction")==nil and not f.Enabled)
assert(request(near,"prioritize",fireSocket,"chicken_roasted").error=="not_ready")
assert(tryCook("fried_eggs").error=="not_ready" and took==5)
fireAction(house,near,"F")
assert(granted==1 and cold.queue.byRecipe.soup.ready==1)
testTime=112
secondSoupTimer();expect("cook_ready")
local frozen=request(near,"inspect",fireSocket)
assert(frozen.queue.activeId==nil and frozen.queue.byRecipe.soup.ready==2
 and frozen.queue.byRecipe.chicken_roasted.ready==0 and frozen.queue.totalRemainingSeconds==4)
assert(fireSocket:GetAttribute("Game1FireplaceQueueRemainingSeconds")==4
 and fireSocket:GetAttribute("Game1FireplaceQueueActive")==false
 and fireSocket:GetAttribute("Game1FireplacePotPresent"))
local nearFree=bagSize-#stack.Snapshot(near)
assert(nearFree>1 and adjust(near,{},{[42]=nearFree-1}))
local shotCount=#shots
local fullBatch=request(near,"collect",fireSocket,"soup")
assert(not fullBatch.ok and fullBatch.error=="inventory_full" and fullBatch.queue.byRecipe.soup.ready==2
 and stack.Count(near,45)==0 and granted==1 and #shots==shotCount)
assert(adjust(near,{[42]=1},{}))
local allSoup=request(near,"collect",fireSocket,"soup")
assert(allSoup.ok and granted==2 and stack.Count(near,45)==2 and allSoup.queue.byRecipe.soup==nil
 and #shots==shotCount+1 and shots[#shots][1]=="meal_collect")
assert(adjust(near,{[42]=nearFree-2},{}))
testTime=113
fireAction(house,near,"E",{"fire_ignite","cook_start"})
assert(took==6 and balances[near][1]==10)
local resumed=request(near,"inspect",fireSocket)
assert(resumed.queue.activeId=="chicken_roasted" and resumed.queue.activeEndsAt==117 and resumed.queue.byRecipe.soup==nil)
local roastTimer=timers[#timers]
assert(fireSocket:GetAttribute("Game1FireplacePotPresent"),"must keep pot until all work and ready plates are gone")
testTime=117;roastTimer();expect("cook_ready")
assert(request(tied,"collect",fireSocket,"chicken_roasted").error=="busy" and granted==2)
local served=request(near,"collect",fireSocket,"chicken_roasted")
assert(served.ok and granted==3 and balances[near][43]==1 and served.queue.totalSeconds==0 and next(served.queue.byRecipe)==nil)
assert(fireSocket:GetAttribute("Game1FireplacePotPresent")==false)
assert(request(near,"collect",fireSocket,"chicken_roasted").ok==false and granted==3)
local checkpoint=#shots;roastTimer();mature();assert(#shots==checkpoint)
Fireplace.Unregister(house);assert(request(near,"inspect",fireSocket).error=="invalid_source")

-- Real house expiry goes to embers. It may finish the one in progress but
-- neither starts the next nor accepts a priority change until 5 wood resume it.
testTime=130
local hearth,hearthSocket,hp,hf=fixture("house")
fireAction(hearth,tied,"E");assert(took==6)
fireAction(hearth,near,"E",{"fire_ignite"});assert(took==7)
assert(request(tied,"inspect",hearthSocket).error=="not_owner")
local embers=timers[#timers]
testTime=138
assert(request(near,"inspect",hearthSocket).ok)
assert(request(near,"cook",hearthSocket,"fried_eggs").ok and took==8)
local emberCook=timers[#timers]
assert(request(near,"cook",hearthSocket,"chicken_roasted").ok and took==9)
testTime=140
embers();expect("fire_extinguish")
assert(hp.Enabled and hp:GetAttribute("Game1MobileInteractionIcon")==idCatalog.wood.iconKey
 and hp:GetAttribute("Game1WorldInteractionAction")==nil and not hf.Enabled)
local ash=timers[#timers]
assert(request(near,"prioritize",hearthSocket,"chicken_roasted").error=="not_ready")
testTime=142;emberCook();expect("cook_ready")
local paused=request(near,"inspect",hearthSocket)
assert(paused.queue.activeId==nil and paused.queue.totalRemainingSeconds==4 and paused.queue.byRecipe.fried_eggs.ready==1
 and not paused.canCook)
testTime=143
fireAction(hearth,near,"E",{"fire_ignite","cook_start"})
assert(took==10 and hearthSocket:GetAttribute("Game1FireplaceFuelState")=="firewood")
local after=#shots;embers();ash();assert(#shots==after,"old fuel callbacks must not extinguish replacement fuel")
assert(request(near,"collect",hearthSocket,"fried_eggs").ok and granted==4)
assert(hearthSocket:GetAttribute("Game1FireplacePotPresent"))
local activeTimer=timers[#timers]
Players.PlayerRemoving:Fire(near)
assert(cancelled[activeTimer] and hearthSocket:GetAttribute("Game1FireplacePotPresent")==false)
after=#shots;activeTimer();assert(#shots==after)

-- No tuning cap truncates a recipe batch.
local ownedQueue=modules.FireplaceCookQueue.New()
for _=1,32 do modules.FireplaceCookQueue.Add(ownedQueue,"soup",4) end
local unlimited=modules.FireplaceCookQueue.Snapshot(ownedQueue,0)
assert(unlimited.byRecipe.soup.total==32 and unlimited.totalSeconds==128)

-- Fuel panel uses actual stock with arbitrary additions, respects public
-- contributions and exposes only aggregate work, never another owner's recipes.
testTime=160
local source,fuelSocket=fixture("campfire")
local cfg=modules.FireplaceMechanicsConfig
local oldDuration = cfg.CampfireDurationSeconds
cfg.CampfireDurationSeconds=13
balances[near][1]=30
balances[tied][1]=10
local readCold=request(near,"inspect_fuel",fuelSocket)
assert(readCold.ok and readCold.fuel.available==30 and readCold.fuel.remainingSeconds==0
 and readCold.fuel.secondsPerWood==13/5 and readCold.fuel.recommended==0 and not readCold.fuel.burning)
assert(request(near,"add_fuel",fuelSocket,0).error=="invalid_quantity")
assert(request(near,"add_fuel",fuelSocket,1.5).error=="invalid_quantity")
assert(request(near,"add_fuel",fuelSocket,"999").error=="invalid_quantity")
assert(request(near,"add_fuel",fuelSocket,31).error=="insufficient_fuel")
assert(request(near,"add_fuel",fuelSocket,math.huge).error=="invalid_quantity")
assert(request(near,"add_fuel",{},1).error=="invalid_source")
proximity=false
assert(request(near,"add_fuel",fuelSocket,1).error=="out_of_range" and balances[near][1]==30)
proximity=true

fireAction(source,near,"E",{"fire_ignite"})
assert(balances[near][1]==25 and fuelSocket:GetAttribute("Game1FireplaceFuelEndsAt")==173
 and fuelSocket:GetAttribute("Game1FireplaceFuelDuration")==13)
local firstFuelTimer=timers[#timers]
testTime=163
local hotAdd=request(near,"add_fuel",fuelSocket,3)
assert(hotAdd.ok and hotAdd.fuel.available==22 and math.abs(hotAdd.fuel.remainingSeconds-17.8)<1e-8)
assert(math.abs(fuelSocket:GetAttribute("Game1FireplaceFuelEndsAt")-180.8)<1e-8 and cancelled[firstFuelTimer])
local extendedTimer=timers[#timers]
testTime=173; local n=#shots; firstFuelTimer(); assert(#shots==n)
assert(request(tied,"inspect_fuel",fuelSocket).fuel.available==10)
balances[tied][1]=12 -- It changed since inspect; the server must settle latest actual stock.
local all=request(tied,"add_fuel",fuelSocket,"all")
assert(all.ok and all.fuel.available==0 and math.abs(all.fuel.remainingSeconds-(7.8+12*13/5))<1e-8
 and cancelled[extendedTimer])
assert(all.recipes==nil and all.queue==nil and all.fuel.byRecipe==nil and #shots==n)
assert(request(tied,"add_fuel",fuelSocket,"all").error=="insufficient_fuel" and #shots==n)
local allTimer=timers[#timers]
local shortStock=request(near,"inspect_fuel",fuelSocket)
assert(shortStock.fuel.available==22 and shortStock.fuel.burning)
Fireplace.Unregister(source)
assert(cancelled[allTimer])
n=#shots;allTimer();assert(#shots==n)
cfg.CampfireDurationSeconds=oldDuration

-- One positive quantity can light a previously cold fire. The recommended
-- ceil comes from actual pending queue minus only active flame, not embers.
testTime=220
local public,publicSocket=fixture("campfire")
balances[near][53]=2
local initial=request(near,"add_fuel",publicSocket,1)
assert(initial.ok and initial.fuel.burning and initial.fuel.remainingSeconds==2)
expect("fire_ignite")
local publicExpiry=timers[#timers]
assert(request(near,"inspect",publicSocket).ok)
assert(request(near,"cook",publicSocket,"fried_eggs").ok)
local actualCook=timers[#timers]
assert(request(near,"cook",publicSocket,"fried_eggs").ok)
balances[tied][1]=10
local recForGuest=request(tied,"inspect_fuel",publicSocket)
assert(recForGuest.ok and recForGuest.fuel.queueRemainingSeconds==8 and recForGuest.fuel.available==10
 and recForGuest.fuel.recommended==3 and recForGuest.recipes==nil)
testTime=222
publicExpiry();expect("fire_extinguish")
balances[tied][1]=2
local recCold=request(tied,"inspect_fuel",publicSocket)
assert(recCold.ok and recCold.fuel.remainingSeconds==0 and not recCold.fuel.burning
 and recCold.fuel.queueRemainingSeconds==6 and recCold.fuel.recommended==2)
testTime=224;actualCook();expect("cook_ready")
assert(not request(near,"inspect",publicSocket).canCook)
local supply=request(tied,"add_fuel",publicSocket,"all")
assert(supply.ok and supply.fuel.available==0 and supply.fuel.remainingSeconds==4 and supply.fuel.recommended==0)
assert(request(near,"inspect",publicSocket).queue.activeId=="fried_eggs")
assert(request(tied,"inspect",publicSocket).error=="busy","contributor must not gain the private queue")
assert(request(near,"collect",publicSocket,"fried_eggs").ok)
Fireplace.Unregister(public)

-- A failed house clone or a late move never debits stock. A genuine ember
-- transition can be superseded while its detached cosmetic asset is loading.
testTime=250
local ownerHearth,ownerSocket=fixture("house")
balances[near][1]=12
assert(request(tied,"inspect_fuel",ownerSocket).error=="not_owner")
mountFail=true
assert(request(near,"add_fuel",ownerSocket,2).error=="fuel_asset_unavailable" and balances[near][1]==12)
mountFail=false
onMount=function()proximity=false end
assert(request(near,"add_fuel",ownerSocket,2).error=="out_of_range" and balances[near][1]==12)
proximity=true
onMount=function() balances[near][1]=9 end
local exactAll=request(near,"add_fuel",ownerSocket,"all")
assert(exactAll.ok and exactAll.fuel.available==0 and exactAll.fuel.remainingSeconds==18)
local beforeEmber=timers[#timers]
balances[near][1]=2
testTime=268
onMount=function()
 local replacement=request(near,"add_fuel",ownerSocket,2)
 assert(replacement.ok and replacement.fuel.remainingSeconds==4)
end
beforeEmber()
assert(ownerSocket:GetAttribute("Game1FireplaceFuelState")=="firewood"
 and ownerSocket:GetAttribute("Game1FireplaceFuelEndsAt")==272 and balances[near][1]==0)
Fireplace.Unregister(ownerHearth)

local function verifyCollectAll()
-- One Collect All claim covers multiple distinct recipe outputs, even
-- after fuel expires while the next unit is still actively finishing.
testTime=300
local buffet,buffetSocket=fixture("campfire")
balances[near][1]=5
balances[near][53]=1
balances[near][49]=1
balances[near][50]=1
balances[near][55]=1
balances[near][52]=1
balances[near][58]=1
fireAction(buffet,near,"E",{"fire_ignite"})
local buffetFuel=timers[#timers]
assert(request(near,"collect_all",buffetSocket).error=="not_ready","collect all must require a live menu lease")
assert(request(near,"inspect",buffetSocket).ok)
assert(request(near,"cook",buffetSocket,"fried_eggs").ok)
local buffetEgg=timers[#timers]
assert(request(near,"cook",buffetSocket,"soup").ok)
assert(request(near,"cook",buffetSocket,"vegetable_salad").ok)
testTime=304;buffetEgg()
local typedEgg=feedbackEvents[#feedbackEvents]
assert(type(typedEgg)=="table" and typedEgg.kind=="meal_ready" and typedEgg.itemId==44
 and feedbackRecipients[typedEgg]==near)
local buffetSoup=timers[#timers]
testTime=308;buffetSoup()
local typedSoup=feedbackEvents[#feedbackEvents]
assert(type(typedSoup)=="table" and typedSoup.kind=="meal_ready" and typedSoup.itemId==45
 and feedbackRecipients[typedSoup]==near)
local buffetSalad=timers[#timers]
testTime=310;buffetFuel()
local before=assert(request(near,"inspect",buffetSocket).queue)
assert(before.activeId=="vegetable_salad" and before.byRecipe.fried_eggs.ready==1 and before.byRecipe.soup.ready==1)
assert(request(tied,"collect_all",buffetSocket).error=="busy")
assert(request(near,"collect_all",buffetSocket,2).error=="invalid_recipe","client amount must not be used")
proximity=false
assert(request(near,"collect_all",buffetSocket).error=="out_of_range")
proximity=true

local beforeCollected=granted
local beforeShots=#shots
local ownEgg,ownSoup,ownSalad=stack.Count(near,44),stack.Count(near,45),stack.Count(near,47)
local remainingSlots=bagSize-#stack.Snapshot(near)
assert(remainingSlots>1 and adjust(near,{},{[42]=remainingSlots-1}))
local couldntFit=request(near,"collect_all",buffetSocket)
assert(not couldntFit.ok and couldntFit.error=="inventory_full" and granted==beforeCollected and #shots==beforeShots)
assert(stack.Count(near,44)==ownEgg and stack.Count(near,45)==ownSoup and stack.Count(near,47)==ownSalad)
assert(couldntFit.queue.byRecipe.fried_eggs.ready==1 and couldntFit.queue.byRecipe.soup.ready==1
 and couldntFit.queue.activeId=="vegetable_salad" and couldntFit.canCook==false)
assert(adjust(near,{[42]=2},{}))
local allReady=request(near,"collect_all",buffetSocket)
assert(allReady.ok and granted==beforeCollected+1 and #shots==beforeShots+1)
assert(stack.Count(near,44)==ownEgg+1 and stack.Count(near,45)==ownSoup+1 and stack.Count(near,47)==ownSalad)
assert(allReady.queue.byRecipe.fried_eggs==nil and allReady.queue.byRecipe.soup==nil
 and allReady.queue.activeId=="vegetable_salad" and buffetSocket:GetAttribute("Game1FireplacePotPresent"))
assert(request(near,"collect_all",buffetSocket).error=="not_ready" and granted==beforeCollected+1)

testTime=312;buffetSalad()
local allMeals=feedbackEvents[#feedbackEvents]
assert(type(allMeals)=="table" and allMeals.kind=="all_meals_ready" and allMeals.itemId==nil
 and allMeals.text==nil and feedbackRecipients[allMeals]==near)
local beforeReplay=#feedbackEvents;buffetSalad();assert(#feedbackEvents==beforeReplay)
local served=request(near,"collect_all",buffetSocket)
assert(served.ok and granted==beforeCollected+2 and stack.Count(near,47)==ownSalad+1
 and not buffetSocket:GetAttribute("Game1FireplacePotPresent") and next(served.queue.byRecipe)==nil)
assert(not request(near,"collect_all",buffetSocket).ok and granted==beforeCollected+2)
assert(#feedbackEvents==beforeReplay,"collecting should not replay readiness")
Fireplace.Unregister(buffet)

-- Final means the only remaining unit anywhere, including a one-dish queue.
testTime=320
local one,singleSocket=fixture("campfire")
local fillers=stack.Count(near,42)
if fillers>0 then assert(adjust(near,{[42]=fillers},{})) end
balances[near][1]=5
balances[near][53]=1
fireAction(one,near,"E",{"fire_ignite"})
assert(request(near,"inspect",singleSocket).ok)
assert(request(near,"cook",singleSocket,"fried_eggs").ok)
local singleReady=timers[#timers]
local beforeSingle=#feedbackEvents
testTime=324;singleReady()
assert(#feedbackEvents==beforeSingle+1 and feedbackEvents[#feedbackEvents].kind=="all_meals_ready")
Fireplace.Unregister(one)
end
verifyCollectAll()


local registered={}
local currentRole, open, moving, legal, chestOpen, chestMoving = "door", false, false, false, false, false
local Contract={Get=function(name)return {interact=true,role=currentRole}end}
local Volumes={Allows=function()return legal end}
local function rootPosition()return v(0,0,0)end
local function hasDoorLock()return true end
local feedback, cooldown, INTERACTION_COOLDOWN = nil, {}, 0
local Keys, Padlock = modules.HouseKeys, PadlockSource()
local policy=ActionsSource()
local function doorActions(entry,h)
 return policy.Resolve(open,moving,true,Padlock.IsAttached(h,true))
end
local function updateDoorPrompts()end
local function updateChestPrompts()end
local function updateShutterPrompt()end
local Hinges={
 IsOpen=function()return open end,
 Toggle=function(_,name,callback)if moving then return false,"moving" end;open=not open;if callback then callback()end;return true,"" end,
}
local Door={IsMoving=function()return moving end,Toggle=Hinges.Toggle}
local Chest={
 Actions=function(h)return policy.ResolveChest(chestOpen,chestMoving,true,Padlock.IsAttached(h,true,"ChestLock")) end,
 Interact=function(h,p,a)
  if not p.owns then return false,"denied" end
  if a.kind=="lock" then return Padlock.Toggle(h,p,"chest",true,chestOpen,chestMoving,"ChestLock") end
  chestOpen=a.opening
  return true,""
 end
}
`,
houseSection,
`local home=mount("Model");home.Parent=WS
local doorAssembly=mount("Model");doorAssembly.Name="DoorAssembly";doorAssembly.Parent=home
local hinge=mount("Attachment");hinge.WorldPosition=v(2,0,0);hinge.Parent=home
for _,name in ipairs({"Game1HouseInteraction","Game1HouseInteractionAlternate"}) do
 local p=mount("ProximityPrompt");p.Name=name;p.Enabled=true;p.Parent=hinge
end
registered[home]={sockets={socket=hinge}}
local function action(key, sound)
 local n=#shots;handleInteraction(home,"socket",near,key,nil,nil)
 assert(#shots==n+(if sound then 1 else 0))
 if sound then expect(sound) end
end
action("E",nil);legal=true;action("E",nil);near.owns=true
action("F","lock");action("E","unlock");action("E","door_open")
moving=true;action("E",nil);moving=false;action("E","door_close")
currentRole="shutter"
action("E","shutter_open");moving=true;action("E",nil);moving=false;action("E","shutter_close")
currentRole="chest"
action("F","lock");action("E","unlock");action("E","chest_open")
chestMoving=true;action("E",nil);chestMoving=false;action("E","chest_close")
assert(#distant.received==0 and #near.received==#tied.received)
local Workspace=WS
local SpatialRoot={Get=function(player)return player.Character.root end}
local DURATION=.55
local model,handle,door=home,hinge,doorAssembly
local prompt=hinge:FindFirstChild("Game1HouseInteraction")
local entry={handle=handle,prompt=prompt,door=door}
local entries,cooldowns={[model]=entry},{[near]=-math.huge}
`,
windmill,
`local windmillStart=#shots
legal=false;interact(near,nil,nil);assert(#shots==windmillStart)
legal=true;prompt.Enabled=false;interact(near,nil,nil);assert(#shots==windmillStart)
prompt.Enabled=true;interact(near,nil,nil);expect("door_open")
interact(near,nil,nil);assert(#shots==windmillStart+1)
cooldowns[near]=-math.huge;interact(near,nil,nil);expect("door_close")
timers[#timers]();assert(#shots==windmillStart+2)
-- Fishing can run alone without any house-bound cue. Its shots use the
-- exact same instance remote and pool, not additional client handlers per cast.
modules.SoundEnvironmentData={fishing={
 fishing_cast="fishing|fishing_cast",
 fishing_land="fishing|fishing_land",
},cues={
 ["fishing|fishing_cast"]={group=":cast:hit",event="fishing_cast",variants={{assetId="901",volume=.5,distance=32}}},
 ["fishing|fishing_land"]={group=":land:hit",event="fishing_land",variants={{assetId="902",volume=.5,distance=32}}},
}}
modules.WorldInteractionCues=CuesSource()
assert(modules.WorldInteractionCues.HasShots() and not modules.WorldInteractionCues.HasLoops())
local fishingAudio=EventsSource()
fishingAudio.Start(folder)
assert(folder:FindFirstChild("WorldInteractionSound")==remote)
ControllerSource().Start()
assert(warm[#warm]==2)
WS.CurrentCamera.CFrame={Position=v(0,0,0)}
local count,received,other=#shots,#near.received,#tied.received
fishingAudio.EmitAt("fishing_wait",v(2,0,0)) -- blank event entirely silent
fishingAudio.EmitAt("fishing_catch",v(2,0,0))
assert(#shots==count and #near.received==received and #tied.received==other)
fishingAudio.EmitAt("fishing_cast",v(1,0,0))
assert(#shots==count+1 and shots[#shots][1]=="fishing_cast" and shots[#shots][2]==1)
fishingAudio.EmitAt("fishing_land",v(10,0,0))
assert(#shots==count+2 and shots[#shots][1]=="fishing_land" and shots[#shots][2]==10)
assert(#near.received==received+2 and #tied.received==other+2 and #distant.received==0)
-- Real server registration and client loops, including Family + fire_bone gates.
local function testTorch()
modules.SoundEnvironmentData={assetLoops={torch_burn_loop="asset-loop|torch_burn_loop"},cues={
 ["asset-loop|torch_burn_loop"]={event="torch_burn_loop",variants={{assetId="903",volume=.3,distance=18}}}
}}
modules.WorldInteractionCues=CuesSource()
assert(not modules.WorldInteractionCues.HasShots() and modules.WorldInteractionCues.HasLoops())
local observe
modules.EnvironmentAssetService={Observe=function(cb)observe=cb end}
TorchesSource().Start()
assert(observe)
modules.WorldInteractionLoops=LoopsSource()
ControllerSource().Start()
local function torch(slug,x,flameClass,enabled,boneName)
 local model=mount("Model");model.Parent=WS;model.DescendantAdded=signal();model.DescendantRemoving=signal()
 local carrier=mount("BasePart");carrier.Parent=model
 local bone=mount("Bone");bone.Name=boneName or "fire_bone";bone.Parent=carrier;bone.WorldPosition=v(x,0,0)
 local attachment=mount("Attachment");attachment.Parent=bone
 local flame=mount(flameClass);flame.Parent=attachment;flame.Enabled=enabled
 if flameClass=="ParticleEmitter" then flame:SetAttribute("Game1BlockFire",true) end
 function model:GetDescendants()return {carrier,bone,attachment,flame} end
 observe(model,{slug=slug})
 return model,bone,flame
end
local camp,camBone=torch("campfire_01",1,"Fire",true)
local house,houseBone=torch("fireplace_01",1,"Fire",true)
local falseTorch,otherBone=torch("ground_torch_04",1,"Fire",true,"other_bone")
local a,abone,aflame=torch("ground_torch_01",4,"Fire",true)
local b,bbone,bflame=torch("wall_torch_02",10,"ParticleEmitter",true)
flush()
assert(not tags[camBone] and not tags[houseBone] and not tags[otherBone])
assert(tags[abone]=="Game1WorldTorchAudio" and tags[bbone]=="Game1WorldTorchAudio")
assert(live["world:torch_burn_loop"]==abone, "initial nearest torch")
WS.CurrentCamera.CFrame={Position=v(10,0,0)};flush()
assert(live["world:torch_burn_loop"]==bbone, "nearest switched to wall torch")
bflame.Enabled=false;flush()
assert(not tags[bbone] and live["world:torch_burn_loop"]==abone)
aflame:SetAttribute("Game1GameplayFireEnabled",false);flush()
assert(not tags[abone] and not live["world:torch_burn_loop"])
aflame:SetAttribute("Game1GameplayFireEnabled",true);flush()
assert(live["world:torch_burn_loop"]==abone)
WS.CurrentCamera.CFrame={Position=v(40,0,0)};flush()
assert(not live["world:torch_burn_loop"])
observe(a,nil);observe(b,nil);flush()
assert(not tags[abone] and not tags[bbone])
end
testTorch()
return true`,
].join('\n');
 try{assert.deepEqual(await vm.loadstring(source,'world-interaction-audio',true)(),[true]);}
 catch(e){const line=Number(String(e).match(/:(\d+):/)?.[1]);if(line)console.error(source.split('\n').slice(line-4,line+3).join('\n'));throw e;}
 console.log('PASS: committed house/fireplace actions, denied/invalid/replayed transitions, spatial recipients and playback, empty defaults, loop state/range/stream/respawn via shared pool interface');
} finally {vm.destroy();}
