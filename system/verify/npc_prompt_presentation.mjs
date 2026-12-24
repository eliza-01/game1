// Drives the actual NPC Bind, prompt controller and billboard via engine doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url);
const {resolve,dirname}=await import('node:path');
const read=p=>{
 try{return readFileSync(new URL(p,root),'utf8')}catch(e){
 if(!process.env.GAME1_QUEST_BASE_ROOT||e.code!=='ENOENT')throw e;
 return readFileSync(resolve(process.env.GAME1_QUEST_BASE_ROOT,p),'utf8');
}};
const modules={
 NpcInteractionService:'src/server/npc/NpcInteractionService.luau',
 NpcInteractionPresentation:'src/shared/npc/NpcInteractionPresentation.luau',
 NpcPromptController:'src/client/npc/NpcPromptController.luau',NpcModal:'src/client/npc/NpcModal.luau',
 NpcPromptLocalization:'src/client/npc/NpcPromptLocalization.luau',
 NpcPromptView:'src/client/npc/NpcPromptView.luau',
 NpcText:'src/client/npc/NpcText.luau',
 NpcDisplayNameFormatter:'src/client/combat/NpcDisplayNameFormatter.luau',
 UiInputMode:'src/client/UiInputMode.luau', HudButtonTheme:'src/client/HudButtonTheme.luau',
 HudControlView:'src/client/HudControlView.luau', HouseSocketPromptController:'src/client/world/HouseSocketPromptController.luau',
 MobileHudLayout:'src/client/character/mobile/MobileHudLayout.luau',MobileLayout:'src/client/character/mobile/MobileLayout.luau',
 UiPresentationSettings:'src/client/world/UiPresentationSettings.luau',WorldButtonDockLayout:'src/client/world/WorldButtonDockLayout.luau',
 MobileWeaponSlotBounds:'src/client/weapon/MobileWeaponSlotBounds.luau',
 DesktopWorldActionView:'src/client/world/DesktopWorldActionView.luau',
 FireplaceInfoState:'src/client/world/FireplaceInfoState.luau',
 HouseFireplaceController:'src/client/world/HouseFireplaceController.luau',
};
const campfireSource=read('src/server/world/LocationCampfireService.luau');
const chestSource=read('src/server/world/HouseDoorActions.luau');
assert.ok(campfireSource.includes('"Game1SocketDomain", "campfire"') &&
 campfireSource.includes('"Game1SocketName", "fire_socket"') && !campfireSource.includes('Game1InteractionIcon'));
assert.ok(chestSource.includes("function Actions.ResolveChest") && chestSource.includes("opening = true"));
const serverShutter=read('src/server/world/HouseSocketService.luau');
const routeSource=[['local function applyDoorAction','-- The same state policy'],['local function updateShutterPrompt','local function handleInteraction']].map(([start,end])=>{
 const l=serverShutter.indexOf(start),r=serverShutter.indexOf(end,l);
 assert(l>=0&&r>l);
 return serverShutter.slice(l,r);
}).join('\n');
const atlasSource=read('src/client/HudIconArt.luau');
const registered=JSON.parse(read('src/shared/items/ItemCatalog.luau').match(/\[=\[(.*?)\]=\]/s)[1]);
const wood=registered.find(item=>item.slug==='wood');
assert.equal(wood.id,1);
assert.ok(atlasSource.split('\n').some(line=>line.includes('["'+wood.iconKey+'"]') &&
 line.includes('rbxassetid://114337879063725') && line.includes('640, 384, 128, 128')));
