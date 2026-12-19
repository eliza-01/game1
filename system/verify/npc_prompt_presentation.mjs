// Drives the actual NPC Bind, prompt controller and billboard via engine doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url);
const {resolve}=await import('node:path');
const read=p=>{try{return readFileSync(new URL(p,root),'utf8')}catch(e){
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
};
const vm=await LuauState.createAsync();
try {
 const source=[
`local function signal()
 local callbacks={}
 local function connect(_,f) callbacks[f]=true;return {Disconnect=function()callbacks[f]=nil end}end
 return {Connect=connect,Once=function(self,f)local c;c=connect(self,function(...)c.Disconnect();f(...)end);return c end,
 Fire=function(_,...) for fn in pairs(table.clone(callbacks)) do fn(...) end end}
end
local vmt={__sub=function(a,b)return {Magnitude=math.abs(a.X-b.X)}end}
local function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},vmt)end
local Vector2={new=vec}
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
 local p={Name=name,Activated=signal(),InputBegan=signal(),InputEnded=signal(),Destroying=signal(),Triggered=signal(),
  KeyboardKeyCode=codes.E,GamepadKeyCode=codes.ButtonX,ClickablePrompt=true,HoldDuration=0,Style="Default"}
 local children,signals,attrs={}, {},{}
 local o={}
 function o:IsA(k)return kind==k end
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
 return setmetatable(o,{__index=p,__newindex=function(_,key,v)
  if key=="Parent" then if p.Parent then p.Parent:_drop(o)end;p.Parent=v;if v then v:_add(o)end
  else local changed=p[key]~=v;p[key]=v;if changed then o:GetPropertyChangedSignal(key):Fire() end end
 end})
end
local Instance={new=obj}
local workspace=obj("Workspace","workspace")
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
controls.InputEnded=signal();controls.InputChanged=signal();controls.WindowFocusReleased=signal();controls.KeyboardEnabled=true;controls.TouchEnabled=true;controls.MouseEnabled=true
controls.PreferredInput=Enum.PreferredInput.KeyboardAndMouse
function controls:GetStringForKeyCode(k)return k.Name end
function controls:GetFocusedTextBox()return nil end
local guiSvc=obj("GuiService","GuiService");guiSvc.MenuIsOpen=false;guiSvc.ViewportDisplaySize=Enum.DisplaySize.Medium
local tweens=0
local TweenInfo={new=function(seconds)return seconds end}
local TS={Create=function(_,fill,timing,target)
 assert(timing==.75)
 return {Play=function()tweens+=1;fill.Size=target.Size end,Cancel=function()end}
end}
local function node(n)return {Name=n,WaitForChild=function(_,key)return node(key)end}end
local RS=node("ReplicatedStorage")
local game={GetService=function(_,k)return ({Players=Players,ReplicatedStorage=RS,ProximityPromptService=promptSvc,CollectionService=Collection,
 UserInputService=controls,GuiService=guiSvc,TweenService=TS})[k]end}
local deferred={};local task={defer=function(fn)table.insert(deferred,fn)end}
local function flush()local q=deferred;deferred={};for _,fn in ipairs(q)do fn()end end
local script={Parent=node("Npc")};script.Parent.Parent=node("Client")
local modules={}
local current="ru-ru";local lang={Changed=signal()}
local strings={["quests.talk"]={"Поговорить","Talk"},["quests.ron"]={"Рон","Ron"},["quests.jimm"]={"Джимм","Jimm"},["quests.trade"]={"Обмен","Trade"}}
function lang.Has(k)return strings[k]~=nil end
function lang.Translate(k)return strings[k][if current=="ru-ru" then 1 else 2] end
local art={}
local cache={LanguageState=lang,HudIcons={Mount=function(p,k,color)art[#art+1]={key=k,color=color};p:SetAttribute("Icon",k)end},
 UiInputGuard={IsWorldSuspended=function()return playerGui:GetAttribute("Game1InventoryInputBlocked")==true end}}
local function require(ref)local name=ref.Name;if not cache[name] then cache[name]=assert(modules[name],name)()end;return cache[name]end`,
 ...Object.entries(modules).map(([name,path])=>'modules.'+name+'=function()\n'+read(path)+'\nend'),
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
return true`].join('\n');
 assert.deepEqual(await vm.loadstring(source,'npc-prompt-presentation',true)(),[true]);
 console.log('PASS: shared NPC bind + custom billboard, touch, E/gamepad, localization, nearest, hold release/hide/respawn, preserved range/combat gates and non-NPC prompts.');
} finally {vm.destroy();}