assert.match(atlasSource,/\["ShutterOpen"\]\s*=\s*table.freeze\(\{Image\s*=\s*"rbxassetid:\/\/[1-9]\d*/);
assert.match(atlasSource,/\["ShutterOpen"\]\s*=\s*true/);
const fireStateSource=process.env.GAME1_FIREPLACE_PROMPT_SOURCE
 ?readFileSync(process.env.GAME1_FIREPLACE_PROMPT_SOURCE,'utf8'):read('src/server/world/HouseFireplaceService.luau');
const cookQueueSource=process.env.GAME1_FIREPLACE_PROMPT_SOURCE
 ?readFileSync(resolve(dirname(process.env.GAME1_FIREPLACE_PROMPT_SOURCE),'FireplaceCookQueue.luau'),'utf8')
 :read('src/server/world/FireplaceCookQueue.luau');
const fuelStart=fireStateSource.indexOf('local function burning');
assert.ok(fuelStart>=0 && fireStateSource.includes('"cook_menu"'));
const fuelFunction=fireStateSource.slice(fuelStart,fireStateSource.indexOf('local function checkCurrent',fuelStart));
assert.ok(fuelFunction.includes('Game1MobileInteractionIcon'));
const vm=await LuauState.createAsync();
try {
 const source=[
`local function signal()
 local callbacks={}
 local function connect(_,f) callbacks[f]=true;return {Disconnect=function()callbacks[f]=nil end}end
 return {Connect=connect,Once=function(self,f)local c;c=connect(self,function(...)c.Disconnect();f(...)end);return c end,
 Fire=function(_,...) for fn in pairs(table.clone(callbacks)) do fn(...) end end}
end
local vmt={__sub=function(a,b)return {X=a.X-b.X,Y=a.Y-b.Y,Magnitude=math.abs(a.X-b.X)}end}
local function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},vmt)end
local Vector2={new=vec,zero=vec(0,0)}
local Vector3={new=vec}
local UDim={new=function(a,b)return {Scale=a,Offset=b}end}
local UDim2={new=function(sx,ox,sy,oy)return {X=UDim.new(sx,ox),Y=UDim.new(sy,oy)}end}
UDim2.fromScale=function(x,y)return UDim2.new(x,0,y,0)end
UDim2.fromOffset=function(x,y)return UDim2.new(0,x,0,y)end
local Color3={fromRGB=function(r,g,b)return string.format("%02x%02x%02x",r,g,b)end}
local function enum()return setmetatable({},{__index=function(_,k)return k end})end
local codes={E={Name="E"},ButtonX={Name="ButtonX"},Unknown={Name="Unknown"}}
local Enum=setmetatable({KeyCode=codes},{__index=function()return enum()end})
local function obj(kind,name)
 local p={Name=name,AbsoluteSize=vec(320,520),Activated=signal(),InputBegan=signal(),InputEnded=signal(),Destroying=signal(),Triggered=signal(),
  KeyboardKeyCode=codes.E,GamepadKeyCode=codes.ButtonX,ClickablePrompt=true,HoldDuration=0,Style="Default"}
 local children,signals,attrs={}, {},{}
 if kind=="BindableEvent" then
  local event=signal();return {Event=event,Fire=function(_,...)event:Fire(...)end}
 end
 local o={}
 function o:IsA(k)return kind==k or (k=="GuiObject" and (kind=="TextButton" or kind=="TextLabel" or kind=="Frame")) end
 function o:GetChildren()return table.clone(children)end
 function o:FindFirstChild(n)for _,ch in ipairs(children)do if ch.Name==n then return ch end end end
 function o:WaitForChild(n)return self:FindFirstChild(n)end
 function o:IsDescendantOf(root)
  local node=self.Parent
  while node do if node==root then return true end;node=node.Parent end
  return false
 end
 function o:FindFirstAncestorOfClass(k)
  local node=self.Parent
  while node do if node:IsA(k) then return node end;node=node.Parent end
 end
 function o:GetAttribute(k)return attrs[k]end
 function o:GetPropertyChangedSignal(n)if not signals[n] then signals[n]=signal() end;return signals[n]end
 function o:GetAttributeChangedSignal(k)return o:GetPropertyChangedSignal("attr_"..k)end
 function o:SetAttribute(k,v)attrs[k]=v;o:GetAttributeChangedSignal(k):Fire()end
 function o:_drop(ch)local at=table.find(children,ch);if at then table.remove(children,at)end end
 function o:_add(ch)table.insert(children,ch)end
 function o:Destroy()p.Destroying:Fire();for _,c in table.clone(children)do c:Destroy()end;o.Parent=nil end
 return setmetatable(o,{__index=function(_,key) if p[key]~=nil then return p[key] end;return o:FindFirstChild(key)end,__newindex=function(_,key,v)
  if key=="Parent" then if p.Parent then p.Parent:_drop(o)end;p.Parent=v;if v then v:_add(o)end
  else local changed=p[key]~=v;p[key]=v;if changed then o:GetPropertyChangedSignal(key):Fire() end end
 end})
end
local Instance={new=obj}
local workspace=obj("Workspace","workspace")
function workspace:GetServerTimeNow() return 100 end
local playerGui=obj("PlayerGui","PlayerGui")
local player=obj("Player","Silvestr");playerGui.Parent=player
player.CharacterRemoving=signal();player.CharacterAdded=signal()
local function body()
 local avatar=obj("Model","Avatar");avatar.Parent=workspace;avatar:SetAttribute("LifeState","Alive")
 local root=obj("BasePart","RootCollider");root.Position=vec(0,0,0);root.Parent=avatar
 return avatar
end
player.Character=body()
local Players={LocalPlayer=player}
local promptSvc={PromptShown=signal(),PromptHidden=signal(),PromptButtonHoldBegan=signal(),PromptButtonHoldEnded=signal()}
local added,removed,tags=signal(),signal(),{}
local Collection={
 GetInstanceAddedSignal=function()return added end, GetInstanceRemovedSignal=function()return removed end,
 GetTagged=function()local used={};for q in pairs(tags)do table.insert(used,q)end;return used end,
 HasTag=function(_,guide,tag)return tags[guide]==tag end,
 AddTag=function(_,guide,tag)tags[guide]=tag;added:Fire(guide)end,
}
local controls=obj("UserInputService","Input")
controls.InputBegan=signal();controls.InputEnded=signal();controls.InputChanged=signal();controls.WindowFocusReleased=signal();controls.KeyboardEnabled=true;controls.TouchEnabled=true;controls.MouseEnabled=true
controls.PreferredInput=Enum.PreferredInput.KeyboardAndMouse
function controls:GetStringForKeyCode(k)return k.Name end
function controls:GetFocusedTextBox()return nil end
local guiSvc=obj("GuiService","GuiService");guiSvc.MenuIsOpen=false;guiSvc.ViewportDisplaySize=Enum.DisplaySize.Medium
local tweens=0
local TweenInfo={new=function(seconds)return seconds end}
local keyPlayed,keyCancelled=0,0
local TS={Create=function(_,fill,timing,target)
 if timing==.62 then
  assert(type(target.Transparency)=="number" and fill:IsA("UIStroke"))
  return {Play=function()keyPlayed+=1 end,Cancel=function()keyCancelled+=1 end,Destroy=function()end}
 end
 assert(timing==.75)
 return {Play=function()tweens+=1;fill.Size=target.Size end,Cancel=function()end}
end}
local function node(n)return {Name=n,WaitForChild=function(_,key)return node(key)end,
 FindFirstChild=function(_,key)return if key=="CampfireCookingController" then obj("ModuleScript",key) else nil end}end
local RS=node("ReplicatedStorage")
local heartbeat=signal()
local screen=vec(320,520)
function guiSvc:GetInsetArea()return {Min=vec(0,0),Max=screen}end
local game={GetService=function(_,k)return ({Players=Players,ReplicatedStorage=RS,ProximityPromptService=promptSvc,CollectionService=Collection,
 UserInputService=controls,GuiService=guiSvc,TweenService=TS,Workspace=workspace,RunService={Heartbeat=heartbeat},
 TextService={GetTextSize=function(_,text,px)return vec(#text*6,px)end}})[k]end}
local deferred,delays={},{}
local task={defer=function(fn)table.insert(deferred,fn)end,spawn=function()end,delay=function(t,fn)table.insert(delays,{t,fn})end}
local function flush()local q=deferred;deferred={};for _,fn in ipairs(q)do fn()end end
local script={Parent=node("Npc")};script.Parent.Parent=node("Client");script.Parent.Parent.Parent=node("Root")
local modules={}
local current="ru-ru";local lang={Changed=signal()}
local strings={["quests.talk"]={"Поговорить","Talk"},["quests.ron"]={"Рон","Ron"},["quests.jimm"]={"Джимм","Jimm"},["quests.trade"]={"Обмен","Trade"}}
function lang.Has(k)return strings[k]~=nil end
function lang.Current()return current end
function lang.Translate(k)return strings[k][if current=="ru-ru" then 1 else 2] end
function lang.FromSource(s)return s end
strings["hud.key"]={"key","key"}
strings["hud.embers"]={"Угли","Embers"}
strings["hud.fire"]={"Огонь","Fire"}
strings["hud.seconds"]={" с","s"}
strings["hud.not_burning"]={"Не горит","Not burning"}
strings["hud.empty_pot"]={"Пустой котёл","Empty pot"}
strings["hud.meal_ready"]={"Блюдо готово","Meal ready"}
strings["feedback.ready"]={"Готово","Ready"}
strings["action.fireplace"]={"Камин","Fireplace"}
strings["hud.campfire"]={"Костёр","Campfire"}
local art={}
local hud={desktop={},mobile={}}
local function iconObject(host,state,name)
 local p=host:FindFirstChild(name) or obj("Frame",name)
 p:SetAttribute("Art",state);p.Parent=host
 return p
end
local icons={Mount=function(p,k,color)art[#art+1]={key=k,color=color};p:SetAttribute("Icon",k)end,
 NativeScale=function(state)return if state=="DoorOpen" or state=="LockClosed" then 1 else .7 end,
 Has=function(k)return k=="Fire" or k=="Cooking" or k=="ChestOpen" or k=="ShutterOpen" or k=="Pickup" or k=="wood" end,
 Apply=function(host,state)return nil,iconObject(host,state,"HudIcon")end,
 ApplyBadge=function(host,state)
  local base=iconObject(host,state,"HudIcon");return nil,base,iconObject(base,state,"Glyph")
 end,
 SetBadgeEnabled=function(host,enabled,backgroundOnly)
  host:SetAttribute("Frame",enabled);host:SetAttribute("Background",enabled or backgroundOnly)
 end}
local function interactionCfg()return {interaction={fontPx=14,widthPx=272,offsetXPx=0,offsetYPx=0},status={timerFontPx=12,labelFontPx=13},
 notification={offsetXPx=6,offsetYPx=-9,fontPx=16,paddingPx=4,durationSeconds=3}} end
local cache={LanguageState=lang,HudIcons=icons,GameOptions={
 HudControlSettings=function(device)return hud[device]end,UiPresentationSettings=interactionCfg},
 UiInputGuard={IsWorldSuspended=function()return playerGui:GetAttribute("Game1InventoryInputBlocked")==true end}}
local function require(ref)local name=ref.Name;if not cache[name] then cache[name]=assert(modules[name],name)()end;return cache[name]end`,
 ...Object.entries(modules).map(([name,path])=>'modules.'+name+'=function()\n'+read(path)+'\nend'),
 'modules.ShutterProducer=function()\nlocal ready,moving,opened=true,false,false\nlocal Hinges={Ready=function()return ready end,IsMoving=function()return moving end,IsOpen=function()return opened end}\n'+routeSource+
 '\nreturn {Update=updateShutterPrompt,Set=function(a,b,c)ready,moving,opened=a,b,c end}\nend',
 'local woodIcon='+JSON.stringify(wood.iconKey),
 'modules.FireplaceCookQueue=function()\n'+cookQueueSource+'\nend',
 'modules.CampfirePromptState=function()\nlocal CookQueue=require({Name="FireplaceCookQueue"})\nlocal function promptRef()return nil end\nlocal function now()return 100 end\nlocal function ensureSteam()end\nlocal Items={GetBySlug=function(slug)if slug=="wood" then return {id=1,kind="material",iconKey=woodIcon} end end}\n'+fuelFunction+'\nreturn syncAttributes\nend',
`local function mod(name)return require({Name=name})end
local service=mod("NpcInteractionService")
local events={}
local function npc(id,distance)
 local actor=obj("Model",id);actor.Parent=workspace;actor:SetAttribute("LifeState","Alive")
 local root=obj("BasePart","RootCollider");root.Parent=actor;root.Position=vec(distance,0,0);actor.PrimaryPart=root
 local prompt=service.Bind(actor,root,"quests."..id,function(ctx)
   assert(ctx.npc==actor and ctx.player==player);table.insert(events,id)
 end)
 local starts,ends=0,0
 function prompt:InputHoldBegin()
   starts+=1
   if self.HoldDuration==0 then self.Triggered:Fire(player)
   else promptSvc.PromptButtonHoldBegan:Fire(self,player) end
 end
 function prompt:InputHoldEnd()
   ends+=1
   promptSvc.PromptButtonHoldEnded:Fire(self,player)
 end
 function prompt:Counts()return starts,ends end
 return prompt,root,actor
end
local ron,rRoot=npc("ron",3);local jimm,jRoot,jActor=npc("jimm",6)
assert(ron.Style==Enum.ProximityPromptStyle.Custom and jimm.Style==Enum.ProximityPromptStyle.Custom)
assert(ron.Exclusivity==Enum.ProximityPromptExclusivity.OnePerButton and ron.RequiresLineOfSight
 and ron.KeyboardKeyCode==codes.E and ron.MaxActivationDistance==10)
local outside=obj("ProximityPrompt","OpenHouse");outside.Style=Enum.ProximityPromptStyle.Default;outside.Enabled=true;outside.Parent=workspace
mod("NpcPromptController").Start();mod("NpcPromptController").Start()
local gui=assert(playerGui:FindFirstChild("Game1NpcPrompt"));local button=assert(gui:FindFirstChild("Talk"))
local hint=button:FindFirstChild("InputHint")
assert(#playerGui:GetChildren()==1 and #art==1 and art[1].key=="Dialogue" and art[1].color=="ddbb73")
promptSvc.PromptShown:Fire(outside,Enum.ProximityPromptInputType.Keyboard)
assert(not gui.Enabled and outside.Style==Enum.ProximityPromptStyle.Default)
promptSvc.PromptShown:Fire(jimm,Enum.ProximityPromptInputType.Keyboard)
promptSvc.PromptShown:Fire(ron,Enum.ProximityPromptInputType.Keyboard)
assert(gui.Enabled and gui.Adornee==rRoot and hint.Visible and hint.Text=="E")
local box=assert(button:FindFirstChild("DialogueIcon"));local edge=assert(button:FindFirstChild("TalkFrame"))
assert(gui.Size.X.Offset==222 and gui.Size.Y.Offset==52 and box.Size.X.Offset==28 and edge.Enabled)
assert(button.BackgroundTransparency==.18 and gui.StudsOffsetWorldSpace.Y==3.3)
assert(button:FindFirstChild("ActionText").Text=="Поговорить" and button:FindFirstChild("ActionText").TextColor3=="ddbb73")
assert(button:FindFirstChild("NpcName").Text=="Рон")
controls.PreferredInput=Enum.PreferredInput.Touch
assert(gui.Enabled and gui.Adornee==rRoot and not hint.Visible and hint.Text=="")
local function touch(x)return {UserInputType=Enum.UserInputType.Touch,Position=vec(x,0,0),UserInputState=Enum.UserInputState.End}end
local t1,t2=touch(1),touch(2)
button.InputBegan:Fire(t1);button.InputBegan:Fire(t2)
assert(#events==0 and ron:Counts()==0) -- a contact isn't yet an interaction
controls.InputEnded:Fire(t2);local beginCount,endCount=ron:Counts();assert(beginCount==0 and endCount==0)
controls.InputEnded:Fire(t1);button.Activated:Fire(t1);flush()
beginCount,endCount=ron:Counts();assert(beginCount==1 and endCount==1 and #events==1 and events[1]=="ron")
button.InputBegan:Fire(t1);t1.Position=vec(20,0,0)
controls.InputChanged:Fire(t1);controls.InputEnded:Fire(t1);button.Activated:Fire(t1);flush()
assert(#events==1 and ron:Counts()==1)
local avatarRoot=player.Character:FindFirstChild("RootCollider")
t1=touch(1);button.InputBegan:Fire(t1);avatarRoot.Position=vec(2,0,0)
controls.InputEnded:Fire(t1);button.Activated:Fire(t1);flush()
assert(#events==1 and ron:Counts()==1)
avatarRoot.Position=vec(0,0,0)
local modal=mod("NpcModal")
local window=obj("ScreenGui","QuestTest")
modal.Show(window)
assert(not gui.Enabled)
promptSvc.PromptHidden:Fire(ron);promptSvc.PromptShown:Fire(ron,Enum.ProximityPromptInputType.Touch)
button.InputBegan:Fire(t1);button.Activated:Fire(t1)
assert(not gui.Enabled and #events==1)
window:Destroy();assert(gui.Enabled and gui.Adornee==rRoot)
controls.PreferredInput=Enum.PreferredInput.KeyboardAndMouse;assert(hint.Visible and hint.Text=="E")
guiSvc.ViewportDisplaySize=Enum.DisplaySize.Small;assert(not hint.Visible)
controls.PreferredInput=Enum.PreferredInput.Touch;assert(not hint.Visible)
controls.PreferredInput=Enum.PreferredInput.KeyboardAndMouse;assert(not hint.Visible)
guiSvc.ViewportDisplaySize=Enum.DisplaySize.Medium;assert(hint.Visible and hint.Text=="E")
ron.Triggered:Fire(player) -- native E event is unchanged; no second client keyboard handler
assert(#events==2 and events[2]=="ron")
controls.PreferredInput=Enum.PreferredInput.Gamepad;assert(hint.Visible and hint.Text=="ButtonX")
promptSvc.PromptHidden:Fire(ron)
assert(gui.Adornee==jRoot and #playerGui:GetChildren()==1)
jimm:SetAttribute("NpcActionTextKey","quests.trade")
assert(button:FindFirstChild("ActionText").Text=="Обмен" and button:FindFirstChild("NpcName").Text=="Джимм")
current="en-us";lang.Changed:Fire()
assert(button:FindFirstChild("ActionText").Text=="Trade" and button:FindFirstChild("NpcName").Text=="Jimm")
jimm.HoldDuration=.75
controls.PreferredInput=Enum.PreferredInput.Touch
button.InputBegan:Fire(t1)
assert(#events==2 and tweens==1)
promptSvc.PromptHidden:Fire(jimm)
local jBegin,jEnd=jimm:Counts();assert(jBegin==1 and jEnd==1 and not gui.Enabled)
controls.InputEnded:Fire(t1);local _,jEnd2=jimm:Counts();assert(jEnd2==1)
promptSvc.PromptShown:Fire(jimm,Enum.ProximityPromptInputType.Touch)
assert(gui.Enabled)
playerGui:SetAttribute("Game1InventoryInputBlocked",true)
assert(not gui.Enabled)
button.InputBegan:Fire(t1);assert(#events==2 and jimm:Counts()==1)
playerGui:SetAttribute("Game1InventoryInputBlocked",nil)
assert(gui.Enabled)
player.CharacterRemoving:Fire(player.Character)
assert(not gui.Enabled and not gui.Adornee)
player.Character=body();player.CharacterAdded:Fire(player.Character)
assert(not gui.Enabled and #playerGui:GetChildren()==1)
promptSvc.PromptShown:Fire(jimm,Enum.ProximityPromptInputType.Touch)
assert(gui.Enabled and gui.Adornee==jRoot)
jRoot.Position=vec(12,0,0);jimm.Triggered:Fire(player);assert(#events==2)
jRoot.Position=vec(4,0,0);jimm.Triggered:Fire(player);assert(#events==3 and events[3]=="jimm")
jActor:SetAttribute("InCombat",true)
assert(not jimm.Enabled and not gui.Enabled)
jActor:SetAttribute("InCombat",false)
promptSvc.PromptShown:Fire(jimm,Enum.ProximityPromptInputType.Touch)
assert(gui.Enabled)
removed:Fire(jimm);assert(not gui.Enabled and #playerGui:GetChildren()==1 and #art==1)

-- Same talk prompt with real shared setting lookups; hybrid phone isn't
-- allowed to bounce between geometry when pointer intent changes.
hud.mobile.NpcTalk={framePx=80,iconPct=45,frameEnabled=true,backgroundOnly=true,offsetXPx=90}
hud.desktop.NpcTalk={framePx=60,iconPct=35,frameEnabled=false,offsetYPx=40}
guiSvc.ViewportDisplaySize=Enum.DisplaySize.Small
controls.PreferredInput=Enum.PreferredInput.Touch
promptSvc.PromptShown:Fire(ron,Enum.ProximityPromptInputType.Touch)
assert(gui.Enabled and gui.Adornee==rRoot and gui.Size.X.Offset==248 and gui.Size.Y.Offset==80)
assert(not hint.Visible and box.Size.X.Offset==36 and not edge.Enabled and button.BackgroundTransparency==.18)
assert(button:FindFirstChild("ActionText").Position.X.Offset>box.Position.X.Offset+box.Size.X.Offset)
controls.PreferredInput=Enum.PreferredInput.KeyboardAndMouse
assert(gui.Size.Y.Offset==80 and not hint.Visible and gui.StudsOffsetWorldSpace.Y==3.3)
guiSvc.ViewportDisplaySize=Enum.DisplaySize.Medium
assert(gui.Size.Y.Offset==60 and gui.Size.X.Offset==256 and hint.Visible and box.Size.X.Offset==21)
assert(not edge.Enabled and button.BackgroundTransparency==1)
local mouse={UserInputType=Enum.UserInputType.MouseButton1,Position=vec(1,0,0),UserInputState=Enum.UserInputState.End}
button.InputBegan:Fire(mouse);button.Activated:Fire(mouse);flush()
assert(#events==4 and events[4]=="ron")

-- Execute the actual grouped world-action consumer, existing mobile lanes,
-- preview offsets, explicit world styles, and unchanged action/permission path.
local socket=obj("Attachment","DoorSocket");socket.Parent=workspace
local expectedRay={Origin=vec(1,2,3),Direction=vec(0,0,-1)}
workspace.CurrentCamera={ViewportSize=screen,ViewportPointToRay=function()return expectedRay end}
local descriptors={}
local function worldPrompt(name,key,icon)
 local p=obj("ProximityPrompt",name);p.Parent=socket;p.Enabled=true
 p.KeyboardKeyCode=key;p.ActionText="Use";p:SetAttribute("Game1HouseSocketName","door")
 p:SetAttribute("Game1InteractionIcon",icon)
 descriptors[p]={interact=true}
 return p
end
local f={Name="F"};codes.F=f
local door=worldPrompt("Game1HouseInteraction",codes.E,"DoorOpen")
local lock=worldPrompt("Game1HouseInteractionAlternate",f,"LockClosed")
local allowed,withinUse=true,true;local requests={}
local event=obj("RemoteEvent","HouseSocketInteract")
function event:FireServer(at,key,origin,direction)
 assert(at==socket and (key=="E" or key=="F") and origin==expectedRay.Origin and direction==expectedRay.Direction)
 table.insert(requests,key)
end
function RS:FindFirstChild(name)
 assert(name=="Game1Remotes");return {FindFirstChild=function(_,key) return if key=="HouseSocketInteract" or key=="CampfireSocketInteract" then event else nil end}
end
local beforeWait=RS.WaitForChild
local graphicalFeedback=obj("RemoteEvent","HouseSocketFeedback")
graphicalFeedback.OnClientEvent=signal()
function RS:WaitForChild(name)
 if name=="Game1Remotes" then return {WaitForChild=function(_,key) if key=="HouseSocketFeedback" then return graphicalFeedback end end} end
 return beforeWait(self,name)
end
local progressionFeedback={}
cache.ProgressionToastView={Show=function(text,seconds,itemId)table.insert(progressionFeedback,{text,seconds,itemId})end,
 ShowAllMealsReady=function(text)table.insert(progressionFeedback,{text,allReady=true})end}
cache.PerformanceProbe={Wrap=function(_,f)return f end}
cache.CameraController={CursorPoint=function()return {X=.5,Y=.5}end}
cache.FloatingResourceFeedback={}
cache.HouseSocketContract={Get=function(name)return {interact=true,role=if name=="fireplace_01_socket" then "fireplace"
 elseif name=="door" or name=="door_01_hinge_socket" then "door" elseif name=="chest_01_socket" then "chest" else "other"}end}
local openedCook={}
cache.CampfireCookingController={Open=function(s)table.insert(openedCook,s)end}
cache.CampfireSocketContract={Fire={interact=true}}
cache.CharacterSpatialRoot={Get=function()return player.Character:FindFirstChild("RootCollider")end,IsCustom=function()return true end}
local socketRecord={socket=socket,prompts=descriptors}
cache.SocketSpatialRegistry={Query=function()return {socketRecord}end,Get=function(at)return if at==socket then socketRecord else nil end,
 Use=function()return withinUse end,Aim=function()return if allowed then 1 else nil end,
 Start=function(configure)assert(configure(door) and configure(lock))end}
local settings=mod("UiPresentationSettings")
local barTop,barSize,sideButtons=nil,nil,{}
local barChanged=signal()
cache.HudHotbarBounds={
 Get=function()return barTop,barSize end,SideControls=function()return sideButtons end,
 Watch=function(_,callback,includeSide)
    assert(includeSide==true);local c=barChanged:Connect(callback);callback()
    return function()c:Disconnect()end
 end
}
local source, collapsed, routed, toggles=nil,false,nil,0
local infoDock={}
function infoDock:ActiveSource(provider)
 assert(provider=="fireplace")
 return source
end
function infoDock:SetToggleRouted(provider,socket,enabled)
 if enabled then
    if self:ActiveSource(provider)==socket then routed=socket end
 elseif routed==socket then routed=nil end
end
function infoDock:Toggle(provider,socket)
 if self:ActiveSource(provider)~=socket then return false end
 toggles+=1;collapsed=not collapsed
 return true
end
local actualPanelPresent=false
local infoPane=obj("Frame","InfoFixturePane")
function infoDock:Pane()return infoPane end
function infoDock:Fit()end
function infoDock:Present(provider,socket,caption,hasContent)
 assert(provider=="fireplace")
 source=if hasContent then socket else nil
 actualPanelPresent=source~=nil
end
function infoDock:Forget(socket)
 if source==socket then source=nil;actualPanelPresent=false end
 if routed==socket then routed=nil end
end
cache.FireplaceMechanicsConfig={}
cache.InformativeWindowDock={Get=function()return infoDock end}
hud.mobile.ActionShortcuts={framePx=58,offsetXPx=-10,offsetYPx=-34}
hud.mobile.Attack={framePx=103,offsetXPx=-2,offsetYPx=6}
hud.mobile.Jump={framePx=50,offsetXPx=1,offsetYPx=-8}
local lanes=mod("MobileHudLayout")
local docking=mod("WorldButtonDockLayout")
local previousSpawn=task.spawn
task.spawn=function(fn)fn()end
mod("HouseSocketPromptController").Start()
task.spawn=previousSpawn
local previousLocale=current
for _,profile in ipairs({"desktop","mobile"}) do
 settings.Preview(profile,interactionCfg())
 current=if profile=="mobile" then "ru-ru" else "en-us"
 local box=assert(playerGui:FindFirstChild("Game1HouseFeedback")):FindFirstChild("NotificationBox")
 local generic=box:FindFirstChild("Message")
 local count=#progressionFeedback
 graphicalFeedback.OnClientEvent:Fire({kind="meal_ready",itemId=45,text="untrusted fallback is ignored"})
 assert(#progressionFeedback==count+1 and progressionFeedback[count+1][1]==lang.Translate("hud.meal_ready") and progressionFeedback[count+1][2]==3 and progressionFeedback[count+1][3]==45)
 assert(not box.Visible)
 graphicalFeedback.OnClientEvent:Fire({kind="all_meals_ready",itemId=45,text="unused"})
 local summary=progressionFeedback[count+2]
 assert(#progressionFeedback==count+2 and summary.allReady and summary[2]==nil and not box.Visible)
 assert(summary[1]==(if profile=="mobile" then "Все блюда готовы!" else "All meals are ready!"))
 graphicalFeedback.OnClientEvent:Fire({kind="toast",text="Блюдо готово"})
 assert(box.Visible and generic.Text=="Блюдо готово" and #progressionFeedback==count+2)
 assert(box.Position.Y.Scale==.83 and box.Position.Y.Offset==-9 and generic.TextSize==16)
 local expiration=table.remove(delays);assert(expiration[1]==3);expiration[2]()
 assert(not box.Visible)
end
current=previousLocale
settings.Preview("mobile",interactionCfg())
local function world()
 heartbeat:Fire(.11)
 local worldGui=assert(playerGui:FindFirstChild("Game1HousePrompt"))
 local panel=assert(worldGui:FindFirstChild("Panel"))
 local primary=assert(panel:FindFirstChild("InteractionAction_E"))
 local secondary=panel:FindFirstChild("InteractionAction_F")
 return worldGui,panel,primary,secondary
end
local group,panel,primary,secondary=world()
assert(panel.Size.X.Offset==113 and primary.Size.Y.Offset==52 and panel.Position.X.Offset==-8)
assert(secondary.Position.X.Offset==0 and primary.Position.X.Offset==61 and primary.Position.Y.Offset==secondary.Position.Y.Offset)
assert(primary:FindFirstChild("HudIcon"):GetAttribute("Art")=="DoorOpen")
assert(primary:FindFirstChild("HudIcon"):FindFirstChild("Glyph")==nil)
local desktop=interactionCfg();desktop.interaction.offsetXPx=12;desktop.interaction.offsetYPx=-9
hud.desktop.WorldDoors={framePx=68,iconPct=71,frameEnabled=true,offsetXPx=99}
settings.Preview("desktop",desktop)
group,panel,primary,secondary=world()
assert(primary.Size.Y.Offset==68 and primary.Size.X.Offset==68 and secondary.Size.X.Offset==44 and secondary.Size.Y.Offset==44)
local function keyBadge(gui,k)
 local badge=assert(gui:FindFirstChild("InteractionKey_"..k))
 assert(badge.Text==k and badge.Font==Enum.Font.GothamBold and badge:GetAttribute("WorldInputPassthrough")==true and not badge.Active)
 return badge
end
local firstKey,lastKey=keyBadge(group,"E"),keyBadge(group,"F")
assert(primary.Position.X.Offset<secondary.Position.X.Offset)
assert(firstKey.Position.X.Offset+firstKey.Size.X.Offset+7==panel.Position.X.Offset+primary.Position.X.Offset)
assert(lastKey.Position.X.Offset==panel.Position.X.Offset+secondary.Position.X.Offset+secondary.Size.X.Offset+7)
assert(panel.Position.Y.Offset==screen.Y*.30-9-68/2)
assert(lastKey.Position.X.Offset+lastKey.Size.X.Offset==screen.X and keyPlayed==2)
local canvas=assert(primary:FindFirstChild("HudIcon"))
assert(canvas:GetAttribute("Frame")==true and canvas:FindFirstChild("Glyph").Size.X.Scale==.71)
primary.Activated:Fire();assert(#requests==1 and requests[1]=="E")
controls.InputBegan:Fire({KeyCode=f},false);assert(#requests==2 and requests[2]=="F")
allowed=false;primary.Activated:Fire();assert(#requests==2)
allowed=true
lock.Enabled=false;group,panel,primary,secondary=world()
assert(not secondary and not group:FindFirstChild("InteractionKey_F") and keyCancelled==2)
assert(primary.Position.X.Offset+panel.Position.X.Offset==firstKey.Position.X.Offset+firstKey.Size.X.Offset+7)
lock.Enabled=true
group,panel,primary,secondary=world()
local modalBlocker=obj("ScreenGui","OtherInteractionModal");modalBlocker.Parent=playerGui
mod("NpcModal").Show(modalBlocker)
assert(not playerGui:FindFirstChild("Game1HousePrompt"))
primary.Activated:Fire();controls.InputBegan:Fire({KeyCode=codes.E},false)
assert(#requests==2 and keyCancelled==4)
modalBlocker:Destroy()

local mobile=interactionCfg();mobile.interaction.offsetXPx=6;mobile.interaction.offsetYPx=-4
hud.mobile.WorldDoors={framePx=112,iconPct=60,frameEnabled=true}
hud.mobile.WorldLocks={framePx=44,iconPct=42,frameEnabled=true,backgroundOnly=true}
hud.mobile.WorldInteractions={framePx=63,iconPct=85,frameEnabled=false}
settings.Preview("mobile",mobile)
group,panel,primary,secondary=world()
local function mobileLayout(width,height)
 local b=assert(docking.Icons(width,height,44,112))
 assert(primary.Size.X.Offset==b.right and primary.Size.Y.Offset==b.right)
 assert(secondary.Size.X.Offset==b.left and secondary.Size.Y.Offset==b.left)
 assert(secondary.Position.X.Offset==0 and primary.Position.X.Offset==b.left+b.gap)
 assert(panel.Size.X.Offset==b.width and secondary.Position.Y.Offset==b.height-b.left)
 local at=docking.Position(UDim2.new(1,-b.x+6,1,-b.y-4),vec(1,1),width,height,b.width,b.height,true)
 assert(panel.Position.X.Offset==at.X.Offset and panel.Position.Y.Offset==at.Y.Offset)
end
mobileLayout(320,520)
screen=vec(568,320);group.AbsoluteSize=screen;mobileLayout(568,320)
canvas=assert(primary:FindFirstChild("HudIcon"))
assert(canvas:GetAttribute("Frame")==true and canvas:FindFirstChild("Glyph").Size.X.Scale==.60)
local lockArt=assert(secondary:FindFirstChild("HudIcon"))
assert(lockArt:GetAttribute("Frame")==false and lockArt:GetAttribute("Background")==true)
assert(lockArt:FindFirstChild("Glyph").Size.X.Scale==.42)
secondary.Activated:Fire();assert(#requests==3 and requests[3]=="F")
lock.Enabled=false;secondary.Activated:Fire();assert(#requests==3)
door:SetAttribute("Game1InteractionIcon","Chest")
group,panel,primary,secondary=world()
assert(secondary==nil and primary.Size.X.Offset==assert(docking.Icons(568,320,63,52)).left)
assert(primary:FindFirstChild("HudIcon"):FindFirstChild("Glyph").Size.X.Scale==.85)
door:SetAttribute("Game1InteractionIcon",nil)
group,panel,primary,secondary=world()
assert(primary.Text=="Use" and primary:FindFirstChild("HudIcon")==nil and panel.BackgroundTransparency==.06)
assert(primary.Size.Y.Offset==46)
-- Use the server-projected artwork from the canonical item and action.
-- Presentation has no fallback that silently swaps those semantic icons.
door:SetAttribute("Game1SocketDomain","campfire")
door:SetAttribute("Game1SocketName","fire_socket")
lock:SetAttribute("Game1SocketDomain","campfire")
lock:SetAttribute("Game1SocketName","fire_socket")
lock:SetAttribute("Game1InteractionIcon",nil)
lock.Enabled=true
door:SetAttribute("Game1MobileInteractionIcon",woodIcon)
lock:SetAttribute("Game1MobileInteractionIcon","Cooking")
group,panel,primary,secondary=world()
assert(primary:FindFirstChild("HudIcon"):GetAttribute("Art")==woodIcon)
assert(secondary:FindFirstChild("HudIcon"):GetAttribute("Art")=="Cooking")
assert(primary.Size.X.Offset==assert(docking.Icons(568,320,63,63)).left
    and secondary.Size.X.Offset==primary.Size.X.Offset)
door:SetAttribute("Game1MobileInteractionIcon",nil)
lock:SetAttribute("Game1MobileInteractionIcon",nil)
hud.mobile.WorldInteractions=nil;settings.Preview("mobile",mobile)
group,panel,primary,secondary=world()
assert(primary.Text=="Use" and secondary.Text=="Use" and panel.BackgroundTransparency==.06)
-- The existing chest combines a text-only action with a separate lock icon.
door:SetAttribute("Game1SocketDomain",nil)
door:SetAttribute("Game1HouseSocketName","chest_01_socket")
lock:SetAttribute("Game1SocketDomain",nil)
lock:SetAttribute("Game1HouseSocketName","chest_01_socket")
lock:SetAttribute("Game1InteractionIcon","LockClosed")
hud.mobile.WorldLocks.framePx=61
settings.Preview("mobile",mobile)
group,panel,primary,secondary=world()
assert(primary.Text=="Use" and secondary.Size.X.Offset==61 and secondary.Size.Y.Offset==61)
assert(secondary.Position.X.Scale==.5 and secondary.Position.Y.Offset<primary.Position.Y.Offset)

-- The actual reported saved split: both framed on Mobile, no Desktop overrides.
-- Studio Small Touch can report both KeyboardEnabled and MouseEnabled.
hud.desktop.WorldDoors,hud.desktop.WorldLocks,hud.desktop.WorldInteractions=nil,nil,nil
hud.mobile.WorldDoors={frameEnabled=true}
hud.mobile.WorldLocks={frameEnabled=true}
hud.mobile.WorldInteractions={frameEnabled=true}
door:SetAttribute("Game1HouseSocketName","door")
door:SetAttribute("Game1InteractionIcon","DoorClosed")
lock:SetAttribute("Game1HouseSocketName","door")
lock:SetAttribute("Game1InteractionIcon","LockOpen")
assert(controls.TouchEnabled and controls.KeyboardEnabled and controls.MouseEnabled)
guiSvc.ViewportDisplaySize=Enum.DisplaySize.Medium
settings.Preview(nil,nil)
local desktopGui
desktopGui,panel,primary,secondary=world()
assert(settings.RuntimeDevice()=="desktop" and primary:FindFirstChild("HudIcon"):FindFirstChild("Glyph")==nil)
assert(secondary:FindFirstChild("HudIcon"):FindFirstChild("Glyph")==nil)
guiSvc.ViewportDisplaySize=Enum.DisplaySize.Small
assert(desktopGui.Parent==nil and settings.RuntimeDevice()=="mobile")
group,panel,primary,secondary=world()
assert(primary:FindFirstChild("HudIcon"):GetAttribute("Frame")==true)
assert(secondary:FindFirstChild("HudIcon"):GetAttribute("Frame")==true)
assert(primary.Size.X.Offset==primary.Size.Y.Offset and secondary.Size.X.Offset==secondary.Size.Y.Offset)
assert(primary.Position.X.Offset>=secondary.Position.X.Offset+secondary.Size.X.Offset)
controls.PreferredInput=Enum.PreferredInput.KeyboardAndMouse
assert(settings.RuntimeDevice()=="mobile" and group.Parent==playerGui)
hud.mobile.WorldLocks={frameEnabled=false}
settings.Preview(nil,nil) -- isolated test fixture reload, never a setting write
group,panel,primary,secondary=world()
assert(primary:FindFirstChild("HudIcon"):GetAttribute("Frame")==true)
assert(secondary:FindFirstChild("HudIcon"):GetAttribute("Frame")==false)
settings.Preview("desktop",desktop)
group,panel,primary,secondary=world()
assert(settings.ActiveDevice()=="desktop" and settings.RuntimeDevice()=="mobile")
assert(primary:FindFirstChild("HudIcon"):FindFirstChild("Glyph")==nil)
settings.Preview(nil,nil)
group,panel,primary,secondary=world()
assert(primary:FindFirstChild("HudIcon"):GetAttribute("Frame")==true)

-- User screenshot viewport plus 740×360 check. Assert the real translated
-- button/content coordinate rectangles, not merely the dock's own result.
local controlsView=mod("HudControlView")
local function excludesCombat(width,height)
 screen=vec(width,height);group.AbsoluteSize=screen
 assert(panel.Visible and group.ScreenInsets==Enum.ScreenInsets.CoreUISafeInsets)
 local x,y=-panel.Position.X.Offset,-panel.Position.Y.Offset
 local w,h=panel.Size.X.Offset,panel.Size.Y.Offset
 assert(x>=0 and y>=0 and x+w<=width and y+h<=height)
 local hudLayout=lanes.Resolve(width,height,true)
 local function outside(key,box)
  local p=controlsView.Position(key,UDim2.fromOffset(-box.x,-box.y),true)
  local qx,qy=-p.X.Offset,-p.Y.Offset
  assert(x>=qx+box.size+10 or x+w+10<=qx or y>=qy+box.size+10 or y+h+10<=qy,
    key.." overlaps the default world dock")
 end
 outside("Attack",hudLayout.attack);outside("Jump",hudLayout.jump);outside("Aim",hudLayout.aim)
 for _,box in ipairs(hudLayout.skills) do outside("ActionShortcuts",box) end
 assert(primary.Size.X.Offset>=44 and secondary.Size.X.Offset>=44)
end
excludesCombat(739,300) -- Actual usable Core size measured in 740x360 native Play
excludesCombat(811,396) -- Actual usable Core size measured in 812x455 native Play
excludesCombat(740,360)
excludesCombat(812,455)
local x0,y0=panel.Position.X.Offset,panel.Position.Y.Offset
local firstX,secondX=primary.Position.X.Offset,secondary.Position.X.Offset
hud.mobile.WorldButtonGroup={offsetXPx=-33,offsetYPx=24}
settings.Preview(nil,nil)
group,panel,primary,secondary=world()
assert(panel.Position.X.Offset==x0-33 and panel.Position.Y.Offset==y0+24)
assert(primary.Position.X.Offset==firstX and secondary.Position.X.Offset==secondX)
hud.mobile.WorldButtonGroup={offsetXPx=300,offsetYPx=300}
settings.Preview(nil,nil)
group,panel,primary,secondary=world()
assert(panel.Position.X.Offset==0 and panel.Position.Y.Offset==0)
primary.Activated:Fire();assert(requests[#requests]=="E")
hud.desktop.WorldButtonGroup={offsetXPx=-17,offsetYPx=29}
settings.Preview("desktop",desktop)
group,panel,primary,secondary=world()
local movedLeft,movedRight=keyBadge(group,"E"),keyBadge(group,"F")
assert((movedLeft.Position.X.Offset+movedRight.Position.X.Offset+movedRight.Size.X.Offset)/2==screen.X*.75-5)
assert(panel.Position.Y.Offset+panel.Size.Y.Offset/2==screen.Y*.30+20)

-- Real canonical door descriptors at one lockable socket. The hinge
-- temporarily disables prompts, swaps Open→Closed and hides the lock,
-- then the player leaves/re-enters while the same door is still open.
local function doorCoordinates()
 if settings.ActiveDevice()=="desktop" then
  return {panel.Position.X.Offset+primary.Position.X.Offset,panel.Position.Y.Offset+primary.Position.Y.Offset,
   primary.Size.X.Offset,primary.Size.Y.Offset}
 end
 return {panel.Position.X.Scale,panel.Position.X.Offset,panel.Position.Y.Scale,panel.Position.Y.Offset,
  panel.Size.X.Offset,panel.Size.Y.Offset,primary.Position.X.Scale,primary.Position.X.Offset,primary.Position.Y.Offset,
  primary.Size.X.Scale,primary.Size.X.Offset,primary.Size.Y.Offset}
end
local function equalCoords(a,b)
 for i,v in ipairs(a) do assert(v==b[i],"door coordinate "..i.." drifted from "..v.." to "..b[i]) end
end
door:SetAttribute("Game1HouseSocketName","door_01_hinge_socket")
lock:SetAttribute("Game1HouseSocketName","door_01_hinge_socket")
hud.mobile.WorldButtonGroup={offsetXPx=-33,offsetYPx=24}
hud.mobile.WorldLocks={framePx=44,frameEnabled=true}
hud.desktop.WorldDoors={framePx=64,frameEnabled=true}
hud.desktop.WorldLocks={framePx=51,frameEnabled=true}
for _,device in ipairs({"mobile","desktop"}) do
 door.Enabled=true;lock.Enabled=true;door.ActionText="Open door";lock.ActionText="Lock door"
 door:SetAttribute("Game1InteractionIcon","DoorOpen");lock:SetAttribute("Game1InteractionIcon","LockClosed")
 settings.Preview(device,if device=="mobile" then mobile else desktop)
 group,panel,primary,secondary=world()
 local original=doorCoordinates()
 door.Enabled=false;lock.Enabled=false;heartbeat:Fire(.11)
 assert(playerGui:FindFirstChild("Game1HousePrompt")==nil)
 door.Enabled=true;door.ActionText="Close door";door:SetAttribute("Game1InteractionIcon","DoorClosed")
 group,panel,primary,secondary=world()
 assert(not secondary and primary:FindFirstChild("HudIcon"):GetAttribute("Art")=="DoorClosed")
 equalCoords(original,doorCoordinates())
 allowed=false;heartbeat:Fire(.11);assert(playerGui:FindFirstChild("Game1HousePrompt")==nil)
 allowed=true;group,panel,primary,secondary=world()
 equalCoords(original,doorCoordinates())
 primary.Activated:Fire();assert(requests[#requests]=="E")
 door.ActionText="Open door";door:SetAttribute("Game1InteractionIcon","DoorOpen");lock.Enabled=true
 group,panel,primary,secondary=world()
 assert(secondary)
 equalCoords(original,doorCoordinates())
end

-- No absent debug weapon picker is allowed to reserve the top-right lane.
-- An actually visible picker can reflow it, and disabling/destroying that
-- picker restores the stable right-side mount without re-entering the zone.
hud.mobile.WorldButtonGroup=nil
hud.mobile.WorldDoors={frameEnabled=true}
hud.mobile.WorldLocks={frameEnabled=true}
screen=vec(739,300)
settings.Preview("mobile",interactionCfg())
group,panel,primary,secondary=world()
assert(panel.Position.X.Offset<=-8 and primary.Size.X.Offset>=44 and secondary.Size.X.Offset>=44)
local stable=doorCoordinates()
local optional=obj("ScreenGui","Game1WeaponSelectionGui");optional.Enabled=true;optional.Parent=playerGui
local weapon=obj("TextButton","WeaponSlot_fixture")
weapon.Visible=true;weapon.AbsolutePosition=vec(739-148,0);weapon.AbsoluteSize=vec(148,130);weapon.Parent=optional
local weaponBounds=mod("MobileWeaponSlotBounds")
weaponBounds.Observe(optional,{only=weapon})
flush()
assert(panel.Position.X.Offset<=-8 and primary.Size.X.Offset>=44 and secondary.Size.X.Offset>=44)
local left=739+panel.Position.X.Offset-panel.Size.X.Offset
local top=300+panel.Position.Y.Offset-panel.Size.Y.Offset
assert(left+panel.Size.X.Offset+10<=739-148 or top>=140)
optional.Enabled=false;flush()
equalCoords(stable,doorCoordinates())
optional.Enabled=true;weapon.Visible=false;flush()
equalCoords(stable,doorCoordinates())
optional:Destroy();flush()
assert(#weaponBounds.Current(vec(0,0),739,300)==0)
equalCoords(stable,doorCoordinates())

-- Feed the exact installed server shutter descriptor through the real
-- presentation and registered world action, not an icon-injected fixture.
local shutter=mod("ShutterProducer")
local shutterName="window_01_shutter_01_socket"
door:SetAttribute("Game1HouseSocketName",shutterName)
lock.Enabled=false;hud.mobile.WorldInteractions=nil;hud.mobile.WorldButtonGroup=nil
local entry={sockets={[shutterName]=socket}}
local house={}
local currentCount=#requests
settings.Preview("mobile",interactionCfg())
shutter.Update(entry,house,shutterName)
group,panel,primary,secondary=world()
local function shutterCheck()
 local icon=assert(primary:FindFirstChild("HudIcon"))
 assert(icon:GetAttribute("Art")=="ShutterOpen" and primary.Text=="" and not secondary)
 assert(primary:GetAttribute("Game1InteractionTitle")==lang.FromSource(door.ActionText))
 assert(not group:FindFirstChild("ShutterActionCaption"))
 if settings.ActiveDevice()=="desktop" then
  local badge=keyBadge(group,"E")
  assert(not group:FindFirstChild("InteractionKey_F"))
  assert(badge.Position.X.Offset+badge.Size.X.Offset+7==panel.Position.X.Offset)
 else
  assert(not group:FindFirstChild("InteractionKey_E") and panel.Position.X.Offset<=-8, tostring(panel.Position.X.Offset))
  assert(panel.Size.X.Offset==primary.Size.X.Offset and primary.Position.X.Offset==0)
 end
end
shutterCheck()
local start=doorCoordinates()
primary.Activated:Fire();assert(#requests==currentCount+1 and requests[#requests]=="E")
shutter.Set(true,true,false);shutter.Update(entry,house,shutterName)
assert(not door.Enabled)
primary.Activated:Fire();heartbeat:Fire(.11)
assert(#requests==currentCount+1 and playerGui:FindFirstChild("Game1HousePrompt")==nil)
shutter.Set(true,false,true);shutter.Update(entry,house,shutterName)
group,panel,primary,secondary=world()
shutterCheck()
equalCoords(start,doorCoordinates())
allowed=false;heartbeat:Fire(.11);assert(playerGui:FindFirstChild("Game1HousePrompt")==nil)
allowed=true;group,panel,primary,secondary=world();equalCoords(start,doorCoordinates())
controls.InputBegan:Fire({KeyCode=codes.E},false);assert(#requests==currentCount+2)
hud.desktop.WorldInteractions={framePx=60,frameEnabled=true,iconPct=65}
settings.Preview("desktop",interactionCfg())
group,panel,primary,secondary=world()
shutterCheck()
assert(primary.Size.X.Offset==60 and primary:FindFirstChild("HudIcon"):GetAttribute("Frame"))
shutter.Set(false,false,true);shutter.Update(entry,house,shutterName)
heartbeat:Fire(.11);assert(playerGui:FindFirstChild("Game1HousePrompt")==nil)

-- Exact server fireplace projection + actual world prompt controller and layout.
socket.Name="fire_socket"
door:SetAttribute("Game1SocketDomain","campfire")
door:SetAttribute("Game1SocketName","fire_socket")
door:SetAttribute("Game1InteractionIcon",nil)
lock:SetAttribute("Game1SocketDomain","campfire")
lock:SetAttribute("Game1SocketName","fire_socket")
lock:SetAttribute("Game1InteractionIcon",nil)
local fireState=mod("CampfirePromptState")
local cookQueue=mod("FireplaceCookQueue")
local fire={kind="campfire",socket=socket,primaryPrompt=door,alternatePrompt=lock,
 queue=cookQueue.New(),fuelStage="empty",fuelEndsAt=0}
hud.mobile.WorldInteractions,hud.mobile.WorldButtonGroup=nil,nil
screen=vec(811,396);settings.Preview("mobile",interactionCfg())
local function noTouchCaptions(node)
 if node.Visible==false then return end
 assert(not node:IsA("TextLabel") or node.Text==nil or node.Text=="", "Unexpected world caption "..tostring(node.Name))
 for _,child in ipairs(node:GetChildren()) do noTouchCaptions(child) end
end
local function glyph(button,k)
 if settings.ActiveDevice()=="mobile" then
  assert(button.Text=="")
  noTouchCaptions(group)
 end
 local icon=assert(button:FindFirstChild("HudIcon"),button.Name.." expected "..k.." got text "..tostring(button.Text).." (fuel "..fire.fuelStage..", queue "..tostring(fire.queue.activeId)..", device "..settings.ActiveDevice()..")")
 assert(icon:GetAttribute("Art")==k)
end
source=socket;collapsed=false;fireState(fire)
group,panel,primary,secondary=world()
local function infoIcon()
 local info=assert(panel:FindFirstChild("InteractionAction_Info"));glyph(info,"Fire");assert(routed==socket)
 assert(info:GetAttribute("Game1InteractionTitle")==lang.Translate(if socket.Name=="fire_socket" then "hud.campfire" else "action.fireplace"))
 return info
end
local function potIcon()
 local pot=assert(panel:FindFirstChild("InteractionAction_Cooking"))
 glyph(pot,"Cooking")
 assert(not group:FindFirstChild("InteractionKey_Cooking"))
 local info=infoIcon()
 assert(info.Position.X.Offset+info.Size.X.Offset<pot.Position.X.Offset)
 assert(pot.Position.X.Offset+pot.Size.X.Offset==panel.Size.X.Offset)
 if settings.ActiveDevice()=="desktop" then
  local badge=keyBadge(group,"F")
  assert(panel.Position.X.Offset+pot.Position.X.Offset>=badge.Position.X.Offset+badge.Size.X.Offset+7)
 end
 return pot
end
glyph(primary,woodIcon);assert(not secondary and panel.Position.X.Offset==-8)
assert(not panel:FindFirstChild("InteractionAction_Info") and not panel:FindFirstChild("InteractionAction_Cooking")
    and not routed and not source)
assert(not group:FindFirstChild("InteractionKey_F"))
local beforeIgnition=#requests
controls.InputBegan:Fire({KeyCode=f},false)
assert(#requests==beforeIgnition and toggles==0)
primary.Activated:Fire();assert(#requests==beforeIgnition+1 and requests[#requests]=="E")
assert(primary:GetAttribute("Game1InteractionTitle")==lang.FromSource(door.ActionText))
local clickTotal=#requests
source=socket;fire.fuelStage="embers";fireState(fire);group,panel,primary,secondary=world()
glyph(primary,woodIcon);local info=infoIcon()
assert(primary.Position.X.Offset+primary.Size.X.Offset<info.Position.X.Offset)
assert(info.Position.X.Offset+info.Size.X.Offset==panel.Size.X.Offset and not group:FindFirstChild("InteractionKey_F"))
info.Activated:Fire();assert(toggles==1 and collapsed and #requests==clickTotal)
group,panel,primary,secondary=world();assert(infoIcon()==info)
info.Activated:Fire();assert(toggles==2 and not collapsed and #requests==clickTotal)

assert(door.Enabled and not secondary and not door:GetAttribute("Game1WorldInteractionAction"))
local realWoodIcon=woodIcon
woodIcon="";fireState(fire);group,panel,primary,secondary=world()
assert(door.Enabled and door:GetAttribute("Game1MobileInteractionIcon")==nil)
assert(primary.Text~="" and not primary:FindFirstChild("HudIcon"));infoIcon()
woodIcon=realWoodIcon

fire.fuelStage="fire";fire.fuelEndsAt=140;fireState(fire);group,panel,primary,secondary=world()
glyph(primary,"Cooking");info=infoIcon()
assert(not secondary and door:GetAttribute("Game1WorldInteractionAction")=="cook_menu")
assert(not panel:FindFirstChild("InteractionAction_Cooking"))
primary.Activated:Fire();assert(#openedCook==1 and openedCook[1]==socket and #requests==clickTotal)
cookQueue.Add(fire.queue,"soup",10);cookQueue.Begin(fire.queue,100)
fire.potInstance={};fire.fuelStage="empty";fireState(fire)
heartbeat:Fire(.11);group=assert(playerGui:FindFirstChild("Game1HousePrompt"));panel=assert(group:FindFirstChild("Panel"))
info=infoIcon()
local coldE=assert(panel:FindFirstChild("InteractionAction_E"))
glyph(coldE,woodIcon)
assert(not panel:FindFirstChild("InteractionAction_F"))
local mobilePot=potIcon()
local countBefore=#openedCook
for _,size in ipairs({vec(320,520),vec(660,310),vec(811,396)}) do
 screen=size;group.AbsoluteSize=screen
 local fit=assert(docking.Icons(screen.X,screen.Y,52,52,true,nil,52))
 assert(coldE.Size.X.Offset==fit.left and info.Size.X.Offset==fit.right and mobilePot.Size.X.Offset==fit.info)
 assert(fit.info>=44 and coldE.Position.X.Offset+coldE.Size.X.Offset<info.Position.X.Offset)
end
withinUse=false;mobilePot.Activated:Fire();assert(#openedCook==countBefore)
withinUse=true;mobilePot.Activated:Fire()
assert(#openedCook==countBefore+1 and openedCook[#openedCook]==socket and #requests==clickTotal)
info.Activated:Fire();assert(toggles==3 and collapsed and #requests==clickTotal)
withinUse=false;info.Activated:Fire();assert(toggles==3)
withinUse=true;allowed=false;info.Activated:Fire();assert(toggles==3)
allowed=true
source=nil;group,panel,primary,secondary=world()
assert(not panel:FindFirstChild("InteractionAction_Info") and not panel:FindFirstChild("InteractionAction_Cooking") and not routed)
glyph(primary,woodIcon)
info.Activated:Fire();mobilePot.Activated:Fire()
assert(toggles==3 and #openedCook==countBefore+1 and #requests==clickTotal)
source=socket;collapsed=true
cookQueue.Complete(fire.queue,110)
fireState(fire);group,panel,primary,secondary=world()
glyph(primary,woodIcon);potIcon()
assert(socket:GetAttribute("Game1FireplaceQueueRemainingSeconds")==0)
assert(socket:GetAttribute("Game1FireplaceQueueTotalSeconds")==10)
primary.Activated:Fire();assert(#requests==clickTotal+1 and requests[#requests]=="E")
clickTotal=#requests

-- Actual F is available on PC with the existing passive, gold badge at the
-- right of the information icon. It never uses the interaction remote.
hud.desktop.WorldInteractions,hud.desktop.WorldButtonGroup=nil,nil
screen=vec(1280,720)
settings.Preview("desktop",interactionCfg())
fire.fuelStage="fire";fireState(fire);source=socket;collapsed=true
group,panel,primary,secondary=world()
glyph(primary,"Cooking");info=infoIcon()
assert(not secondary and not group:FindFirstChild("CampfireActionCaption_E"))
local pcE,pcF=keyBadge(group,"E"),keyBadge(group,"F")
assert(primary.Position.X.Offset+primary.Size.X.Offset+7==info.Position.X.Offset)
assert(pcF.Position.X.Offset==panel.Position.X.Offset+info.Position.X.Offset+info.Size.X.Offset+7)
local function rowCenter()
 return (pcE.Position.X.Offset+pcF.Position.X.Offset+pcF.Size.X.Offset)/2,panel.Position.Y.Offset+panel.Size.Y.Offset/2
end
local cx,cy=rowCenter();assert(cx==960 and cy==216)
barTop=vec(251,577);barChanged:Fire()
local nx,ny=rowCenter();assert(nx==cx and ny==cy)
local handleCount=toggles
controls.InputBegan:Fire({KeyCode=f},false)
assert(toggles==handleCount+1 and not collapsed and #requests==clickTotal)
group,panel,primary,secondary=world();assert(infoIcon()==info)
info.Activated:Fire();assert(toggles==handleCount+2 and collapsed and #requests==clickTotal)
controls.InputBegan:Fire({KeyCode=codes.E},false)
assert(#openedCook==countBefore+2 and openedCook[#openedCook]==socket and #requests==clickTotal)
withinUse=false;controls.InputBegan:Fire({KeyCode=f},false);assert(toggles==handleCount+2)
withinUse=true

cookQueue.Add(fire.queue,"salad",10);cookQueue.Begin(fire.queue,100)
fire.fuelStage="empty";fireState(fire)
heartbeat:Fire(.11);group=assert(playerGui:FindFirstChild("Game1HousePrompt"));panel=assert(group:FindFirstChild("Panel"))
info=infoIcon();assert(keyBadge(group,"E") and keyBadge(group,"F"))
glyph(assert(panel:FindFirstChild("InteractionAction_E")),woodIcon)
local desktopPot=potIcon()
assert((keyBadge(group,"E").Position.X.Offset+panel.Position.X.Offset+desktopPot.Position.X.Offset+desktopPot.Size.X.Offset)/2==960)
controls.InputBegan:Fire({KeyCode=f},false);assert(toggles==handleCount+3 and not collapsed and #requests==clickTotal)
local beforeDesktopPot=#openedCook
desktopPot.Activated:Fire()
assert(#openedCook==beforeDesktopPot+1 and openedCook[#openedCook]==socket and #requests==clickTotal)
fire.fuelStage="fire";fireState(fire)
group,panel,primary,secondary=world();pcE,pcF=keyBadge(group,"E"),keyBadge(group,"F")
assert(not panel:FindFirstChild("InteractionAction_Cooking"))
desktopPot.Activated:Fire();assert(#openedCook==beforeDesktopPot+1)
screen=vec(640,350);group.AbsoluteSize=screen
nx,ny=rowCenter();assert(nx==480 and ny==105)
hud.desktop.WorldButtonGroup={offsetXPx=-33,offsetYPx=19}
settings.Preview("desktop",interactionCfg())
group,panel,primary,secondary=world();pcE,pcF=keyBadge(group,"E"),keyBadge(group,"F")
nx,ny=rowCenter();assert(nx==447 and ny==124)
hud.desktop.WorldButtonGroup={offsetXPx=300,offsetYPx=-300}
settings.Preview("desktop",interactionCfg())
group,panel,primary,secondary=world();pcF=keyBadge(group,"F")
assert(pcF.Position.X.Offset+pcF.Size.X.Offset<=640 and panel.Position.Y.Offset==0)

-- Real server F wins even if a stale information source exists.
lock.Enabled=true;group,panel,primary,secondary=world()
assert(secondary and not panel:FindFirstChild("InteractionAction_Info") and not panel:FindFirstChild("InteractionAction_Cooking") and not routed)
controls.InputBegan:Fire({KeyCode=f},false);assert(#requests==clickTotal+1 and requests[#requests]=="F")
clickTotal=#requests
fireState(fire)

-- The same authoritative fuel and local fire-status policy applies to the house.
socket.Name="fireplace_01_socket"
door:SetAttribute("Game1SocketDomain",nil)
door:SetAttribute("Game1HouseSocketName","fireplace_01_socket")
lock:SetAttribute("Game1SocketDomain",nil)
lock:SetAttribute("Game1HouseSocketName","fireplace_01_socket")
screen=vec(811,396);settings.Preview("mobile",interactionCfg())
fire.kind="house";fire.fuelStage="embers";fireState(fire)
group,panel,primary,secondary=world();glyph(primary,woodIcon);potIcon()
fire.fuelStage="firewood";fireState(fire)
group,panel,primary,secondary=world();glyph(primary,"Cooking");infoIcon()
assert(primary:GetAttribute("Game1InteractionTitle")==lang.FromSource(door.ActionText))
settings.Preview("desktop",interactionCfg())
group,panel,primary,secondary=world();glyph(primary,"Cooking");infoIcon();keyBadge(group,"E");keyBadge(group,"F")
local n=#openedCook
assert(not secondary);primary.Activated:Fire()
assert(#openedCook==n+1 and openedCook[#openedCook]==socket and #requests==clickTotal)

-- Start the actual status presenter alongside the routed world buttons.
-- Test post-fire pot-only status, then a fully empty fireplace while the old
-- button is still in the last rendered frame; neither fallback nor F survives.
mod("HouseFireplaceController").Start()
fire.fuelStage="empty";fire.potInstance={};fireState(fire)
heartbeat:Fire(.11)
group,panel,primary,secondary=world();glyph(primary,woodIcon);info=infoIcon()
local lastPot=potIcon()
assert(actualPanelPresent and source==socket)
local lastToggle=toggles
fire.potInstance=nil;cookQueue.Clear(fire.queue);fireState(fire)
-- A stale dish label cannot create a pot or retain F on an empty socket.
socket:SetAttribute("Game1FireplaceCookState","ready")
lastPot.Activated:Fire();assert(#openedCook==n+1)
info.Activated:Fire()
controls.InputBegan:Fire({KeyCode=f},false)
assert(toggles==lastToggle and #requests==clickTotal and not source and not actualPanelPresent)
group,panel,primary,secondary=world()
assert(not panel:FindFirstChild("InteractionAction_Info") and not panel:FindFirstChild("InteractionAction_Cooking")
 and not group:FindFirstChild("InteractionKey_F") and not routed)
glyph(primary,woodIcon)
primary.Activated:Fire();assert(#requests==clickTotal+1 and requests[#requests]=="E")
clickTotal=#requests
fire.fuelStage="embers";fireState(fire);heartbeat:Fire(.11)
group,panel,primary,secondary=world()
glyph(primary,woodIcon);infoIcon();assert(actualPanelPresent)
fire.fuelStage="firewood";fireState(fire)
socket.Name="windmill_door_handle_socket"
group,panel,primary,secondary=world()
assert(not panel:FindFirstChild("InteractionAction_Info"))
primary.Activated:Fire()
assert(#openedCook==n+1 and #requests==clickTotal)
-- Opening inventory removes world hit targets immediately; a queued click/F from
-- the old row cannot toggle or interact, and reopening uses only the new F/Fire action.
socket.Name="fireplace_01_socket"
source=socket
fire.fuelStage="embers";fireState(fire)
for _,profile in ipairs({"desktop","mobile"}) do
 settings.Preview(profile,interactionCfg())
 group,panel,primary,secondary=world()
 local main,fireButton=primary,infoIcon()
 local count,remoteCount=toggles,#requests
 local function hit(button)
  if profile=="desktop" then controls.InputBegan:Fire({KeyCode=f},false)
  else button.Activated:Fire() end
 end
 collapsed=false
 hit(fireButton);assert(toggles==count+1 and collapsed)
 playerGui:SetAttribute("Game1InventoryInputBlocked",true)
 assert(not playerGui:FindFirstChild("Game1HousePrompt") and not routed)
 hit(fireButton);fireButton.Activated:Fire();main.Activated:Fire()
 assert(toggles==count+1 and #requests==remoteCount and collapsed)
 heartbeat:Fire(.11);assert(not playerGui:FindFirstChild("Game1HousePrompt"))
 playerGui:SetAttribute("Game1InventoryInputBlocked",nil)
 group=assert(playerGui:FindFirstChild("Game1HousePrompt"));panel=assert(group:FindFirstChild("Panel"))
 local currentInfo=infoIcon()
 assert(currentInfo~=fireButton and collapsed)
 hit(currentInfo);assert(toggles==count+2 and not collapsed and #requests==remoteCount)
end
return true`].join('\n');
 try{assert.deepEqual(await vm.loadstring(source,'npc-prompt-presentation',true)(),[true]);}catch(e){const line=Number(String(e).match(/:(\d+):/)?.[1]);if(line)console.error(source.split('\n').slice(line-4,line+3).join('\n'));throw e;}
 console.log('PASS: authored NPC prompt sizing and native input; independent world actions; mobile lanes, PC passive E/F pulse plus unbound cold pot, wood/fire distinction, cook menu authority');
} finally {vm.destroy();}
