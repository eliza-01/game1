// Drive the real desktop inventory entry point with Roblox GUI/input doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url);
const read=p=>{
 try {return readFileSync(new URL(p,root),'utf8');} catch(e) {
  if(!process.env.GAME1_QUEST_BASE_ROOT||e.code!=='ENOENT')throw e;
  return readFileSync(resolve(process.env.GAME1_QUEST_BASE_ROOT,p),'utf8');
 }
};
const copy=JSON.parse(read('assets/manifests/game-localization.json')).groups.hud;
const locales=['ru-ru','en-us','de-de'].map(locale=>
 '['+JSON.stringify(locale)+']={'+['all','gear','materials','keys'].map(id=>{
  const key='hud.inventory_'+id;
  return '['+JSON.stringify(key)+']='+JSON.stringify(copy[key].translations[locale]);
 }).join(',')+'}').join(',');
const modules={MobileInputController:'src/client/character/MobileInputController.luau',MobileActionTouches:'src/client/character/mobile/MobileActionTouches.luau',MobileActionRegistry:'src/client/character/mobile/MobileActionRegistry.luau',WindowHeaderDrag:'src/client/WindowHeaderDrag.luau',InventorySocialList:'src/client/inventory/InventorySocialList.luau',UiInputMode:'src/client/UiInputMode.luau',UiInputGuard:'src/client/UiInputGuard.luau',WalletHud:'src/client/combat/WalletHud.luau',HudButtonTheme:'src/client/HudButtonTheme.luau',GameOptions:'src/shared/GameOptions.luau',HudControlView:'src/client/HudControlView.luau',HudCornerLayout:'src/client/HudCornerLayout.luau',MobileHudLayout:'src/client/character/mobile/MobileHudLayout.luau',SettingsLauncherView:'src/client/localization/SettingsLauncherView.luau',MobileLayout:'src/client/character/mobile/MobileLayout.luau',MobileControlsView:'src/client/character/mobile/MobileControlsView.luau',
 WeaponUpgradeModal:'src/client/inventory/WeaponUpgradeModal.luau',InventoryItemPopup:'src/client/inventory/InventoryItemPopup.luau',HudIcons:'src/client/HudIcons.luau',DevInventoryConfig:'src/shared/inventory/DevInventoryConfig.luau',
 ItemGrade:'src/shared/items/ItemGrade.luau',ItemGradeBadge:'src/client/inventory/ItemGradeBadge.luau',ItemQuantity:'src/client/inventory/ItemQuantity.luau',InventorySlotVisual:'src/client/inventory/InventorySlotVisual.luau',SkillCooldownOverlay:'src/client/inventory/SkillCooldownOverlay.luau',SkillClient:'src/client/inventory/SkillClient.luau',InventoryPanel:'src/client/inventory/InventoryPanel.luau',
 MobileNavigationMenu:'src/client/inventory/MobileNavigationMenu.luau',InventoryKeyList:'src/client/inventory/InventoryKeyList.luau',DevInventoryView:'src/client/inventory/DevInventoryView.luau',
 HotbarBindings:'src/client/inventory/HotbarBindings.luau',DevInventoryController:'src/client/inventory/DevInventoryController.luau'};
const vm=await LuauState.createAsync();
const pre=`
local function sig()
 local funcs={}
 local function connect(_,f) funcs[f]=true; return {Disconnect=function()funcs[f]=nil end}end
 return {Connect=connect,Once=connect,Fire=function(_,...) for f in table.clone(funcs) do f(...) end end}
end
local Vector2={}
local vec={__sub=function(a,b)return Vector2.new(a.X-b.X,a.Y-b.Y)end,
 __div=function(a,b)return Vector2.new(a.X/b,a.Y/b)end,
 __mul=function(a,b)return Vector2.new(a.X*b,a.Y*b)end,
 __index=function(a,k) if k=="Unit" then return if a.Magnitude>0 then a/a.Magnitude else a end end}
Vector2.new=function(x,y)return setmetatable({X=x,Y=y,Magnitude=math.sqrt(x*x+y*y)},vec)end
Vector2.zero=Vector2.new(0,0)
local UDim={new=function(s,o)return {Scale=s,Offset=o}end}
local UDim2={new=function(sx,ox,sy,oy)return {X=UDim.new(sx,ox),Y=UDim.new(sy,oy)}end}
UDim2.fromScale=function(x,y)return UDim2.new(x,0,y,0)end
UDim2.fromOffset=function(x,y)return UDim2.new(0,x,0,y)end
local function color(r,g,b)return string.format("%02x%02x%02x",r,g,b)end
local Color3={fromRGB=color,new=color}
local NumberSequence={new=function(points)return points end}
local NumberSequenceKeypoint={new=function(time,value)return {Time=time,Value=value} end}
local codes={};for i,name in ipairs({"One","Two","Three","Four","Five","Six","Seven","Eight","Nine","Zero"})do
 codes[name]={Name=name,Value=48+(i%10)}
end
local function enum()return setmetatable({},{__index=function(_,k)return k end})end
local Enum=setmetatable({KeyCode=codes,ContextActionPriority={High={Value=3000}}},{__index=function(_,k)local e=enum();return e end})
local width,height=1280,900
local imageLoaded=true
local function object(kind)
 local props={ClassName=kind,Enabled=true,Visible=true,AbsolutePosition=Vector2.zero,ZIndex=1,IsLoaded=imageLoaded,InputBegan=sig(),MouseEnter=sig(),MouseLeave=sig(),Activated=sig(),Destroying=sig(),ChildAdded=sig(),ChildRemoved=sig()}
 local children,attributes,signals={},{},{}
 local o={}
 local function signal(key)
  if not signals[key] then signals[key]=sig() end
  return signals[key]
 end
 function o:FindFirstChild(name) for _,v in children do if v.Name==name then return v end end end
 function o:WaitForChild(name) return self:FindFirstChild(name) end
 function o:GetChildren()return table.clone(children)end
 function o:GetDescendants()
  local all={}
  local function visit(root)
   for _,child in ipairs(root:GetChildren())do table.insert(all,child);visit(child)end
  end
  visit(self);return all
 end
 function o:GetAttribute(name)return attributes[name]end
 function o:SetAttribute(name,value)if attributes[name]~=value then attributes[name]=value;signal('attribute:'..name):Fire()end end
 function o:IsA(k)
  local button=kind=="TextButton" or kind=="ImageButton"
  return kind==k or k=="GuiButton" and button or k=="GuiObject" and (button or kind=="Frame" or kind=="TextLabel" or kind=="ImageLabel" or kind=="ScrollingFrame")
 end
 function o:FindFirstChildOfClass(k)for _,child in ipairs(children)do if child:IsA(k) then return child end end end
 function o:GetPropertyChangedSignal(key)return signal(key)end
 function o:GetAttributeChangedSignal(key)return signal('attribute:'..key)end
 function o:Destroy()
  props.Destroying:Fire();for _,c in table.clone(children)do c:Destroy()end;o.Parent=nil
 end
 function o:_Add(child)children[#children+1]=child;props.ChildAdded:Fire(child) end
 function o:_Delete(child)local i=table.find(children,child);if i then table.remove(children,i);props.ChildRemoved:Fire(child) end end
 if kind=="BindableEvent" then props.Event=sig();function o:Fire(...) props.Event:Fire(...) end end
 return setmetatable(o,{__index=function(_,k)
  if k=="AbsoluteSize" and kind=="ScreenGui" then return Vector2.new(width,height) end
  if k=="AbsoluteSize" and props[k]==nil then
   return if props.Size then Vector2.new(props.Size.X.Offset,props.Size.Y.Offset) else Vector2.zero
  end
  return props[k]
 end,__newindex=function(_,k,v)
  if k=="Parent" then
   if props.Parent then props.Parent:_Delete(o) end
   props.Parent=v;if v then v:_Add(o)end
  else props[k]=v end
 end})
end
local Instance={new=object}
local workspace={}
local function node(name)
 return {Name=name,WaitForChild=function(_,key)return node(key) end,FindFirstChild=function(_,key)
  if name=="Game1Shared" and key=="skills" then return node(key) end
  if name=="skills" and key=="SkillCatalog" then return {Name=key,IsA=function(_,kind)return kind=="ModuleScript"end} end
  return nil
 end}
end
local ui=object("PlayerGui");local headerHits={}
function ui:GetGuiObjectsAtPosition()return headerHits end
local wallet=object("ScreenGui");wallet.DisplayOrder=20;wallet.Parent=ui
local plate=object("Frame");plate.AbsoluteSize=Vector2.new(150,56);plate.Parent=wallet
local coin=object("Frame");coin.Parent=plate
local character=object("Model");character:SetAttribute("LifeState","Alive");character:SetAttribute("Level",1)
local player=object("Player");ui.Name="PlayerGui";ui.Parent=player;player.Character=character;player.CharacterAdded=sig();player.CharacterRemoving=sig()
local Players={LocalPlayer=player}
local inputSignals={}
local Input={TouchEnabled=false,KeyboardEnabled=true,MouseEnabled=true,PreferredInput=Enum.PreferredInput.KeyboardAndMouse,InputChanged=sig(),InputEnded=sig(),WindowFocusReleased=sig(),
 GetFocusedTextBox=function()return nil end,GetStringForKeyCode=function(_,code)return if code==codes.One then "é" else string.char(code.Value) end}
function Input:GetPropertyChangedSignal(key)
 if not inputSignals[key] then inputSignals[key]=sig() end
 return inputSignals[key]
end
local Actions={}
function Actions:BindActionAtPriority(name,callback,createTouch,priority,...)
 self.callback=callback;self.keys={...};assert(createTouch==false and priority==3001)
end
function Actions:UnbindAction()end
local GuiService={MenuIsOpen=false,ViewportDisplaySize=Enum.DisplaySize.Medium,TopbarInset={Height=58}}
local testSafe
function GuiService:GetInsetArea(requested)
 local core=testSafe or {Min=Vector2.zero,Max=Vector2.new(width,height)}
 if requested==Enum.ScreenInsets.CoreUISafeInsets then return core end
 if requested==Enum.ScreenInsets.DeviceSafeInsets then return core.Device or core end
 if requested==Enum.ScreenInsets.None then return core.Screen or core.Device or core end
 error("mobile inventory must not depend on transient TopbarSafeInsets during startup")
end
local guiSignals={}
function GuiService:GetPropertyChangedSignal(key)
 if not guiSignals[key] then guiSignals[key]=sig() end
 return guiSignals[key]
end
local TextService={GetTextSize=function(_,text,size,_,bounds)
 local w=math.ceil((utf8.len(text) or #text)*size*.62)
 local maxW=if bounds then math.max(1,bounds.X) else 10000
 return Vector2.new(math.min(w,maxW),math.ceil(size*1.04)*math.max(1,math.ceil(w/maxW)))
end}
local revision=1
local rows={
 {slot=1,itemId=200,slug="sample_axe",name="Test Axe",iconKey="sample_art",quantity=1,kind="tool",weaponType="axe",instanceId="modern-axe",equippable=true},
 {slot=2,itemId=61,slug="gold",name="Gold",iconKey="Coins",quantity=1000000,kind="currency"},
 {slot=3,itemId=201,slug="blank_tool",name="Missing design",iconKey="",quantity=1,kind="tool",weaponType="sword",instanceId="blank-tool",equippable=true},
 {slot=4,itemId=202,slug="test_bow",name="Bow",iconKey="sample_art",quantity=1,kind="weapon",weaponType="bow",instanceId="bow",equippable=true},
 {slot=5,itemId=203,slug="test_pair",name="Pair",iconKey="sample_art",quantity=1,kind="weapon",weaponType="dualswords",instanceId="pair",equippable=true},
 {slot=6,itemId=204,slug="food",name="Meal",iconKey="sample_art",quantity=2,kind="material",consumable=true},
 {slot=7,itemId=200,slug="sample_axe",name="Other Axe",iconKey="sample_art",quantity=1,kind="tool",weaponType="axe",instanceId="other-axe",equippable=true},
 {slot=8,itemId=205,slug="test_bigsword",name="Bigsword",iconKey="sample_art",quantity=1,kind="weapon",weaponType="bigsword",instanceId="two-handed",equippable=true},
}
local changes=object("RemoteEvent");changes.OnClientEvent=sig();changes.Name="ItemInventoryChanged"
local get=object("RemoteFunction");get.Name="GetItemInventory";get:SetAttribute("InventoryMode","session_owned")
function get:InvokeServer()return {enabled=true,ready=true,items=rows,revision=revision,keys={
 {kind="door",ownerName="Test owner",plotIndex=3},{kind="chest",ownerName="Test owner",plotIndex=3},
}}end
local equipped={}
local use=object("RemoteFunction");use.Name="UseOwnedInventoryItem"
local deferCommit,fail,nextLoadout,expectedLast,replacement=false,false,nil,nil,nil
local function commit(id)
 local hands=({["modern-axe"]="right",["blank-tool"]="right",bow="both_left",pair="both_right",["two-handed"]="both_left",["other-axe"]="right"})[id]
 character:SetAttribute("EquippedWeaponHands",hands)
 character:SetAttribute("EquippedItemInstanceId",if id=="" then nil else id)
end
function use:InvokeServer(id,avatar,expected)
 assert(avatar==character);equipped[#equipped+1]=id;expectedLast=expected
 if id=="armor-instance" then character:SetAttribute("EquippedArmorInstanceId",id);return {ok=true} end
 if id=="" and expected=="armor-instance" and character:GetAttribute("EquippedArmorInstanceId")==expected then character:SetAttribute("EquippedArmorInstanceId",nil);return {ok=true} end
 if replacement then local id=replacement;replacement=nil;commit(id) end
 if expected and expected~=character:GetAttribute("EquippedItemInstanceId") then return {ok=false,error="equipment_changed"} end
 if fail then return {ok=false,error="equip_failed"} end
 if deferCommit then nextLoadout=id else commit(id) end
 return {ok=true}
end
local consume=object("RemoteFunction");consume.Name="ConsumeInventoryItem"
local eaten=0
function consume:InvokeServer(id,seen,avatar)
 assert(id==204 and seen==revision and avatar==character)
 eaten+=1;rows[6].quantity-=1;revision+=1
 changes.OnClientEvent:Fire({items=rows,revision=revision})
 return {ok=true}
end
local remotes=object("Folder");get.Parent=remotes;use.Parent=remotes;consume.Parent=remotes;changes.Parent=remotes
remotes.ChildAdded,remotes.ChildRemoved=sig(),sig()
local upgradeRemote=object("RemoteFunction");upgradeRemote.Name="UpgradeOwnedWeapon";upgradeRemote.Parent=remotes
local upgradeCalls=0
function upgradeRemote:InvokeServer(id,seen,avatar,scroll)
 assert(id=="bow" and seen==revision and avatar==character and scroll==94)
 upgradeCalls+=1
 rows[4].upgradeRank=if upgradeCalls==1 then 3 else 2
 rows[9].quantity-=1;rows[4].upgradeScrollCount=rows[9].quantity;revision+=1
 changes.OnClientEvent:Fire({items=rows,revision=revision})
 return {ok=true,rank=rows[4].upgradeRank,success=upgradeCalls==1}
end
local skillEvent=object("RemoteEvent");skillEvent.Name="SkillState";skillEvent.OnClientEvent=sig();skillEvent.Parent=remotes
local skillRequest=object("RemoteEvent");skillRequest.Name="SkillRequest";skillRequest.Parent=remotes
function skillRequest:FireServer(...)self.last=table.pack(...) end
local skillSnapshot=object("RemoteFunction");skillSnapshot.Name="SkillSnapshot";skillSnapshot.Parent=remotes
local skillDeadlines={}
function skillSnapshot:InvokeServer()return {ready=true,skills={"town_teleport","house_teleport"},cooldowns=table.clone(skillDeadlines)} end
local function skillPacket(status,id,serial,fields)
 local packet={status=status,skillId=id,serial=serial}
 for key,value in pairs(fields or {})do packet[key]=value end
 if packet.cooldownEndsAt then skillDeadlines[id]=packet.cooldownEndsAt end
 skillEvent.OnClientEvent:Fire(packet)
end
local ReplicatedStorage={WaitForChild=function(_,key)return if key=="Game1Remotes" then remotes else node(key)end}
local ContentProvider={PreloadAsync=function()end,GetAssetFetchStatus=function()return "Success"end}
-- Fixture globals avoid exhausting registers in this combined Luau harness.
tweens={}
TweenInfo={new=function(time,style,direction,repeatCount)
 return {time=time,style=style,direction=direction,repeatCount=repeatCount}
end}
TweenService={Create=function(_,target,info,goal)
 local value={target=target,info=info,goal=goal}
 function value:Play() self.playing=true end
 function value:Cancel() self.playing=false;self.cancelled=true end
 function value:Destroy() self.destroyed=true end
 table.insert(tweens,value)
 return value
end}
local game={GetService=function(_,key)return ({Players=Players,UserInputService=Input,ContextActionService=Actions,RunService={IsStudio=function()return true end},
 GuiService=GuiService,TextService=TextService,ReplicatedStorage=ReplicatedStorage,ContentProvider=ContentProvider,Workspace=workspace,TweenService=TweenService})[key]end}
local time,timers=0,{}
workspace.GetServerTimeNow=function()return time end
local os={clock=function()return time end}
local task={spawn=function(fn)fn()end,delay=function(seconds,fn)timers[#timers+1]={at=time+seconds,run=fn}end}
local function advance(dt)
 time+=dt
 local previous=timers;timers={}
 for _,timer in ipairs(previous)do if timer.at<=time then timer.run() else timers[#timers+1]=timer end end
end
local function warn(_)end
local script={Parent=node("Inventory")};script.Parent.Parent=node("Client");script.Parent.Parent.Parent=node("ClientRoot")
local defs={}
local sprites={};for _,name in {"InventoryToggle","Coins","HouseKey","ChestKey","GearHead","GearShoulders","GearUpper","GearGloves","GearLower","GearBoots","Attack","Aim","Jump","QuestToggle","SkillsToggle","Settings"}do sprites[name]=name end
local rects={};for _,name in pairs(sprites)do rects[name]={0,0,20,20} end
rects["frame.badge"]={768,256,128,128}
rects["button.emotes"]={384,256,128,128}
local locale="ru-ru"
local tabNames={${locales}}
local journalOpens=0
local profiles={desktop={},mobile={}}
local cache={GameOptionsRegistry={hudControls=profiles},HealthUiSettings={
 Current=function() return {screen={enabled=true,width=214}} end, Changed=function() return {Disconnect=function() end} end},SkillCatalog={skills={
 {id="town_teleport",iconKey="skill.town_teleport",name={["en-us"]="Town Teleport"},cooldownMs=30000},
 {id="house_teleport",iconKey="skill.house_teleport",name={["en-us"]="House Teleport"},cooldownMs=8000},
}},QuestJournalController={Open=function()journalOpens+=1 end},CharacterAnimationController={PlaySocial=function(slot) lastEmote=slot;return true end},ItemCatalog={Get=function(id)return if id==204 then {description="Restores health",maxStack=200} elseif id==76 then {slug="fish_herring",kind="material",maxStack=100} elseif id==202 then {slug="test_bow",kind="weapon",maxStack=1,balanceId="long-grade"} elseif id>=200 and id<=205 then {maxStack=1} else nil end},
 Balance={Weapon=function(id)return if id=="long-grade" then {level=75} else nil end,Grade={ForLevel=function(level)assert(level==75);return "SSS+" end}},
 ItemRarity={DefinedColor=function(item)return if item and (item.slug=="fish_herring" or item.slug=="test_bow") then Color3.fromRGB(88,155,245) else nil end,DefinedTier=function(item)return if item and (item.slug=="fish_herring" or item.slug=="test_bow") then "rare" else nil end,Color=function()return Color3.fromRGB(88,155,245)end},LanguageState={Translate=function(key)return if key=="items.blank_tool" then "Имя предмета" else (tabNames[locale] and tabNames[locale][key]) or key end,
 Has=function(key)return key=="items.blank_tool"end,Current=function()return locale end,Changed=sig()},
 HudIconArt={GearAmulet={{4,3,7,12,12,16,17,12,20,3}},GearRing={{12,3,20,9,18,18,6,18,4,9,12,3}},HotbarPage={{4,10,8,6,12,4,17,6,20,9}},DefaultSprites=sprites,Bindings={sample_art={Image="rbxassetid://777",Rect={4,2,60,30}},
 Coins={Image="rbxassetid://779",Rect={28,21,60,30}},Aim={Image="rbxassetid://779",Rect={192,256,128,128}},
   Settings={Image="rbxassetid://101433200748201",Rect={384,256,128,128}},
 ["skill.town_teleport"]={Image="rbxassetid://778",Rect={4,8,32,32}},["skill.house_teleport"]={Image="rbxassetid://778",Rect={40,8,32,32}}},Atlas={Image="rbxassetid://777",Sprites=rects}},
 HudPressFeedback={Bind=function()end},WeaponSelectionConfig={Enabled=true,HotbarCooldownSeconds=0},PublishedDebugAccess={ClientAllowed=function()return true end}}
local function require(ref)
 local name=ref.Name
 if not cache[name] then cache[name]=assert(defs[name],name)() end
 return cache[name]
end
`;
const post=`
local function mod(name)return require({Name=name})end
local realBindings=mod("HotbarBindings")
local bindings
cache.HotbarBindings={Identity=realBindings.Identity,Create=function(...)bindings=realBindings.Create(...);return bindings end}
mod("DevInventoryController").Attach(wallet,plate,coin)
assert(wallet:GetAttribute("DevInventoryState")=="ready" and #Actions.keys==10 and Actions.keys[1]==codes.One and Actions.keys[10]==codes.Zero)
assert(bindings.Assign(1,1) and bindings.Assign(2,3) and bindings.Assign(3,2));bindings.Clear(3)
local skillRow={slug="town_teleport",skillId="town_teleport",iconKey="skill.town_teleport"}
assert(bindings.AssignSkill(3,skillRow) and bindings.BoundItem(3)==skillRow)
assert(bindings.Move(3,4) and bindings.BoundItem(4)==skillRow)
bindings.Clear(4);assert(bindings.BoundItem(4)==nil)
revision=2;changes.OnClientEvent:Fire({items=rows,revision=revision})
local gui=assert(ui:FindFirstChild("Game1DevInventory"));local panel=assert(gui:FindFirstChild("InventoryPanel"))
local desktopQuest=assert(gui:FindFirstChild("QuestToggle"))
local desktopBag=assert(gui:FindFirstChild("InventoryToggle"))
assert(desktopQuest.Visible and not panel:FindFirstChild("QuestToggleMobile"))
assert(desktopQuest.Position.X.Offset==desktopBag.Position.X.Offset
 and desktopQuest.Position.Y.Offset+desktopQuest.Size.Y.Offset < desktopBag.Position.Y.Offset)
desktopQuest.Activated:Fire();assert(journalOpens==1)
local bag=assert(panel:FindFirstChild("Inventory"):FindFirstChild("ItemGrid"));local bar=assert(gui:FindFirstChild("Hotbar"));local all=assert(panel:FindFirstChild("Tab_all"))
local function item(i)return assert(bag:FindFirstChild("Item"..i))end
local function key(i)return assert(assert(bar:FindFirstChild("Shortcut"..i)):FindFirstChild("ShortcutKey"))end
local function amount(i)return assert(item(i):FindFirstChild("ItemCount"))end
local function stepWidth(w)
 width=w; gui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
end
assert(key(1).Text=="é" and key(2).Text=="2" and key(10).Text=="0" and key(10).Visible)
assert(amount(1).Text=="" and not amount(1).Visible and amount(2).Text=="1000000" and amount(2).Visible and amount(3).Text=="" and not amount(3).Visible)
assert(amount(6).TextSize==33 and amount(2).TextSize<33 and key(1).TextSize==20 and key(2).TextSize==20)
local function cornerBadge(badge, slot)
 assert(badge.AnchorPoint.X==1 and badge.AnchorPoint.Y==1)
 assert(badge.Position.X.Scale==1 and badge.Position.Y.Scale==1 and badge.Position.X.Offset==0 and badge.Position.Y.Offset==0)
 assert(badge.TextXAlignment==Enum.TextXAlignment.Right and badge.TextYAlignment==Enum.TextYAlignment.Bottom)
 local accent=mod("InventoryPanel").AccentStyle
 assert(badge.BackgroundTransparency==1 and badge.TextColor3==accent.Background and badge.TextStrokeColor3==accent.Text)
 assert(badge.Font==Enum.Font.BuilderSansExtraBold and badge.Active==false and badge.Size.X.Offset<=slot.Size.X.Offset)
end
for _,i in {2,6}do cornerBadge(amount(i),item(i)) end
for _,i in {1,2,10}do cornerBadge(key(i),assert(bar:FindFirstChild("Shortcut"..i))) end
local hot1=assert(bar:FindFirstChild("Shortcut1"));local hot2=assert(bar:FindFirstChild("Shortcut2"));local hot10=assert(bar:FindFirstChild("Shortcut10"))
assert(hot1.Text=="" and hot2.Text=="" and not hot1:FindFirstChild("ItemCount").Visible and not hot2:FindFirstChild("ItemCount").Visible)
local function assignmentFrame(button)
 local rim=button:FindFirstChild("AssignmentFrame")
 return rim and rim.Enabled==true
end
local desktopPage=assert(bar:FindFirstChild("HotbarPage"))
local originalBarZ,originalPageZ,originalHotZ=bar.ZIndex,desktopPage.ZIndex,hot1.ZIndex
assert(not panel.Visible and not assignmentFrame(hot1))
local function picture(button,viewScale)
 local icon=assert(button:FindFirstChild("MaterialIcon"));local spriteCanvas=assert(icon:FindFirstChild("HudIcon"))
 local sprite=assert(spriteCanvas:FindFirstChild("AtlasSprite"));local empty=(button.Size.X.Offset-icon.Size.X.Offset)/2*viewScale
 assert(empty>=3 and empty<4.2 and icon.AnchorPoint.X==.5 and icon.AnchorPoint.Y==.5 and icon.Position.X.Scale==.5 and icon.Position.Y.Scale==.5)
 assert(icon.Size.X.Offset==icon.Size.Y.Offset and spriteCanvas.Size.X.Scale==1 and spriteCanvas.Size.Y.Scale==1)
 assert(sprite.ScaleType==Enum.ScaleType.Fit and sprite.ImageRectSize.X==60 and sprite.ImageRectSize.Y==30)
 return icon
end
local stableIcon=picture(hot1,1)
local plainCoin=picture(item(2),1):FindFirstChild("HudIcon")
assert(plainCoin:FindFirstChild("AtlasSprite").Image=="rbxassetid://779")
assert(not plainCoin:FindFirstChild("BadgeBackground") and not plainCoin:FindFirstChild("BadgeRim"))
assert(hot2:FindFirstChild("ItemPlaceholder").Text=="Имя предмета" and item(3):FindFirstChild("ItemPlaceholder").Text=="Имя предмета")
assert(hot2.BackgroundColor3=="000000" and item(3).BackgroundColor3=="000000")
deferCommit=true
assert(Actions.callback("Game1DevInventoryHotbar",Enum.UserInputState.Begin,{KeyCode=codes.One})==Enum.ContextActionResult.Sink)
assert(equipped[1]=="modern-axe" and nextLoadout=="modern-axe" and item(1):FindFirstChild("MaterialIcon"))
assert(Actions.callback("Game1DevInventoryHotbar",Enum.UserInputState.Begin,{KeyCode=codes.Two})==Enum.ContextActionResult.Sink)
assert(equipped[2]=="blank-tool")
stepWidth(250)
assert(bar.Position.Y.Offset< -56 and bar.Size.X.Offset<=250-16 and hot10.Position.Y.Offset>hot1.Position.Y.Offset)
assert(key(1).Visible and key(10).Visible and key(1).Text==Input:GetStringForKeyCode(codes.One) and key(10).Text=="0" and key(1).TextSize<=20)
cornerBadge(key(1),hot1);cornerBadge(amount(2),item(2))
local panelScale
for _,child in panel:GetChildren()do if child:IsA("UIScale") then panelScale=child.Scale end end
assert(panelScale and panelScale<1)
assert(picture(hot1,1)==stableIcon);picture(item(2),panelScale)
assert(amount(2).Text=="1000000" and hot2:FindFirstChild("ItemPlaceholder").Visible)
do
 local grid=assert(panel:FindFirstChild("Inventory"))
 local function inspectTabs()
  local status=cache.LanguageState
  for _,name in ipairs({"ru-ru","en-us","de-de"}) do
   locale=name;status.Changed:Fire()
   local x=grid.Position.X.Offset
   for _,id in ipairs({"all","gear","materials","keys"}) do
    local button=assert(panel:FindFirstChild("Tab_"..id))
    assert(button.Visible and button.TextWrapped==false and button.TextTruncate==Enum.TextTruncate.AtEnd)
    assert(button.Text==tabNames[locale]["hud.inventory_"..id] and button.Size.X.Offset>=100)
    assert(button.Position.X.Offset==x and button.Size.Y.Offset==32)
    x+=button.Size.X.Offset+3
   end
   assert(x-3==grid.Position.X.Offset+grid.Size.X.Offset)
  end
  locale="ru-ru";status.Changed:Fire()
 end
 inspectTabs() -- Real arranged inventory at width 250.
 stepWidth(1280);inspectTabs()
end
assert(hot10.Position.Y.Offset==0 and bar.Position.Y.Offset==-14)
assert(picture(hot1,1)==stableIcon)
deferCommit=false
gui.AbsolutePosition=Vector2.new(0,0)
panel:FindFirstChild("Tab_gear").Activated:Fire()
gui:FindFirstChild("InventoryToggle").Activated:Fire()
assert(panel.Visible and assignmentFrame(hot1) and hot1.ZIndex>panel:FindFirstChild("Close").ZIndex)
assert(hot1:FindFirstChild("AssignmentFrame").Color=="e1be6e" and hot1:FindFirstChild("AssignmentFrame").Thickness==1)
assert(desktopPage.ZIndex>panel:FindFirstChild("Close").ZIndex and bar.ZIndex>panel.ZIndex)
local onlyPage=bar:FindFirstChild("HotbarPage")
local oldSlot=bindings.Bound(1)
onlyPage.Activated:Fire();assert(bindings.Bound(1)~=oldSlot)
onlyPage.Activated:Fire();assert(bindings.Bound(1)==oldSlot and desktopPage==onlyPage)
local gear=assert(panel:FindFirstChild("WeaponHands"))
local left=assert(gear:FindFirstChild("Weapon_left"));local right=assert(gear:FindFirstChild("Weapon_right"))
local info=assert(gui:FindFirstChild("InventoryItemInfo"))
assert(info.ZIndex>hot1.ZIndex and info.ZIndex>desktopPage.ZIndex)
local desc=assert(info:FindFirstChild("DescriptionScroll"):FindFirstChild("ItemDescription"))
local action=assert(info:FindFirstChild("ItemAction"))
local name=assert(info:FindFirstChild("ItemName"))
local function place(button,x,y)
 button.AbsolutePosition=Vector2.new(x,y);button.AbsoluteSize=Vector2.new(64,64)
end
local function point(kind,x,y)
 return {UserInputType=kind,Position=Vector2.new(x,y),UserInputState=Enum.UserInputState.End}
end
local M1,M2,TOUCH,MOVE=Enum.UserInputType.MouseButton1,Enum.UserInputType.MouseButton2,Enum.UserInputType.Touch,Enum.UserInputType.MouseMovement
local header=assert(panel:FindFirstChild("InventoryDragHeader"))
assert(header.Size.X.Offset==-57 and header.Size.Y.Offset==34)
local closeButton=assert(panel:FindFirstChild("Close"))
assert(not panel:FindFirstChild("Title") and panel:FindFirstChild("InventorySurface").Position.Y.Offset==34)
assert(closeButton.Position.Y.Offset+closeButton.Size.Y.Offset<34)
assert(panel:FindFirstChild("EquipmentHeading").Position.Y.Offset-34==5)
assert(panel:FindFirstChild("Tab_all").Position.Y.Offset==panel:FindFirstChild("EquipmentHeading").Position.Y.Offset)
do
 local armor=assert(panel:FindFirstChild("Equipment_armor"))
 assert(panel:FindFirstChild("Equipment_head") and not panel:FindFirstChild("Equipment_shoulders"))
 for _,slot in {"upper","lower","gloves","boots","shoulders"} do assert(not panel:FindFirstChild("Equipment_"..slot)) end
 local amulet=assert(panel:FindFirstChild("Equipment_amulet"))
 local ringL=assert(panel:FindFirstChild("Equipment_ring_left"))
 local ringR=assert(panel:FindFirstChild("Equipment_ring_right"))
 local handsLayout=assert(panel:FindFirstChild("WeaponHands"))
 assert(amulet.Position.Y.Offset>armor.Position.Y.Offset+armor.Size.Y.Offset)
 assert(armor.Position.Y.Offset==panel:FindFirstChild("Equipment_head").Position.Y.Offset)
 assert(amulet.Position.Y.Offset==ringL.Position.Y.Offset and amulet.Position.Y.Offset==ringR.Position.Y.Offset)
 assert(amulet.Position.X.Offset<ringL.Position.X.Offset and ringL.Position.X.Offset<ringR.Position.X.Offset)
 assert(handsLayout.Position.Y.Offset>ringR.Position.Y.Offset+ringR.Size.Y.Offset)
 for _,slot in {amulet,ringL,ringR} do
  assert(not slot:IsA("GuiButton") and slot.Size.X.Offset==armor.Size.X.Offset and slot.BackgroundColor3==armor.BackgroundColor3)
  local glyph=assert(slot:FindFirstChild("HudIcon"));assert(not glyph:FindFirstChild("AtlasSprite") and glyph:FindFirstChildOfClass("Frame"))
 end
end
character:SetAttribute("MaxHP",321);character:SetAttribute("HP",123)
assert(panel:FindFirstChild("Value_hp").Text=="321")
character:SetAttribute("HP",1); assert(panel:FindFirstChild("Value_hp").Text=="321")
headerHits={panel:FindFirstChild("Close"),header}
header.InputBegan:Fire(point(M1,440,220));Input.InputChanged:Fire(point(MOVE,580,270))
assert(panel.Position.X.Offset==0) -- Overlaying close does not begin a drag.
headerHits={header}
header.InputBegan:Fire(point(M1,440,220));Input.InputChanged:Fire(point(MOVE,547,267))
assert(panel.Position.X.Offset==107 and panel.Position.Y.Offset==47)
Input.InputChanged:Fire(point(MOVE,8500,8500))
local rightEdge=width*panel.Position.X.Scale+panel.Position.X.Offset+panel.AbsoluteSize.X/2
assert(rightEdge==width-8)
Input.InputChanged:Fire(point(MOVE,8490,8495))
assert(width*panel.Position.X.Scale+panel.Position.X.Offset+panel.AbsoluteSize.X/2==rightEdge-10)
Input.WindowFocusReleased:Fire()
local saved=panel.Position
Input.InputChanged:Fire(point(MOVE,9500,8500));assert(panel.Position==saved)
gui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
assert(panel.Position==saved)
local function click(button,kind)
 local p=button.AbsolutePosition
 local i=point(kind,p.X+2,p.Y+2)
 button.InputBegan:Fire(i);Input.InputEnded:Fire(i)
end
local function startDrop(source,target,device)
 local at, endAt=source.AbsolutePosition,target.AbsolutePosition
 local pressed=point(device,at.X+2,at.Y+2)
 source.InputBegan:Fire(pressed)
 if device==TOUCH then pressed.Position=Vector2.new(endAt.X+2,endAt.Y+2) end
 Input.InputChanged:Fire(if device==TOUCH then pressed else point(MOVE,endAt.X+2,endAt.Y+2))
 return if device==TOUCH then pressed else point(device,endAt.X+2,endAt.Y+2)
end
local function drop(source,target,device) Input.InputEnded:Fire(startDrop(source,target,device)) end
local ruSkill=utf8.char(0x423,0x43c,0x435,0x43d,0x438,0x435,32,0x43d,0x435,32,0x438,0x437,0x443,0x447,0x435,0x43d,0x43e)
local hot3=assert(bar:FindFirstChild("Shortcut3"))
place(item(1),310,100);place(item(2),374,100);place(item(3),438,100)
place(item(4),502,100);place(item(5),566,100);place(item(6),630,100);place(item(7),694,100);place(item(8),758,100)
place(left,57,246);place(right,132,246)
for i=1,10 do place(assert(bar:FindFirstChild("Shortcut"..i)),100+(i-1)*65,600) end
do
 local upper=bar:FindFirstChild("Shortcut8")
 local oldEquip=#equipped
 place(upper,right.AbsolutePosition.X,right.AbsolutePosition.Y)
 drop(item(1),upper,M1)
 assert(bindings.Bound(8)==1 and #equipped==oldEquip,"visible hotbar drop must beat an underlying equipment slot")
 bindings.Clear(8)
 place(upper,100+(8-1)*65,600)
 changes.OnClientEvent:Fire({items=rows,revision=revision})
end
local function art(b)return b:FindFirstChild("MaterialIcon") end
do
 local fish3={slot=9,itemId=76,slug="fish_herring",name="Herring",iconKey="",quantity=12,quality=3,kind="material"}
 local fish5=table.clone(fish3);fish5.slot=10;fish5.quality=5
 local testRows=table.clone(rows);table.insert(testRows,fish3);table.insert(testRows,fish5)
 changes.OnClientEvent:Fire({items=testRows,revision=revision})
 all.Activated:Fire()
 place(item(9),800,230);place(item(10),870,230)
 local rim=item(9):FindFirstChildOfClass("UIStroke")
 assert(rim.Enabled and rim.Color=="589bf5" and rim.Thickness==2 and rim.BorderStrokePosition==Enum.BorderStrokePosition.Inner)
 assert(item(9).BackgroundTransparency==.1 and item(9).BackgroundColor3~="589bf5")
 assert(item(2).BackgroundTransparency==.1 and not item(2):FindFirstChildOfClass("UIStroke").Enabled)
 click(item(9),M1);assert(info.Visible and name.Text=="Herring" and not action.Visible)
 local quality=info:FindFirstChild("ItemQuality")
 assert(quality.Visible and info.BackgroundColor3=="0e0f12" and name.TextColor3=="589bf5"
  and quality:FindFirstChild("Star3").TextColor3=="ffd966" and quality:FindFirstChild("Star4").TextColor3=="6b6570")
 assert(info.Size.Y.Offset<165 and info:FindFirstChild("DescriptionScroll").Visible and desc.Text=="-")
 assert(info:FindFirstChild("RarityValue").Visible and info:FindFirstChild("RarityValue").Text=="Rare")
 assert(quality.Position.Y.Offset<info:FindFirstChild("RarityLabel").Position.Y.Offset and info:FindFirstChild("RarityLabel").Position.Y.Offset<desc.Parent.Position.Y.Offset)
 assert(info:FindFirstChild("ItemSummary").Position.Y.Offset<quality.Position.Y.Offset)
 assert(not info:FindFirstChild("DescriptionDivider"))
 assert(info:FindFirstChild("RarityLabel").Position.Y.Offset<desc.Parent.Position.Y.Offset)
 assert(info:FindFirstChild("ItemSummary").Text=="Количество: 12")
 assert(info:FindFirstChild("ItemSummary").Font==Enum.Font.GothamBold and info:FindFirstChild("ItemSummary").TextColor3=="ddbb73")
 info:FindFirstChild("Dismiss").Activated:Fire()
 local beforeEquip,beforeEat=#equipped,eaten
 local target=bar:FindFirstChild("Shortcut9")
 drop(item(9),target,M1);assert(bindings.BoundItem(9).quality==3)
 assert(target.BackgroundColor3~="589bf5" and target.BackgroundTransparency==.1)
 local badge=target:FindFirstChild("ItemCount")
 assert(badge.Visible and badge.Text=="12" and badge.TextSize<=22 and badge.AnchorPoint.X==0 and badge.AnchorPoint.Y==0
  and badge.TextXAlignment==Enum.TextXAlignment.Left and badge.TextYAlignment==Enum.TextYAlignment.Top and badge.ZIndex>target.ZIndex)
 click(target,M1);assert(info.Visible and name.Text=="Herring");info:FindFirstChild("Dismiss").Activated:Fire()
 fish3.quantity=9;changes.OnClientEvent:Fire({items=testRows,revision=revision});assert(badge.Text=="9")
 local off=point(M1,950,720);target.InputBegan:Fire(point(M1,target.AbsolutePosition.X+2,target.AbsolutePosition.Y+2))
 Input.InputChanged:Fire(point(MOVE,950,720));Input.InputEnded:Fire(off)
 assert(not bindings.BoundItem(9) and bindings.Item(9)==fish3 and not badge.Visible and #equipped==beforeEquip and eaten==beforeEat)
 drop(item(10),target,M1);assert(bindings.BoundItem(9).quality==5)
 -- Moving the selected quality must never retarget the other fish with the same item ID.
 local moved=table.clone(fish5);moved.slot=11;testRows[#testRows]=moved
 changes.OnClientEvent:Fire({items=testRows,revision=revision})
 assert(bindings.BoundItem(9).quality==5 and bindings.Bound(9)==11)
 bindings.Clear(9);changes.OnClientEvent:Fire({items=rows,revision=revision})
 assert(item(9).BackgroundColor3~="589bf5" and item(9).BackgroundTransparency==.1 and not rim.Enabled and rim.Thickness==1)
end
function assertInventoryTone(window, popup)
 local tabs=assert(window:FindFirstChild("Tab_all"))
 local idle=assert(window:FindFirstChild("Tab_keys"))
 local close=window:FindFirstChild("Close")
 assert(close.BackgroundColor3=="191b1f" and popup:FindFirstChild("Dismiss").BackgroundColor3==close.BackgroundColor3)
 assert(tabs.BackgroundColor3=="382f23" and tabs.TextColor3=="ddbb73" and idle.BackgroundColor3=="191b1f")
 local use=popup:FindFirstChild("ItemAction")
 local truncate=if window:FindFirstChild("Tab_gear").Visible then Enum.TextTruncate.AtEnd else Enum.TextTruncate.None
 assert(not use.TextWrapped and use.TextTruncate==truncate)
 assert(use.BackgroundColor3==tabs.BackgroundColor3 and use.TextColor3==tabs.TextColor3)
 local cell=window:FindFirstChild("Inventory"):FindFirstChild("ItemGrid"):FindFirstChild("Item1")
 assert(cell:FindFirstChildOfClass("UIStroke").Enabled==false and cell.Active and cell:FindFirstChildOfClass("UICorner"))
 local gear=window:FindFirstChild("Equipment_head")
 assert(gear.BackgroundColor3==close.BackgroundColor3 and gear:FindFirstChildOfClass("UIStroke"))
 for _,slot in gear.Parent:FindFirstChild("WeaponHands"):GetChildren() do
  if slot:IsA("GuiButton") then
   assert(slot.BackgroundColor3==gear.BackgroundColor3 and slot.BackgroundTransparency==0 and slot:FindFirstChildOfClass("UIStroke"))
  end
 end
end
function assertKeyTone(window, skill, emote, visible)
 local keys=window:FindFirstChild("Inventory"):FindFirstChild("Keys")
 assert(keys.Visible==visible)
 for i=1,2 do
  local row=assert(keys:FindFirstChild("Key_"..i))
  assert(row.BackgroundColor3==skill.BackgroundColor3 and row.BackgroundColor3==emote.BackgroundColor3)
  assert(row.BackgroundTransparency==skill.BackgroundTransparency and row.BackgroundTransparency==emote.BackgroundTransparency)
  assert(not row:FindFirstChildOfClass("UIStroke") and row:FindFirstChild("KeyType").Text~="")
 end
end
assertInventoryTone(panel,info)
local function assertBookParity(emote, skill)
 assert(emote.ClassName==skill.ClassName and not emote:FindFirstChildOfClass("UIStroke")
     and not skill:FindFirstChildOfClass("UIStroke"))
 assert(emote.Size.X.Offset==skill.Size.X.Offset and emote.Size.Y.Offset==skill.Size.Y.Offset)
 assert(emote.Position.X.Offset==skill.Position.X.Offset and emote.Position.Y.Offset==skill.Position.Y.Offset)
 assert(emote.BackgroundColor3==skill.BackgroundColor3 and emote.BackgroundTransparency==skill.BackgroundTransparency)
 assert(emote:FindFirstChildOfClass("UICorner").CornerRadius.Offset==skill:FindFirstChildOfClass("UICorner").CornerRadius.Offset)
 local image=assert(emote:FindFirstChildOfClass("ImageLabel"))
 local skillArt=assert(art(skill))
 assert(image.Position.X.Scale==skillArt.Position.X.Scale and image.Position.Y.Scale==skillArt.Position.Y.Scale)
 assert(image.Size.X.Offset==skillArt.Size.X.Offset and image.Size.Y.Offset==skillArt.Size.Y.Offset)
end
assert(math.abs((left.Position.X.Offset+right.Position.X.Offset+left.Size.X.Offset)/2-217/2)<.01)
click(item(1),M1);assert(not info.Visible and #equipped==2)
advance(.31);assert(info.Visible and name.Text=="Test Axe" and #equipped==2 and not info:FindFirstChild("ItemSummary").Visible)
info:FindFirstChild("Dismiss").Activated:Fire(); assert(not info.Visible)
fail=true;click(item(1),M2)
assert(#equipped==3 and art(item(1)) and not art(right) and not info.Visible)
fail=false;deferCommit=true;click(item(1),M2)
assert(#equipped==4 and nextLoadout=="modern-axe" and art(item(1)) and not art(right))
commit(nextLoadout);deferCommit=false
assert(not art(item(1)) and art(right) and not art(left) and art(hot1))
assert(not right:FindFirstChild("ItemCount") and not left:FindFirstChild("ItemCount"))
click(right,M1);assert(info.Visible and name.Text=="Test Axe" and #equipped==4)
action.Activated:Fire()
assert(#equipped==5 and equipped[5]=="" and art(item(1)) and not art(right))
info:FindFirstChild("Dismiss").Activated:Fire()
click(item(4),M2);assert(not art(item(4)) and art(left) and not art(right) and right:FindFirstChild("LinkedHands").Visible)
for _,h in {left,right} do
 local rim=h:FindFirstChildOfClass("UIStroke")
 assert(rim.Color=="589bf5" and rim.Enabled and rim.Thickness==2 and rim.BorderStrokePosition==Enum.BorderStrokePosition.Inner)
end
stepWidth(250)
assert(math.abs(left:FindFirstChildOfClass("UIStroke").Thickness*panel:FindFirstChildOfClass("UIScale").Scale-2)<.01)
stepWidth(1280)
click(right,M2);assert(art(item(4)) and not art(left) and not right:FindFirstChild("LinkedHands").Visible)
assert(left:FindFirstChildOfClass("UIStroke").Color~="589bf5" and left:FindFirstChildOfClass("UIStroke").Thickness==1)
click(item(5),M2);assert(not art(item(5)) and art(right) and left:FindFirstChild("LinkedHands").Visible)
click(left,M2);assert(art(item(5)) and not art(right) and not left:FindFirstChild("LinkedHands").Visible)
all.Activated:Fire()
do
 cache.EnchantPresetData={presentation={blinkSeconds=.7,progressSeconds=1,fireworkSeconds=1,fireworkParticles=36,smokeSeconds=2,smokeParticles=12}}
 cache.WeaponUpgradeCelebration={Show=function(avatar,success)assert(avatar==character and success==(upgradeCalls==1))end}
 local d=rows[4];d.upgradeGrade="D";d.upgradeScrollId=94;d.upgradeScrollCount=3;d.upgradeMax=10;d.upgradeChance=90;d.upgradeRank=2;d.upgradeFailureRank=2;d.weaponAttack=21
 local c=rows[5];c.upgradeGrade="C";c.upgradeScrollId=95;c.upgradeScrollCount=3;c.upgradeMax=10;c.upgradeChance=100;c.upgradeFailureRank=0;c.weaponAttack=136
 rows[9]={slot=9,itemId=94,slug="upgrade_scroll_d",name="Upgrade Scroll (D)",quantity=3,kind="material",upgradeScrollGrade="D"}
 local secondD=table.clone(d);secondD.instanceId="second-d";secondD.slot=10;rows[10]=secondD
 local priorEquipped=character:GetAttribute("EquippedItemInstanceId");local priorHands=character:GetAttribute("EquippedWeaponHands")
 character:SetAttribute("EquippedItemInstanceId","second-d");character:SetAttribute("EquippedWeaponHands","right")
 changes.OnClientEvent:Fire({items=rows,revision=revision})
 place(item(9),550,300);click(item(9),M1);assert(info.Visible and action.Visible)
 action.Activated:Fire()
 local upgradeGui=assert(ui:FindFirstChild("Game1WeaponUpgrade"));local overlay=assert(upgradeGui:FindFirstChild("WeaponUpgradeModal"));local card=overlay:FindFirstChild("Card")
 local list=card:FindFirstChild("Weapons");local upgradeButton=card:FindFirstChild("Upgrade")
 assert(overlay.Visible and overlay.BackgroundTransparency==1 and not overlay.Active and overlay.Size.X.Offset<=342 and #list:GetChildren()==2 and list:FindFirstChild("Weapon_bow") and not list:FindFirstChild("Weapon_pair"))
 assert(list:FindFirstChild("Weapon_second-d").Position.Y.Offset==2 and list:FindFirstChild("Weapon_bow").Position.Y.Offset==60)
 assert(list:FindFirstChild("Weapon_second-d"):FindFirstChild("Equipped").Text=="Equipped" and list.ScrollBarThickness==0)
 assert(overlay.Size.Y.Offset==270)
 character:SetAttribute("EquippedItemInstanceId","bow")
 assert(list:FindFirstChild("Weapon_bow").Position.Y.Offset==2 and list:FindFirstChild("Weapon_bow"):FindFirstChild("Equipped"))
 local dragHeader=card:FindFirstChild("Title");headerHits={dragHeader}
 local prev=overlay.Position
 dragHeader.InputBegan:Fire(point(M1,440,220));Input.InputChanged:Fire(point(MOVE,460,240));Input.InputEnded:Fire(point(M1,460,240))
 assert(overlay.Position.X.Offset==prev.X.Offset+20 and overlay.Position.Y.Offset==prev.Y.Offset+20)
 headerHits={}
 list:FindFirstChild("Weapon_bow").Activated:Fire();upgradeButton.Activated:Fire()
 assert(upgradeButton.Text=="Cancel" and upgradeButton.Interactable and upgradeButton.BackgroundColor3=="a52b2b" and upgradeButton.TextColor3=="ffffff")
 advance(.4);upgradeButton.Activated:Fire()
 assert(upgradeCalls==0 and rows[9].quantity==3 and upgradeButton.Text=="Upgrade")
 advance(.1);upgradeButton.Activated:Fire()
 advance(.6);assert(upgradeCalls==0 and upgradeButton.Text=="Cancel") -- old callback expired without committing
 advance(.39);assert(upgradeCalls==0)
 advance(.02);assert(upgradeCalls==1 and rows[9].quantity==2 and card:FindFirstChild("Result"):FindFirstChild("ResultRank").Text=="+3")
 upgradeButton.Activated:Fire();upgradeButton.Activated:Fire();advance(1.01)
 assert(upgradeCalls==2 and rows[9].quantity==1 and card:FindFirstChild("Result"):FindFirstChild("ResultRank").Text=="+2")
 card:FindFirstChild("Dismiss").Activated:Fire();assert(not overlay.Visible)
 assert(bindings.Assign(3,9))
 panel:FindFirstChild("Close").Activated:Fire();assert(not panel.Visible)
 Actions.callback("Game1DevInventoryHotbar",Enum.UserInputState.Begin,{KeyCode=codes.Three})
 assert(overlay.Visible and upgradeGui.Enabled and not panel.Visible and upgradeGui.DisplayOrder==1002 and gui.DisplayOrder==21 and not ui:GetAttribute("Game1InventoryInputBlocked"))
 local guard=mod("UiInputGuard")
 for _,device in {M1,M2,TOUCH,Enum.UserInputType.MouseWheel} do
  headerHits={};assert(not guard.BlocksWorldInput(point(device,10,10),false))
  headerHits={card};assert(guard.BlocksWorldInput(point(device,10,10),false))
 end
 headerHits={}
 list:FindFirstChild("Weapon_bow").Activated:Fire()
 gui:FindFirstChild("InventoryToggle").Activated:Fire();assert(panel.Visible and overlay.Visible and not guard.IsWorldSuspended())
 panel:FindFirstChild("Close").Activated:Fire();assert(not panel.Visible and overlay.Visible and not guard.IsWorldSuspended())
 assert(list:FindFirstChild("Weapon_bow"):FindFirstChild("Selection").Enabled)
 local previousPage=bindings.Bound(1);onlyPage.Activated:Fire();assert(bindings.Bound(1)~=previousPage)
 onlyPage.Activated:Fire();assert(bindings.Bound(1)==previousPage)
 card:FindFirstChild("Dismiss").Activated:Fire();assert(not overlay.Visible and not upgradeGui.Enabled and not panel.Visible and gui.DisplayOrder==21 and not ui:GetAttribute("Game1InventoryInputBlocked"))
 bindings.Clear(3)
 gui:FindFirstChild("InventoryToggle").Activated:Fire();assert(panel.Visible)
 rows[9]=nil;rows[10]=nil
 character:SetAttribute("EquippedItemInstanceId",priorEquipped);character:SetAttribute("EquippedWeaponHands",priorHands)
 for _,row in {d,c} do for _,key in {"upgradeGrade","upgradeScrollId","upgradeScrollCount","upgradeMax","upgradeChance","upgradeFailureRank","weaponAttack","upgradeRank"} do row[key]=nil end end
 changes.OnClientEvent:Fire({items=rows,revision=revision})
 table.clear(tweens)
 print("PASS: actual scroll Use opens grade-filtered modal, delays RPC 1 s, consumes exact scroll, result from server, repeats and closes.")
end
click(item(6),M1);click(item(6),M1);advance(.31)
assert(info.Visible and name.Text=="Meal" and eaten==0)
click(item(6),TOUCH);assert(info.Visible and name.Text=="Meal" and desc.Text=="Restores health" and eaten==0)
assert(info:FindFirstChild("DescriptionScroll").Visible and not info:FindFirstChild("ItemQuality").Visible and not info:FindFirstChild("RarityLabel").Visible and action.Visible)
assert(info.Size.Y.Offset<185 and action.Position.Y.Offset+action.Size.Y.Offset<info.Size.Y.Offset)
-- A popup overlapping another slot must not use a hidden item behind it.
place(info,620,87)
click(item(6),M2);assert(eaten==0)
place(info,40,400)
-- A second finger ending must not activate the first touch.
local finger=point(TOUCH,632,102);item(6).InputBegan:Fire(finger)
Input.InputEnded:Fire(point(TOUCH,632,102));assert(info.Visible and eaten==0)
Input.InputEnded:Fire(finger)
click(item(6),M2);assert(eaten==1 and amount(6).Text=="1")
info:FindFirstChild("Dismiss").Activated:Fire()
-- Drag a consumable onto a shortcut; never use either action on release.
local from=point(M1,632,102);item(6).InputBegan:Fire(from)
Input.InputChanged:Fire(point(MOVE,232,602))
local ghost=assert(gui:FindFirstChild("DragGhost"))
assert(ghost.Visible and ghost:IsA("Frame") and ghost.Active==false and ghost.Interactable==false
 and ghost:GetAttribute("WorldInputPassthrough") and ghost.Position.X.Offset==232 and ghost.Position.Y.Offset==602)
assert(art(ghost) and not ghost:FindFirstChild("ItemCount"))
Input.InputEnded:Fire(point(M1,232,602))
assert(bindings.Bound(3)==6 and eaten==1 and not info.Visible and not ghost.Visible and not art(ghost))
click(hot3,M1);assert(eaten==2 and #equipped==9)
local oldCount=#equipped
local begin=point(M1,102,602);bar:FindFirstChild("Shortcut1").InputBegan:Fire(begin)
Input.InputChanged:Fire(point(MOVE,167,602));Input.InputEnded:Fire(point(M1,167,602))
assert(#equipped==oldCount and bindings.Bound(2)==1 and bindings.Bound(1)==3)
local shortcut2=bar:FindFirstChild("Shortcut2")
do
 local idle=shortcut2.BackgroundColor3
 assert(assignmentFrame(shortcut2) and shortcut2.BackgroundTransparency==.1)
 click(shortcut2,M1);assert(#equipped==oldCount+1 and equipped[#equipped]=="modern-axe")
 assert(shortcut2.BackgroundColor3~=idle and assignmentFrame(shortcut2))
 click(shortcut2,M1)
 assert(shortcut2.BackgroundColor3==idle and right:FindFirstChildOfClass("UIStroke"))
 assert(equipped[#equipped]=="" and expectedLast=="modern-axe" and art(item(1)) and not art(right))
end
local function keyPress(code) return Actions.callback("Game1DevInventoryHotbar",Enum.UserInputState.Begin,{KeyCode=code}) end
keyPress(codes.Two);assert(equipped[#equipped]=="modern-axe" and art(right))
keyPress(codes.Two);assert(equipped[#equipped]=="" and expectedLast=="modern-axe" and art(item(1)))
local count=#equipped
click(item(1),M1);advance(.1);click(item(1),M1)
assert(#equipped==count+1 and equipped[#equipped]=="modern-axe" and art(right) and not info.Visible)
advance(.4);assert(not info.Visible and #equipped==count+1)
local source=point(M1,134,248);right.InputBegan:Fire(source)
Input.InputChanged:Fire(point(MOVE,362,602))
assert(ghost.Visible and art(ghost) and art(right) and #equipped==count+1)
Input.InputEnded:Fire(point(M1,362,602))
assert(bindings.Bound(5)==1 and not ghost.Visible and art(right) and #equipped==count+1)
-- A replacement committed on the server while the request is in flight must win.
replacement="bow"
click(shortcut2,M1)
assert(equipped[#equipped]=="" and expectedLast=="modern-axe" and art(left)
 and character:GetAttribute("EquippedItemInstanceId")=="bow")
local beforePair=#equipped
source=point(M1,134,248);right.InputBegan:Fire(source) -- linked hand of the equipped Bow
Input.InputChanged:Fire(point(MOVE,427,602))
assert(art(ghost) and not art(right) and art(left) and right:FindFirstChild("LinkedHands").Visible)
Input.InputEnded:Fire(point(M1,427,602))
assert(bindings.Bound(6)==4 and #equipped==beforePair and art(left))
commit("")
click(item(1),M1);advance(.1);click(item(7),M1);advance(.31)
assert(#equipped==beforePair and info.Visible and name.Text=="Other Axe") -- same template, different unique ID
info:FindFirstChild("Dismiss").Activated:Fire()
-- The second press became a drag, not a second click.
click(item(1),M1)
item(1).InputBegan:Fire(point(M1,312,102));Input.InputChanged:Fire(point(MOVE,492,602))
Input.InputEnded:Fire(point(M1,492,602));advance(.31)
assert(bindings.Bound(7)==1 and #equipped==beforePair and not info.Visible and not ghost.Visible)
-- An unillustrated item keeps the same name fallback; cancellation and close clean up.
hot1.InputBegan:Fire(point(M1,102,602));Input.InputChanged:Fire(point(MOVE,180,560))
assert(ghost.Visible and ghost:FindFirstChild("ItemPlaceholder").Text==hot1:FindFirstChild("ItemPlaceholder").Text)
Input.WindowFocusReleased:Fire()
assert(not ghost.Visible and not ghost:FindFirstChild("ItemPlaceholder").Visible)
hot1.InputBegan:Fire(point(M1,102,602));Input.InputChanged:Fire(point(MOVE,180,560))
assert(ghost.Visible)
panel:FindFirstChild("Close").Activated:Fire()
assert(not ghost.Visible and not panel.Visible)
gui:FindFirstChild("InventoryToggle").Activated:Fire()
local question=assert(left:FindFirstChild("LeftHandLocked"))
local hint=assert(gui:FindFirstChild("LeftHandSkillHint"))
assert(question.Visible and question.Text=="?" and question.TextTransparency==.5)
assert(not hint.Visible and hint.Text==ruSkill and not hint.Active and not hint.Interactable)
left.MouseEnter:Fire();assert(hint.Visible and hint.Position.Y.Offset<left.AbsolutePosition.Y)
locale="en-us";cache.LanguageState.Changed:Fire();assert(hint.Visible and hint.Text=="Skill not learned")
locale="ru-ru";cache.LanguageState.Changed:Fire();assert(hint.Visible and hint.Text==ruSkill)
left.MouseLeave:Fire();assert(not hint.Visible)

local dropStart=#equipped
local oldHot1,oldHot2=bindings.Bound(1),bindings.Bound(2)
deferCommit=true
local release=startDrop(item(7),right,M1)
assert(ghost.Visible and art(ghost) and #equipped==dropStart)
Input.InputEnded:Fire(release)
assert(#equipped==dropStart+1 and equipped[#equipped]=="other-axe" and nextLoadout=="other-axe")
assert(art(item(7)) and not art(right) and not ghost.Visible)
commit(nextLoadout);deferCommit=false
assert(not art(item(7)) and art(right) and not art(left) and question.Visible)

fail=true
drop(shortcut2,left,M1)
assert(#equipped==dropStart+2 and equipped[#equipped]=="modern-axe" and character:GetAttribute("EquippedItemInstanceId")=="other-axe")
fail=false
drop(shortcut2,left,M1)
assert(#equipped==dropStart+3 and equipped[#equipped]=="modern-axe" and art(right) and not art(left))
drop(shortcut2,right,M1);drop(right,left,M1);drop(item(2),left,M1)
assert(#equipped==dropStart+3) -- already equipped, hand-to-hand and non-equipment do not fire
assert(bindings.Bound(1)==oldHot1 and bindings.Bound(2)==oldHot2)
drop(item(4),right,M1)
assert(character:GetAttribute("EquippedItemInstanceId")=="bow" and art(left) and right:FindFirstChild("LinkedHands").Visible and not question.Visible)
left.MouseEnter:Fire();assert(not hint.Visible)
drop(item(8),left,M1)
assert(character:GetAttribute("EquippedItemInstanceId")=="two-handed" and art(left) and right:FindFirstChild("LinkedHands").Visible and not question.Visible)
drop(item(5),left,M1)
assert(character:GetAttribute("EquippedItemInstanceId")=="pair" and art(right) and left:FindFirstChild("LinkedHands").Visible and not question.Visible)
drop(item(3),right,M2)
assert(character:GetAttribute("EquippedItemInstanceId")=="pair")

commit("")
local pendingDrop=startDrop(item(1),right,M1)
local changedRows=table.clone(rows)
changedRows[1]=table.clone(rows[1]);changedRows[1].instanceId="replacement-in-the-same-slot"
changes.OnClientEvent:Fire({items=changedRows,revision=revision})
local previous=#equipped
Input.InputEnded:Fire(pendingDrop)
assert(#equipped==previous and not ghost.Visible and character:GetAttribute("EquippedItemInstanceId")==nil)
changes.OnClientEvent:Fire({items=rows,revision=revision})
do
 local armorRow={slot=9,itemId=200,slug="sample_armor",name="Armor",iconKey="sample_art",quantity=1,kind="armor",instanceId="armor-instance",equippable=true}
 table.insert(rows,armorRow);changes.OnClientEvent:Fire({items=rows,revision=revision})
 local armorSlot=panel:FindFirstChild("Equipment_armor"):FindFirstChild("ArmorItem")
 place(armorSlot,205,247);place(item(9),822,100)
 commit("modern-axe");drop(item(9),armorSlot,M1)
 assert(character:GetAttribute("EquippedArmorInstanceId")=="armor-instance" and character:GetAttribute("EquippedItemInstanceId")=="modern-axe")
 assert(art(armorSlot) and not art(item(9)))
 click(armorSlot,M2)
 assert(character:GetAttribute("EquippedArmorInstanceId")==nil and character:GetAttribute("EquippedItemInstanceId")=="modern-axe")
 assert(art(item(9)));commit("");table.remove(rows);changes.OnClientEvent:Fire({items=rows,revision=revision})
 print("PASS: armor drag/drop and removal use separate confirmed slot; weapon untouched")
end
-- An unbind or stale slot must never substitute a different item.
local b=realBindings.Create(mod("DevInventoryConfig"))
b.SetItems(rows);assert(b.Assign(1,1));local one=table.clone(rows[1]);one.slot=7
b.SetItems({rows[3],one});assert(b.Bound(1)==7);b.SetItems({rows[3]});assert(b.Bound(1)==nil)
-- A touch-capable computer with a desktop display stays desktop during touch.
-- An actual device/display-emulation switch hides slots 6-10 without clearing them.
local seventh=assert(bar:FindFirstChild("Shortcut7"))
assert(bindings.Assign(7,3) and seventh.Visible and key(7).Visible)
Input.TouchEnabled=true;Input:GetPropertyChangedSignal("TouchEnabled"):Fire()
Input.PreferredInput=Enum.PreferredInput.Touch;Input:GetPropertyChangedSignal("PreferredInput"):Fire()
assert(seventh.Visible and key(7).Visible and bindings.Bound(7)==3)
GuiService.ViewportDisplaySize=Enum.DisplaySize.Small;GuiService:GetPropertyChangedSignal("ViewportDisplaySize"):Fire()
for _,preference in {Enum.PreferredInput.Touch,Enum.PreferredInput.KeyboardAndMouse,Enum.PreferredInput.Gamepad} do
 Input.PreferredInput=preference;Input:GetPropertyChangedSignal("PreferredInput"):Fire()
 for i=1,10 do
  local button=assert(bar:FindFirstChild("Shortcut"..i))
  assert(button.Visible==(i<=5) and not key(i).Visible)
 end
end
assert(bindings.Bound(7)==3)
GuiService.ViewportDisplaySize=Enum.DisplaySize.Medium;GuiService:GetPropertyChangedSignal("ViewportDisplaySize"):Fire()
Input.PreferredInput=Enum.PreferredInput.KeyboardAndMouse;Input:GetPropertyChangedSignal("PreferredInput"):Fire()
assert(seventh.Visible and key(7).Visible and bindings.Bound(7)==3)
assert(Actions.callback("Game1DevInventoryHotbar",Enum.UserInputState.Begin,{KeyCode=codes.Seven})==Enum.ContextActionResult.Sink)
assert(equipped[#equipped]=="blank-tool")
-- Backpack is a projection: after the two real tutorial purchases the
-- occupied server slots can be 1 and 5, but the grid renders cells 1 and 2.
local function setRows(nextRows)
 rows=nextRows
 revision+=1
 changes.OnClientEvent:Fire({items=rows,revision=revision})
end
local function rowAtSlot(row,slot)
 local nextRow=table.clone(row);nextRow.slot=slot;return nextRow
end
local pitch=item(2).Position.X.Offset-item(1).Position.X.Offset
assert(pitch>0)
local oldRows=rows
local ax5=rowAtSlot(oldRows[1],5)
local tool1=rowAtSlot(oldRows[3],1)
local gold13=rowAtSlot(oldRows[2],13)
local function location(button,x,y)
 assert(button.Position.X.Offset==x and button.Position.Y.Offset==y)
end
commit("")
all.Activated:Fire()
assert(bindings.Assign(1,1))
setRows({ax5,tool1}) -- input order must not affect packing
location(item(1),0,0);location(item(5),pitch,0);location(item(2),2*pitch,0)
assert(bindings.Bound(1)==5 and bindings.Item(5).instanceId=="modern-axe")
for i=1,30 do
 local pos=item(i).Position
 for j=1,i-1 do
  local other=item(j).Position
  assert(pos.X.Offset~=other.X.Offset or pos.Y.Offset~=other.Y.Offset)
 end
 place(item(i),310+pos.X.Offset,100+pos.Y.Offset)
end
click(item(5),M1);advance(.31)
assert(info.Visible and name.Text=="Test Axe")
info:FindFirstChild("Dismiss").Activated:Fire()
click(item(2),M1);advance(.31)
assert(not info.Visible and not art(item(2)))
local xy=item(5).AbsolutePosition
local hot8=bar:FindFirstChild("Shortcut8")
local target=hot8.AbsolutePosition
local packedDrag=point(M1,xy.X+2,xy.Y+2)
item(5).InputBegan:Fire(packedDrag)
Input.InputChanged:Fire(point(MOVE,target.X+2,target.Y+2))
assert(ghost.Visible and art(ghost))
Input.InputEnded:Fire(point(M1,target.X+2,target.Y+2))
assert(bindings.Bound(8)==5 and not ghost.Visible)
for _,hand in ipairs({left,right}) do
 drop(item(5),hand,M1)
 assert(character:GetAttribute("EquippedItemInstanceId")=="modern-axe" and art(right) and not art(item(5)))
 assert(bindings.Bound(8)==5 and bindings.Item(5).instanceId=="modern-axe")
 commit("")
 location(item(5),pitch,0)
end
local mats=panel:FindFirstChild("Tab_materials")
mats.Activated:Fire()
assert(not item(1):FindFirstChildOfClass("UIStroke").Enabled)
assert(not art(item(5)))
setRows({ax5,tool1,gold13})
location(item(13),0,0);assert(art(item(13)))
panel:FindFirstChild("Tab_gear").Activated:Fire()
assert(not item(1):FindFirstChildOfClass("UIStroke").Enabled)
location(item(1),0,0);location(item(5),pitch,0);assert(not art(item(13)))
all.Activated:Fire();location(item(13),2*pitch,0)
commit("modern-axe") -- equipped item is in the hand, not a phantom empty cell.
location(item(1),0,0);location(item(13),pitch,0)
assert(not art(item(5)) and art(right) and bindings.Bound(8)==5)
panel:FindFirstChild("Tab_keys").Activated:Fire()
assert(not item(1).Visible and not item(5).Visible and not item(13).Visible)
assert(panel:FindFirstChild("Inventory"):FindFirstChild("Keys").Visible)
assert(assignmentFrame(hot1))
all.Activated:Fire()
assert(item(1).Visible and item(13).Visible and not item(1):FindFirstChildOfClass("UIStroke").Enabled)
commit("");setRows(oldRows)

do
 local function checkDesktopCooldowns()
  -- Actual skill remote -> inventory controller -> hotbar and Skills-tab masks.
  local function skillMask(button)return button:FindFirstChild("SkillCooldown") end
  local function shown(button)
   local overlay=skillMask(button)
   return overlay and overlay.Visible or false
  end
  local function textOf(button)return assert(skillMask(button):FindFirstChild("RemainingSeconds")) end
  local function darkAt(overlay,x,y)
   local half=overlay:FindFirstChild(if x>0 then "RightHalf" else "LeftHalf")
   if not half.Visible then return false end
   local dim=half:FindFirstChild("Dim")
   local gradient=dim:FindFirstChildOfClass("UIGradient")
   local angle=math.rad(gradient.Rotation)
   return x*math.cos(angle)+y*math.sin(angle)>0
  end
  assert(not panel:FindFirstChild("Tab_skills") and not panel:FindFirstChild("Tab_social"))
  local skillsToggle=assert(gui:FindFirstChild("SkillsToggle"))
  local emotesToggle=assert(gui:FindFirstChild("EmotesToggle"))
  assert(skillsToggle.Visible and emotesToggle.Visible)
  assert(desktopBag.Position.Y.Offset>skillsToggle.Position.Y.Offset and skillsToggle.Position.Y.Offset>emotesToggle.Position.Y.Offset
      and emotesToggle.Position.Y.Offset>desktopQuest.Position.Y.Offset)
  local library=assert(gui:FindFirstChild("ActionLibraryPanel"))
  local emotesIcon=emotesToggle:FindFirstChild("HudIcon"):FindFirstChild("HudIcon"):FindFirstChild("AtlasSprite")
  assert(emotesIcon.ImageRectOffset.X==384 and emotesIcon.ImageRectOffset.Y==256)
  emotesToggle.Activated:Fire()
  assert(library.Visible and not panel.Visible)
   assert(not ui:GetAttribute("Game1InventoryInputBlocked"))
   local worldGuard=mod("UiInputGuard");headerHits={};assert(not worldGuard.IsWorldSuspended() and not worldGuard.BlocksWorldInput(point(TOUCH,10,10),false))
   headerHits={library};assert(worldGuard.BlocksWorldInput(point(TOUCH,10,10),false));headerHits={}
  assert(bar.ZIndex==originalBarZ and desktopPage.ZIndex==originalPageZ and hot1.ZIndex==originalHotZ and not assignmentFrame(hot1))
  local book=assert(library:FindFirstChild("ActionLibraryGrid"))
  local clap=assert(book:FindFirstChild("SocialList"):FindFirstChild("clap"))
  local hot5=assert(bar:FindFirstChild("Shortcut5"))
  place(clap,440,280);place(hot5,600,820)
  click(clap,M1);assert(lastEmote=="clap")
  drop(clap,hot5,M1)
  assert(bindings.BoundItem(5).socialSlot=="clap")
  click(hot5,M1);assert(lastEmote=="clap")
  skillsToggle.Activated:Fire()
  assert(library.Visible and not panel.Visible and assignmentFrame(hot1) and not ui:GetAttribute("Game1InventoryInputBlocked"))
  assert(hot1:FindFirstChild("AssignmentFrame").Color=="e1be6e" and hot1.ZIndex>library.ZIndex)
  assert(bar.ZIndex>originalBarZ and desktopPage.ZIndex>originalPageZ)
  emotesToggle.Activated:Fire()
  assert(library.Visible and not assignmentFrame(hot1) and desktopPage.ZIndex==originalPageZ)
  skillsToggle.Activated:Fire()
  assert(library.Visible and assignmentFrame(hot1) and desktopPage.ZIndex>originalPageZ)
  local skills=assert(book:FindFirstChild("SkillGrid"))
  local skill1,skill2=assert(skills:FindFirstChild("Skill1")),assert(skills:FindFirstChild("Skill2"))
  local bow=book:FindFirstChild("SocialList"):FindFirstChild("bow")
  assertBookParity(bow,skill1)
  assertKeyTone(panel,skill1,bow,false)
  assert(skill1.Visible and skill2.Visible and not skills:FindFirstChild("Skill3").Visible)
  assert(not skill1:FindFirstChildOfClass("UIStroke") and not skill2:FindFirstChildOfClass("UIStroke"))
  assert(skill1.BackgroundTransparency==.1 and skill1:FindFirstChildOfClass("UICorner"))
  local function artOffset(btn)return art(btn):FindFirstChild("HudIcon"):FindFirstChild("AtlasSprite").ImageRectOffset.X end
  assert(artOffset(skill1)==4 and artOffset(skill2)==40)
  place(skill1,320,290);place(skill2,390,290)
  local hot4=assert(bar:FindFirstChild("Shortcut4"))
  drop(skill1,hot3,M1);drop(skill2,hot4,M1)
  assert(bindings.BoundItem(3).skillId=="town_teleport" and bindings.BoundItem(4).skillId=="house_teleport")
  click(hot3,M1)
  assert(skillRequest.last.n==1 and skillRequest.last[1]=="town_teleport" and not skillMask(hot3))
  assert(artOffset(hot3)==4 and artOffset(hot4)==40)
  keyPress(codes.Four)
  assert(skillRequest.last.n==1 and skillRequest.last[1]=="house_teleport")
  skillPacket("started","town_teleport",100,{endsAt=time+3})
  assert(not skillMask(hot3) and not skillMask(skill1))
  advance(3)
  skillPacket("resolved","town_teleport",100,{cooldownEndsAt=time+30})
  assert(shown(hot3) and not shown(hot4) and not shown(skill2))
  skillPacket("resolved","house_teleport",101,{cooldownEndsAt=time+8})
  local mask=assert(skillMask(hot3))
  local feedback=bar:FindFirstChild("SkillFeedback")
  assert(mask.Visible and not mask.Active and not mask.Interactable and textOf(hot3).Text=="30")
  assert(mask.Size.X.Offset==art(hot3).Size.X.Offset and textOf(hot3).ZIndex<key(3).ZIndex)
  assert(textOf(hot4).Text=="8" and textOf(skill1).Text=="30" and textOf(skill2).Text=="8")
  assert(not feedback.Visible and not skillMask(hot1) and not skillMask(item(2)))
  for _,v in {{.25,-.25},{.25,.25},{-.25,.25},{-.25,-.25}}do assert(darkAt(mask,v[1],v[2])) end
  advance(7.5)
  assert(skillMask(hot3)==mask and textOf(hot3).Text=="23" and textOf(hot4).Text=="1")
  assert(not darkAt(mask,.25,-.25) and darkAt(mask,.25,.25) and darkAt(mask,-.25,.25) and darkAt(mask,-.25,-.25))
  advance(7.5)
  assert(not shown(hot4) and not shown(skill2) and textOf(hot3).Text=="15")
  assert(not darkAt(mask,.25,-.25) and not darkAt(mask,.25,.25) and darkAt(mask,-.25,.25) and darkAt(mask,-.25,-.25))
  advance(7.5)
  assert(textOf(hot3).Text=="8" and not darkAt(mask,-.25,.25) and darkAt(mask,-.25,-.25))
  drop(hot3,hot10,M1)
  assert(not shown(hot3) and shown(hot10) and textOf(hot10).Text=="8")
  local page=bar:FindFirstChild("HotbarPage")
  assert(page.Text=="" and page:FindFirstChild("HudIcon"))
  page.Activated:Fire();assert(not shown(hot10))
  page.Activated:Fire();assert(shown(hot10) and textOf(hot10).Text=="8")
  skillPacket("failed","town_teleport",0,{reason="destination_blocked"})
  assert(feedback.Visible and not string.find(feedback.Text,"8",1,true))
  library:FindFirstChild("Close").Activated:Fire()
  assert(not assignmentFrame(hot1) and bar.ZIndex==originalBarZ and desktopPage.ZIndex==originalPageZ and hot1.ZIndex==originalHotZ)
  assert(not shown(skill1) and shown(hot10) and not bar:FindFirstChild("SkillDestination"))
  local lastRequest=skillRequest.last
  click(hot4,M2);assert(skillRequest.last==lastRequest and bindings.BoundItem(4).skillId=="house_teleport")
  click(hot4,M1);assert(skillRequest.last.n==1 and skillRequest.last[1]=="house_teleport")
  desktopBag.Activated:Fire();click(hot4,M2);assert(bindings.BoundItem(4)==nil)
  panel:FindFirstChild("Close").Activated:Fire()
  advance(7.5)
  assert(not shown(hot10) and not feedback.Visible)
 end
 checkDesktopCooldowns()
end
all.Activated:Fire()
wallet:Destroy()
-- Real WalletHud entry point with Studio phone emulation: keyboard and mouse
-- are available, even when synthetic keyboard controls alter PreferredInput.
GuiService.ViewportDisplaySize=Enum.DisplaySize.Small
Input.TouchEnabled=true;Input.KeyboardEnabled=true;Input.MouseEnabled=true
Input.PreferredInput=Enum.PreferredInput.KeyboardAndMouse
width,height=390,740
mod("WalletHud").Start()
wallet=assert(ui:FindFirstChild("Game1Wallet"));plate=assert(wallet:FindFirstChild("Gold"))
coin=assert(plate:FindFirstChild("Coin"));place(coin,12,240)
local phone=assert(ui:FindFirstChild("Game1DevInventory"))
local mobileToggle=assert(phone:FindFirstChild("InventoryToggle"));assert(not mobileToggle.Visible)
local burger=assert(phone:FindFirstChild("MobileMenuToggle"))
local menuOverlay=assert(phone:FindFirstChild("MobileNavigationOverlay"))
local function openMobileBag()
 burger.Activated:Fire()
 assert(menuOverlay.Visible and mobileToggle.Visible and ui:GetAttribute("Game1InventoryInputBlocked"))
 mobileToggle.Activated:Fire()
 assert(not menuOverlay.Visible and not mobileToggle.Visible and not ui:GetAttribute("Game1InventoryInputBlocked"))
end
assert(burger.Visible and not menuOverlay.Visible)
burger.Activated:Fire()
assert(menuOverlay.Visible and phone.DisplayOrder==1000 and ui:GetAttribute("Game1InventoryInputBlocked"))
local launchers={phone:FindFirstChild("QuestToggle"),phone:FindFirstChild("EmotesToggle"),phone:FindFirstChild("SkillsToggle"),mobileToggle}
for i,b in ipairs(launchers) do
 assert(b.Visible and b.ZIndex>menuOverlay.ZIndex)
 if i>1 then assert(b.Position.X.Offset-b.Size.X.Offset-launchers[i-1].Position.X.Offset==10) end
end
menuOverlay.Activated:Fire()
assert(not menuOverlay.Visible and not ui:GetAttribute("Game1InventoryInputBlocked"))
local prevJournal=journalOpens
burger.Activated:Fire();launchers[1].Activated:Fire()
assert(journalOpens==prevJournal+1 and not menuOverlay.Visible and not ui:GetAttribute("Game1InventoryInputBlocked"))
for _,b in ipairs(launchers) do assert(not b.Visible) end
local mobileLibrary=assert(phone:FindFirstChild("ActionLibraryPanel"))
local function openMobileLibrary(launcher)
 burger.Activated:Fire();launcher.Activated:Fire()
 assert(not menuOverlay.Visible and not phone:FindFirstChild("InventoryPanel").Visible and mobileLibrary.Visible and not ui:GetAttribute("Game1InventoryInputBlocked"))
end
openMobileLibrary(launchers[3]);mobileLibrary:FindFirstChild("Close").Activated:Fire()
openMobileLibrary(launchers[2]);mobileLibrary:FindFirstChild("Close").Activated:Fire()
local debug=assert(phone:FindFirstChild("MobileDebugToggle"))
assert(not debug.Visible)
local fakeDebug=Instance.new("ScreenGui");fakeDebug.Name="Game1DebugDockGui"
local toggleRequest=Instance.new("BindableEvent");toggleRequest.Name="ToggleRequested";toggleRequest.Parent=fakeDebug
local fired=0;toggleRequest.Event:Connect(function() fired+=1 end)
fakeDebug.Parent=ui
burger.Activated:Fire()
assert(debug.Visible and debug.ZIndex>menuOverlay.ZIndex)
debug.Activated:Fire()
assert(fired==1 and not menuOverlay.Visible and not ui:GetAttribute("Game1InventoryInputBlocked"))
fakeDebug:Destroy()
assert(not debug.Visible)
-- The common opener is the actual XP strip, not a guessed percentage.
do
 local health=Instance.new("ScreenGui");health.Name="Game1PlayerHealth";health.Parent=ui
 local track=Instance.new("Frame");track.Name="HealthTrack";track.Parent=health
 local xp=Instance.new("Frame");xp.Name="ProgressionTrack";xp.AbsolutePosition=Vector2.new(100,50);xp.AbsoluteSize=Vector2.new(214,17);xp.Parent=track
 openMobileBag()
 local bag=phone:FindFirstChild("InventoryPanel")
 bag.AbsoluteSize=Vector2.new(330,260)
 bag:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 local top=height*bag.Position.Y.Scale+bag.Position.Y.Offset-bag.AbsoluteSize.Y/2
 local bodyInset=34*bag.AbsoluteSize.Y/bag.Size.Y.Offset
 assert(math.abs(top+bodyInset-69)<.01)
 assert(bag:FindFirstChild("Close"):FindFirstChildOfClass("UIStroke"))
 bag:FindFirstChild("Close").Activated:Fire()
 openMobileLibrary(launchers[3])
 mobileLibrary.AbsoluteSize=Vector2.new(250,160)
 mobileLibrary:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 local topLib=height*mobileLibrary.Position.Y.Scale+mobileLibrary.Position.Y.Offset-mobileLibrary.AbsoluteSize.Y/2
 assert(math.abs(topLib-69)<.01)
 assert(mobileLibrary:FindFirstChild("Close").Position.Y.Offset<0 and mobileLibrary:FindFirstChild("Close"):FindFirstChildOfClass("UIStroke"))
 local header=mobileLibrary:FindFirstChild("ActionLibraryDragHeader")
 headerHits={header}
 local p=point(TOUCH,120,100);header.InputBegan:Fire(p)
 p.Position=Vector2.new(152,136);Input.InputChanged:Fire(p);Input.InputEnded:Fire(p)
 assert(mobileLibrary.Position.Y.Offset==topLib+36+mobileLibrary.AbsoluteSize.Y/2-height*mobileLibrary.Position.Y.Scale)
 mobileLibrary:FindFirstChild("Close").Activated:Fire()
 health:Destroy()
end

local touchBar=phone:FindFirstChild("Hotbar")
local touchKey=touchBar:FindFirstChild("Shortcut1"):FindFirstChild("ShortcutKey")
assert(not touchKey.Visible and touchKey.Text=="")
local visible=0
for i=1,10 do if touchBar:FindFirstChild("Shortcut"..i).Visible then visible+=1 end end
assert(visible==5 and touchBar:FindFirstChild("Shortcut5").Position.Y.Offset==0)
local controls=mod("MobileControlsView").Create(ui)
assert(controls.left.pad.Visible)
cache.GameOptionsRegistry.mobileUi={hideMoveStick=true}
local hiddenControls=mod("MobileControlsView").Create(ui)
assert(not hiddenControls.left.pad.Visible)
hiddenControls.BeginStick(Vector2.new(45, height-60))
assert(not hiddenControls.left.pad.Visible and hiddenControls.IsMoveZone(45,height-60,width,height))
hiddenControls.RestStick()
assert(not hiddenControls.left.pad.Visible and hiddenControls.attack.Visible)
hiddenControls.gui:Destroy()
cache.GameOptionsRegistry.mobileUi={hideMoveStick=true,showMoveStickOnPress=true}
local pressControls=mod("MobileControlsView").Create(ui)
assert(not pressControls.left.pad.Visible)
pressControls.BeginStick(Vector2.new(45,height-60))
assert(pressControls.left.pad.Visible and pressControls.IsMoveZone(45,height-60,width,height))
pressControls.RestStick()
assert(not pressControls.left.pad.Visible and pressControls.attack.Visible)
pressControls.BeginStick(Vector2.new(45,height-60));pressControls.Layout()
assert(not pressControls.left.pad.Visible)
pressControls.gui:Destroy()
cache.GameOptionsRegistry.mobileUi=nil
local function checkHudBadge(object, offsetX)
 local badge=assert(object:FindFirstChild("HudIcon"))
 local back=assert(badge:FindFirstChild("BadgeBackground"))
 local round=assert(back:FindFirstChildOfClass("UICorner"))
 local rim=assert(badge:FindFirstChild("BadgeRim"))
 local glyph=assert(badge:FindFirstChild("HudIcon"))
 local sprite=assert(glyph:FindFirstChild("AtlasSprite"))
 assert(not badge.Active and not back.Active and not rim.Active and not glyph.Active)
 assert(round.CornerRadius.Scale==.5 and round.CornerRadius.Offset==0)
 assert(back.Size.X.Scale==.73 and back.Size.Y.Scale==.73 and back.BackgroundTransparency==.18)
 assert(glyph.Size.X.Scale==.61 and glyph.Size.Y.Scale==.61)
 assert(back.ZIndex<rim.ZIndex and rim.ZIndex<glyph.ZIndex and rim.ZIndex<sprite.ZIndex)
 assert(back.Parent==rim.Parent and rim.Parent==glyph.Parent and sprite.Parent==glyph)
 assert(rim.Image=="rbxassetid://777" and rim.ImageRectOffset.X==768 and rim.ImageRectOffset.Y==256)
 assert(sprite.Image=="rbxassetid://779" and sprite.ImageRectOffset.X==offsetX)
end
checkHudBadge(coin,28)
checkHudBadge(controls.aim,192)
assert(not coin.Active and controls.aim.Active and controls.aim.BackgroundTransparency==1 and not controls.aim.AutoButtonColor)
assert(not controls.attack:FindFirstChild("HudIcon"):FindFirstChild("BadgeRim"))
local aimOutline=assert(controls.aim:FindFirstChildOfClass("UIStroke"))
local attackOutline=assert(controls.attack:FindFirstChildOfClass("UIStroke"))
local size,position=controls.aim.Size,controls.aim.Position
assert(aimOutline.Transparency==.65 and attackOutline.Transparency==1)
ring=assert(controls.aim:FindFirstChild("AutomaticAttackRing"))
assert(not ring.Visible and not ring.Active and ring:GetAttribute("WorldInputPassthrough") and #tweens==0)
controls.gui.Enabled=true
controls.SetAim(character);controls.SetAutomatic(true);controls.SetAutomatic(true)
assert(aimOutline.Transparency==0 and attackOutline.Transparency==0)
assert(ring.Visible and #tweens==1 and tweens[1].playing and tweens[1].goal.Rotation==360 and tweens[1].info.repeatCount==-1)
assert(tweens[1].target.Parent.Parent==ring and #tweens[1].target.Transparency>2)
controls.gui.Enabled=false;controls.gui:GetPropertyChangedSignal("Enabled"):Fire()
assert(not ring.Visible and tweens[1].cancelled and tweens[1].destroyed)
controls.gui.Enabled=true;controls.gui:GetPropertyChangedSignal("Enabled"):Fire()
assert(ring.Visible and #tweens==2)
controls.SetAim(nil);controls.SetAutomatic(false)
assert(not ring.Visible and tweens[2].cancelled and tweens[2].destroyed)
controls.gui.Enabled=false
assert(aimOutline.Transparency==.65 and attackOutline.Transparency==1)
assert(controls.aim.Size==size and controls.aim.Position==position)
print("PASS: gold HUD and mobile autoattack share the published rim and circular material; inventory gold and ordinary attack remain unframed.")
assert(phone.ScreenInsets==Enum.ScreenInsets.CoreUISafeInsets and controls.gui.ScreenInsets==phone.ScreenInsets)
assert(wallet.ScreenInsets==Enum.ScreenInsets.DeviceSafeInsets and plate.Position.Y.Offset==74)
assert(coin.AnchorPoint.X==0 and coin.Position.X.Scale==0 and plate:FindFirstChild("AmountBackground").Position.X.Offset==coin.Size.X.Offset+2)
do
 testSafe={Min=Vector2.new(20,58),Max=Vector2.new(410,798),Device={Min=Vector2.new(20,6),Max=Vector2.new(410,798)}}
 phone:GetPropertyChangedSignal("AbsolutePosition"):Fire()
 local top=mod("MobileLayout").MobileTopRight(width,height,0,0)
 assert(burger.Position.Y.Offset==-52 and burger.Position.X.Offset==-2 and burger.Size.X.Offset==top.menu)
 assert(menuOverlay.Position.Y.Offset==-52 and menuOverlay.Size.Y.Offset==792)
 testSafe=nil
 phone:GetPropertyChangedSignal("AbsolutePosition"):Fire()
end
assert(not phone.ClipToDeviceSafeArea and controls.gui.ClipToDeviceSafeArea)
local function rectangle(widget,origin)
 local a=widget.AnchorPoint or Vector2.zero
 local dimensions,position=widget.Size,widget.Position
 local ww=width*dimensions.X.Scale+dimensions.X.Offset
 local hh=height*dimensions.Y.Scale+dimensions.Y.Offset
 local x=origin.X+width*position.X.Scale+position.X.Offset-a.X*ww
 local y=origin.Y+height*position.Y.Scale+position.Y.Offset-a.Y*hh
 return {x=x,y=y,right=x+ww,bottom=y+hh}
end
local function noOverlap(a,b)
 return a.right<=b.x or b.right<=a.x or a.bottom<=b.y or b.bottom<=a.y
end
local function checkFooter(origin)
 local frame=rectangle(touchBar,origin)
 assert(math.abs((frame.x+frame.right)/2-(origin.X+width/2))<.01)
 assert(frame.bottom==origin.Y+height-10 and frame.y>origin.Y+height*.70)
 assert(noOverlap(frame,rectangle(controls.left.pad,origin)))
 for _,button in {controls.attack,controls.aim,controls.jump} do
  assert(noOverlap(frame,rectangle(button,origin)))
 end
 for i=1,4 do
  local shortcut=assert(phone:FindFirstChild("ActionShortcut"..i))
  assert(noOverlap(frame,rectangle(shortcut,origin)))
 end
 assert(not controls.gui:FindFirstChild("Skill1"))
 local walletBox=rectangle(plate,origin)
 local menuBox=rectangle(burger,origin)
 local autoBox=rectangle(controls.aim,origin)
 assert(walletBox.x==origin.X+20 and walletBox.y==origin.Y+74)
 assert(menuBox.right==origin.X+width-2 and menuBox.y==origin.Y)
 assert(math.abs(autoBox.x-frame.right-4)<=1 and math.abs((autoBox.y+autoBox.bottom-frame.y-frame.bottom)/2)<=1)
 local attackBox,jumpBox=rectangle(controls.attack,origin),rectangle(controls.jump,origin)
 local dx=(attackBox.x+attackBox.right-jumpBox.x-jumpBox.right)/2
 local dy=(jumpBox.y+jumpBox.bottom-attackBox.y-attackBox.bottom)/2
 assert(dx>0 and dy>0 and math.abs(dx-dy)<=1)
 assert(math.abs(math.sqrt(dx*dx+dy*dy)-(attackBox.right-attackBox.x+jumpBox.right-jumpBox.x)/2-3)<=1)
 assert(noOverlap(frame,walletBox) and noOverlap(walletBox,rectangle(controls.left.pad,origin)))
 assert(touchBar:FindFirstChild("Shortcut5").Visible and not touchBar:FindFirstChild("Shortcut6").Visible)
 return frame
end
-- Maximum authored controls must fit even on short landscape safe areas.
for _,d in {{240,180},{320,240},{568,240},{739,300},{811,396},{390,740},{240,400},{768,950},{1024,700}} do
 local w,h=d[1],d[2]
 for _,r in {{},{Attack=144,Jump=88,Aim=88,Quickbar=72,ActionShortcuts=72,HotbarPage=72},{Attack=72,Jump=34,Aim=54,Quickbar=40,ActionShortcuts=27}} do
  local b=mod("MobileLayout").Resolve(w,h,true,r)
  for _,a in {b.attack,b.jump,b.aim,table.unpack(b.skills)} do
   assert(a.x>=0 and a.y>=0 and a.x+a.size<=w and a.y+a.size<=h, string.format("HUD outside %dx%d",w,h))
  end
  local left=w-b.aim.x-b.aim.size
  assert(left>=(w+b.footer.width)/2+3)
 end
end
local dimensions={{390,740,8,31},{844,390,42,0},{320,520,0,38},{568,320,18,0},{1024,700,25,24}}
for _,d in ipairs(dimensions) do
 width,height=d[1],d[2]
 local origin=Vector2.new(d[3],d[4])
 phone.AbsolutePosition=origin;controls.gui.AbsolutePosition=origin
 wallet:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 phone:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 controls.Layout() -- same relayout entry the real MobileInputController calls
 local baseline=checkFooter(origin)
 assert(controls.IsMoveZone(controls.left.pad.Position.X.Offset,height+controls.left.pad.Position.Y.Offset,width,height))
 if width>=680 then
  local old=mod("MobileLayout").Resolve(width,height)
  assert(controls.jump.Position.Y.Offset==-5)
   local delta=(old.attack.size/2+old.jump.size/2+3)/math.sqrt(2)
   assert(controls.attack.Position.Y.Offset==-math.floor(5+delta+old.jump.size/2-old.attack.size/2+.5))
  assert(controls.left.pad.Position.Y.Offset==-old.margin-old.stick/2-math.floor(old.stick*.7+.5))
 end
 for i=1,8 do
  Input.PreferredInput=if i%2==0 then Enum.PreferredInput.Touch else Enum.PreferredInput.KeyboardAndMouse
  Input:GetPropertyChangedSignal("PreferredInput"):Fire()
  Input.KeyboardEnabled=i%2==0;Input:GetPropertyChangedSignal("KeyboardEnabled"):Fire()
  local pos=Vector2.new(origin.X+math.floor(width*.42),origin.Y+height-72-i)
  controls.BeginStick(pos)
  Input.InputChanged:Fire(point(if i%2==0 then TOUCH else MOVE,pos.X,pos.Y))
  local after=checkFooter(origin)
  assert(after.x==baseline.x and after.y==baseline.y and not touchKey.Visible)
 end
 controls.RestStick()
end
width,height=390,740
Input.MouseEnabled=false;GuiService.ViewportDisplaySize=Enum.DisplaySize.Medium
Input:GetPropertyChangedSignal("MouseEnabled"):Fire()
GuiService:GetPropertyChangedSignal("ViewportDisplaySize"):Fire()
assert(touchBar:FindFirstChild("Shortcut5").Visible and not touchBar:FindFirstChild("Shortcut6").Visible)
phone:GetPropertyChangedSignal("AbsoluteSize"):Fire()

local mobileBag=phone:FindFirstChild("InventoryPanel"):FindFirstChild("Inventory"):FindFirstChild("ItemGrid")
local mobileStack=mobileBag:FindFirstChild("Item2")
cornerBadge(mobileStack:FindFirstChild("ItemCount"),mobileStack)
local phoneBag=phone:FindFirstChild("InventoryPanel")
openMobileBag();assert(phoneBag.Visible)
assertInventoryTone(phoneBag,phone:FindFirstChild("InventoryItemInfo"))
do
 local footer=assert(phoneBag:FindFirstChild("InventoryPages"))
 local prev,next=footer:FindFirstChild("Previous"),footer:FindFirstChild("Next")
 assert(prev.BackgroundColor3=="191b1f" and next.BackgroundColor3==prev.BackgroundColor3 and prev.BackgroundTransparency>.1)
 assert(not prev.Active and not prev.Interactable and next.Active and next.Interactable and next.BackgroundTransparency==0)
 next.Activated:Fire();assert(prev.Interactable and not next.Interactable)
 prev.Activated:Fire()
end
assert(not phoneBag:FindFirstChild("QuestToggleMobile"))
local close=assert(phoneBag:FindFirstChild("Close"))
assert(close.TextWrapped and close.TextTruncate==Enum.TextTruncate.None)
assert(phoneBag:FindFirstChild("Tab_all").TextWrapped and phoneBag:FindFirstChild("Tab_all").TextTruncate==Enum.TextTruncate.None)
assert(not phone:FindFirstChild("QuestToggle").Visible and close.Position.Y.Offset==0)
assert(journalOpens==2)
local mh=assert(phoneBag:FindFirstChild("InventoryDragHeader"))
phoneBag.AbsoluteSize=Vector2.new(350,160) -- Actual already scaled bounds returned by the engine.
phoneBag:GetPropertyChangedSignal("AbsoluteSize"):Fire()
local baseY=phoneBag.Position.Y.Offset
headerHits={mh}
local dragTouch=point(TOUCH,210,270);mh.InputBegan:Fire(dragTouch)
Input.InputChanged:Fire(point(TOUCH,390,400))
assert(phoneBag.Position.Y.Offset==baseY)
dragTouch.Position=Vector2.new(210,308);Input.InputChanged:Fire(dragTouch)
assert(phoneBag.Position.Y.Offset==baseY+38)
local bodyPress=point(TOUCH,229,199)
Input.InputEnded:Fire(bodyPress)
dragTouch.Position=Vector2.new(210,313);Input.InputChanged:Fire(dragTouch)
assert(phoneBag.Position.Y.Offset==baseY+43)
phoneBag:FindFirstChild("Close").Activated:Fire()
phoneBag:GetPropertyChangedSignal("Visible"):Fire()
dragTouch.Position=Vector2.new(210,390);Input.InputChanged:Fire(dragTouch)
assert(phoneBag.Position.Y.Offset==baseY+43)
openMobileBag();assert(phoneBag.Visible)
-- Exercise the installed window/handle at both orientations with nonzero insets.
local function edgeDrag(handle,mouse,dx,dy)
 local p=point(if mouse then M1 else TOUCH,115,180)
 headerHits={handle};handle.InputBegan:Fire(p)
 p.Position=Vector2.new(115+dx,180+dy)
 Input.InputChanged:Fire(if mouse then point(MOVE,p.Position.X,p.Position.Y) else p)
 Input.InputEnded:Fire(p)
end
local function shape(w,h,ww,hh,offX,offY)
 width,height=w,h
 phone.AbsolutePosition=Vector2.new(offX,offY)
 testSafe={Min=Vector2.new(offX,offY),Max=Vector2.new(offX+w,offY+h)}
 phoneBag.AbsolutePosition=Vector2.new(100,120)
 phoneBag.AbsoluteSize=Vector2.new(ww,hh)
 mh.AbsoluteSize=Vector2.new(ww-30,28)
 local close=phoneBag:FindFirstChild("Close")
 close.AbsolutePosition=Vector2.new(100+ww-24,125)
 close.AbsoluteSize=Vector2.new(20,19)
 phone:GetPropertyChangedSignal("AbsoluteSize"):Fire()
end
local function windowRect()
 local x=width*phoneBag.Position.X.Scale+phoneBag.Position.X.Offset-phoneBag.AbsoluteSize.X/2
 local y=height*phoneBag.Position.Y.Scale+phoneBag.Position.Y.Offset-phoneBag.AbsoluteSize.Y/2
 return x,y,x+phoneBag.AbsoluteSize.X,y+phoneBag.AbsoluteSize.Y
end
local function grab()
 local edge=phone:FindFirstChild("WindowEdgeGrip")
 if not edge or not edge.Visible then return mh end
 local x,y,w,h=edge.Position.X.Offset,edge.Position.Y.Offset,edge.Size.X.Offset,edge.Size.Y.Offset
 assert(x>=0 and y>=0 and x+w<=width and y+h<=height and w==44 and h==24)
 local l,t=windowRect()
 local c=phoneBag:FindFirstChild("Close")
 local cx,cy=l+c.AbsolutePosition.X-phoneBag.AbsolutePosition.X,t+c.AbsolutePosition.Y-phoneBag.AbsolutePosition.Y
 assert(x+w<=cx or x>=cx+c.AbsoluteSize.X or y+h<=cy or y>=cy+c.AbsoluteSize.Y)
 return edge
end
for _, dims in ipairs({{390,740,350,160,12,65},{844,390,610,320,58,65}}) do
 shape(table.unpack(dims))
 for _, d in ipairs({{-1,0},{1,0},{0,-1},{0,1},{-1,-1},{1,-1},{-1,1},{1,1}}) do
  edgeDrag(grab(),width>500,d[1]*2000,d[2]*2000)
  local l,t,r,b=windowRect()
  if d[1]<0 then assert(l< -60 and r==50) elseif d[1]>0 then assert(r>width+60 and l==width-50) end
  if d[2]<0 then assert(t< -65 and b==30 and grab()~=mh) elseif d[2]>0 then assert(b>height+60 and t==height-30) end
  local h=grab()
  edgeDrag(h,width>500,-d[1]*75,-d[2]*75)
  local newL,newT=windowRect()
  if d[1]~=0 then assert(newL==l-d[1]*75) end
  if d[2]~=0 then assert(newT==t-d[2]*75) end
 end
end
edgeDrag(grab(),true,-2000,-2000)
shape(390,740,350,160,12,65)
local l,t,r,b=windowRect()
assert(l<0 and t<0 and r>=50 and b>=30) -- Orientation clamps for recovery, not to centre.
edgeDrag(grab(),false,180,185)
l,t=windowRect()
assert(l>-200 and t>0)
phoneBag:FindFirstChild("Close").Activated:Fire()
phoneBag:GetPropertyChangedSignal("Visible"):Fire()
assert(not phone:FindFirstChild("WindowEdgeGrip").Visible)
openMobileBag();assert(phoneBag.Visible)
local fish=mobileBag:FindFirstChild("Item2");place(fish,230,200)
click(fish,TOUCH);assert(phone:FindFirstChild("InventoryItemInfo").Visible)
phone:FindFirstChild("InventoryItemInfo"):FindFirstChild("Dismiss").Activated:Fire()
commit("pair")
phone.AbsolutePosition=Vector2.new(0,0)
testSafe=nil -- restore the live viewport mock after the fixed drag geometry fixture
local offhand=phoneBag:FindFirstChild("WeaponHands"):FindFirstChild("Weapon_left")
local short4=touchBar:FindFirstChild("Shortcut4")
place(offhand,55,280);place(short4,180,650)
local hold=point(TOUCH,57,282)
offhand.InputBegan:Fire(hold)
hold.Position=Vector2.new(182,652)
Input.InputChanged:Fire(hold)
local mobileGhost=phone:FindFirstChild("DragGhost")
assert(mobileGhost.Visible and art(mobileGhost))
Input.InputEnded:Fire(hold)
assert(bindings.Bound(4)==5 and not mobileGhost.Visible and character:GetAttribute("EquippedItemInstanceId")=="pair")
click(short4,TOUCH);assert(character:GetAttribute("EquippedItemInstanceId")==nil and expectedLast=="pair")
click(short4,TOUCH);assert(character:GetAttribute("EquippedItemInstanceId")=="pair")
local phoneHint=assert(phone:FindFirstChild("LeftHandSkillHint"))
local mobileQuestion=assert(offhand:FindFirstChild("LeftHandLocked"))
assert(not mobileQuestion.Visible and not phoneHint.Visible)
click(short4,TOUCH);assert(character:GetAttribute("EquippedItemInstanceId")==nil)
click(offhand,TOUCH)
assert(mobileQuestion.Visible and phoneHint.Visible and phoneHint.Text==ruSkill)
assert(phoneHint.TextSize==14 and phoneHint.Position.X.Offset>=4)
advance(2.21);assert(not phoneHint.Visible)
local mobileAxe=mobileBag:FindFirstChild("Item1")
place(mobileAxe,230,200)
local bindsBefore=bindings.Bound(4)
drop(mobileAxe,offhand,TOUCH)
local mobileRight=phoneBag:FindFirstChild("WeaponHands"):FindFirstChild("Weapon_right")
assert(character:GetAttribute("EquippedItemInstanceId")=="modern-axe" and art(mobileRight) and not art(offhand))
assert(mobileQuestion.Visible and bindings.Bound(4)==bindsBefore)
click(offhand,TOUCH);assert(phoneHint.Visible)
phoneBag:FindFirstChild("Close").Activated:Fire()
assert(not phoneHint.Visible)
-- Packing is the same view in phone mode; touch at the packed position
-- opens the item with its original slot and GUID, not the underlying gap.
commit("")
openMobileBag();assert(phoneBag.Visible)
setRows({ax5,tool1,gold13})
local pocket=mobileBag
local packedTool=pocket:FindFirstChild("Item5")
location(pocket:FindFirstChild("Item1"),0,0)
local mobileScale=phoneBag:FindFirstChildOfClass("UIScale").Scale
local mobilePitch=packedTool.Size.X.Offset+mod("InventoryPanel").SlotGap+1/mobileScale
location(packedTool,mobilePitch,0)
location(pocket:FindFirstChild("Item13"),2*mobilePitch,0)
place(packedTool,235,195)
click(packedTool,TOUCH)
local hint=phone:FindFirstChild("InventoryItemInfo")
assert(hint.Visible and hint:FindFirstChild("ItemName").Text=="Test Axe")
hint:FindFirstChild("Dismiss").Activated:Fire()
drop(packedTool,offhand,TOUCH)
assert(character:GetAttribute("EquippedItemInstanceId")=="modern-axe" and art(mobileRight) and not art(packedTool))
do
 local function checkTouchCooldowns()
  local function skillMask(button)return button:FindFirstChild("SkillCooldown") end
  local function shown(button)
   local overlay=skillMask(button)
   return overlay and overlay.Visible or false
  end
  local function textOf(button)return assert(skillMask(button):FindFirstChild("RemainingSeconds")) end
  phoneBag:FindFirstChild("Close").Activated:Fire()
  openMobileLibrary(launchers[3])
  local book=mobileLibrary:FindFirstChild("ActionLibraryGrid")
  local phoneSkill=assert(book:FindFirstChild("SkillGrid"):FindFirstChild("Skill1"))
  local phoneShort1=assert(touchBar:FindFirstChild("Shortcut1"))
  place(phoneSkill,245,225);place(phoneShort1,180,650)
  drop(phoneSkill,phoneShort1,TOUCH)
  assert(bindings.BoundItem(1).skillId=="town_teleport")
  local dock1,dock2=phone:FindFirstChild("ActionShortcut1"),phone:FindFirstChild("ActionShortcut2")
  assert(dock1.Visible and dock2.Visible and not dock1:FindFirstChild("ShortcutKey").Visible)
  assert(not phoneSkill:FindFirstChildOfClass("UIStroke") and phoneSkill.BackgroundTransparency==.1)
  for _,button in {phoneShort1,dock1,dock2} do
   assert(assignmentFrame(button) and button.BackgroundTransparency==.1)
   assert(button.ZIndex>phoneBag:FindFirstChild("Close").ZIndex)
  end
  local touchPage=assert(touchBar:FindFirstChild("HotbarPage"))
  assert(touchPage.ZIndex>phoneBag:FindFirstChild("Close").ZIndex)
  touchPage.Activated:Fire();assert(not bindings.BoundItem(1))
  touchPage.Activated:Fire();assert(bindings.BoundItem(1).skillId=="town_teleport")
  assert(dock1:FindFirstChildOfClass("UICorner").CornerRadius.Scale==.5)
  place(dock1,306,538);place(dock2,345,486)
  local beforeAssign=skillRequest.last
  drop(phoneSkill,dock1,TOUCH)
  assert(bindings.BoundItem(1,true).skillId=="town_teleport" and skillRequest.last==beforeAssign)
  click(dock1,TOUCH);assert(skillRequest.last==beforeAssign)
  local phoneHouse=phoneSkill.Parent:FindFirstChild("Skill2")
  local phoneShort2=touchBar:FindFirstChild("Shortcut2")
  assert(phoneHouse.Visible and not touchBar:FindFirstChild("SkillDestination"))
  place(phoneHouse,305,225);place(phoneShort2,245,650)
  drop(phoneHouse,phoneShort2,TOUCH)
  assert(bindings.BoundItem(2).skillId=="house_teleport")
  click(phoneShort2,TOUCH);assert(skillRequest.last.n==1 and skillRequest.last[1]=="house_teleport")
  click(phoneShort1,TOUCH);assert(skillRequest.last.n==1 and skillRequest.last[1]=="town_teleport")
  skillPacket("resolved","town_teleport",102,{cooldownEndsAt=time+30})
  assert(shown(phoneShort1) and shown(phoneSkill) and shown(dock1) and textOf(phoneShort1).Text=="30")
  assert(not touchKey.Visible and touchKey.Text=="" and skillMask(phoneShort1).Size.X.Offset==art(phoneShort1).Size.X.Offset)
  bindings.AssignSkill(7,{skillId="town_teleport",slug="town_teleport",iconKey="skill.town_teleport"})
  changes.OnClientEvent:Fire({items=rows,revision=revision})
  assert(not touchBar:FindFirstChild("Shortcut7").Visible and not skillMask(touchBar:FindFirstChild("Shortcut7")))
  openMobileLibrary(launchers[2])
  local emote=book:FindFirstChild("SocialList"):FindFirstChild("wave")
  local bow=emote.Parent:FindFirstChild("bow")
  local socialScale=mobileLibrary:FindFirstChildOfClass("UIScale").Scale
  assert(math.abs((66-bow.Size.X.Offset)*socialScale-2)<.01)
  local clap=emote.Parent:FindFirstChild("clap")
  local dance=emote.Parent:FindFirstChild("dance")
  assert(math.abs((clap.Position.X.Offset-bow.Size.X.Offset)*socialScale-2)<.01)
  assert(math.abs((dance.Position.Y.Offset-bow.Size.Y.Offset)*socialScale-2)<.01 and dance.Position.X.Offset==0)
  assert(emote.Position.X.Offset==2*clap.Position.X.Offset and emote.Position.Y.Offset==2*dance.Position.Y.Offset)
  local socialArt=assert(bow:FindFirstChildOfClass("ImageLabel"))
  assert(socialArt.Size.X.Offset==bow.Size.X.Offset-2*math.ceil(3/socialScale))
  assert(socialArt.Size.X.Offset>art(phoneSkill).Size.X.Offset)
  mobileLibrary:FindFirstChild("Close").Activated:Fire()
  openMobileBag()
  phoneBag:FindFirstChild("Tab_keys").Activated:Fire()
  assertKeyTone(phoneBag,phoneSkill,bow,true)
  assert(assignmentFrame(dock1))
  openMobileLibrary(launchers[2])
  place(emote,305,270)
  click(emote,TOUCH);assert(lastEmote=="hi")
  drop(emote,dock2,TOUCH)
  assert(bindings.BoundItem(2,true).socialSlot=="hi")
  local previous=lastEmote;click(dock2,TOUCH);assert(lastEmote==previous)
  bindings.SetPage(2);assert(bindings.BoundItem(1,true).skillId=="town_teleport");bindings.SetPage(1)
  mobileLibrary:FindFirstChild("Close").Activated:Fire()
  assert(not assignmentFrame(phoneShort1) and not assignmentFrame(dock1) and not assignmentFrame(dock2))
  assert(phoneShort1.ZIndex==originalHotZ and touchPage.ZIndex==originalPageZ)
  assert(shown(phoneShort1) and shown(dock1) and not shown(phoneSkill))
  click(dock2,TOUCH);assert(lastEmote=="hi")
  advance(30)
  assert(not shown(phoneShort1) and not shown(dock1))
  click(dock1,TOUCH);assert(skillRequest.last[1]=="town_teleport")
  local before=skillRequest.last
  local away={AbsolutePosition=Vector2.new(20,120)}
  drop(dock1,away,TOUCH)
  assert(not bindings.BoundItem(1,true) and skillRequest.last==before)
  local catch={slot=9,itemId=76,slug="fish_herring",name="Herring",iconKey="",quantity=8,quality=4,kind="material"}
  setRows({ax5,tool1,gold13,catch})
  openMobileBag()
  phoneBag:FindFirstChild("Tab_all").Activated:Fire()
  local caught=pocket:FindFirstChild("Item9")
  local rim=caught:FindFirstChildOfClass("UIStroke")
  assert(rim.Enabled and rim.Color=="589bf5" and math.abs(rim.Thickness*phoneBag:FindFirstChildOfClass("UIScale").Scale-2)<.01)
  assert(caught.BackgroundColor3~="589bf5" and caught.BackgroundTransparency==.1)
  place(caught,245,225);place(phoneShort1,180,650)
  click(caught,TOUCH);assert(hint.Visible and hint:FindFirstChild("ItemName").Text=="Herring")
  hint:FindFirstChild("Dismiss").Activated:Fire()
  drop(caught,phoneShort1,TOUCH)
  assert(bindings.BoundItem(1).quality==4 and phoneShort1:FindFirstChild("ItemCount").Text=="8")
  phoneBag:FindFirstChild("Close").Activated:Fire()
  drop(phoneShort1,away,TOUCH)
  assert(not bindings.BoundItem(1) and bindings.Item(9)==catch and skillRequest.last==before)
 end
 checkTouchCooldowns()
end
local function checkHudProfiles()
 -- Stored values flow through the real GameOptions getter to the real HUD mounts.
 profiles.mobile.Coins={framePx=84,iconPct=74,frameEnabled=false,offsetXPx=-12,offsetYPx=6}

 profiles.mobile.HotbarPage={framePx=36,offsetXPx=-23,offsetYPx=6}
 profiles.mobile.QuickbarSlots={framePx=40,offsetXPx=11,offsetYPx=4}
 profiles.mobile.ActionShortcuts={framePx=27,offsetXPx=-13,offsetYPx=5}
 profiles.mobile.SkillsToggle={framePx=21,iconPct=74,offsetXPx=2}
 profiles.mobile.EmotesToggle={framePx=19,iconPct=85,offsetYPx=-4}
 profiles.mobile.Aim={framePx=54,iconPct=50,frameEnabled=false,offsetXPx=-18,offsetYPx=31}
 profiles.mobile.Attack={framePx=72,iconPct=80,offsetXPx=6,offsetYPx=-29}
 profiles.mobile.Jump={framePx=34,iconPct=150,offsetXPx=11,offsetYPx=7}
 profiles.mobile.QuestToggle={framePx=54,iconPct=50,frameEnabled=true,offsetXPx=15,offsetYPx=-10}
 profiles.mobile.InventoryToggle={framePx=72,iconPct=60,frameEnabled=true,offsetXPx=13,offsetYPx=-8}
 profiles.mobile.Settings={framePx=84,iconPct=125,frameEnabled=true,robloxStyle=false}

 profiles.desktop.SkillsToggle={framePx=56,offsetXPx=12}
 profiles.desktop.EmotesToggle={framePx=49,offsetYPx=-9}
 profiles.desktop.HotbarPage={framePx=29,offsetYPx=-5}
 profiles.desktop.QuickbarSlots={framePx=38,offsetXPx=-16,offsetYPx=-3}
 profiles.desktop.InventoryToggle={framePx=84,iconPct=77,frameEnabled=false,offsetXPx=-21,offsetYPx=13}
 profiles.desktop.QuestToggle={framePx=68,offsetXPx=9,offsetYPx=-16}
 profiles.desktop.Coins={framePx=76,iconPct=83,frameEnabled=true}
 profiles.desktop.Settings={framePx=26,iconPct=90,frameEnabled=false,robloxStyle=false,offsetXPx=60,offsetYPx=18}
 local function artwork(control) return assert(control:FindFirstChild("HudIcon")) end
 local function frac(n,m) return math.abs(n-m)<1e-6 end
 local function framed(control)
  local rim=artwork(control):FindFirstChild("BadgeRim")
  return rim~=nil and rim.Visible
 end
 local function glyph(control)
  return assert(artwork(control):FindFirstChild("HudIcon"))
 end
 width,height=390,740
 wallet:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 assert(coin.Size.X.Offset==84 and plate.Size.Y.Offset==84)
 assert(coin.Position.X.Scale==0 and coin.AnchorPoint.X==0 and coin.Position.X.Offset==-12 and coin.Position.Y.Offset==6)
 local amountPlate=assert(plate:FindFirstChild("AmountBackground"))
 assert(amountPlate.Position.X.Offset==86 and amountPlate.Position.Y.Offset==26)
 assert(framed(coin)) -- Baseline render still has its original frame until switching form factor.
 cache.MobileHudLayout=nil;cache.MobileControlsView=nil -- Simulate fresh Play with a new authored projection.
 local configured=mod("MobileControlsView").Create(ui)
 local bounds=mod("MobileHudLayout").Resolve(width,height,true)
 do
  local original=cache.DevInventoryView
  cache.DevInventoryView=nil
  local bank=mod("DevInventoryView").Create(wallet,plate,mod("DevInventoryConfig"),true,true,true,{},true)
  local barOwner=bank.Hotbar[1].Parent
  assert(bank.Hotbar[1].Size.X.Offset==40 and barOwner.Position.X.Offset==11 and barOwner.Position.Y.Offset==-6)
  assert(bounds.footer.size==40)
  for i,button in ipairs(bank.ActionDock) do
   local box=bounds.skills[i]
   assert(button.Size.X.Offset==27 and button.Position.X.Offset==-box.x-13 and button.Position.Y.Offset==-box.y+5)
   assert(not button:FindFirstChildOfClass("UIStroke"))
  end
  local bag=bank.Gui:FindFirstChild("InventoryPanel")
  local s=bag:FindFirstChildOfClass("UIScale").Scale
  assert(not bag:FindFirstChild("Tab_skills") and not bag:FindFirstChild("Tab_social"))
  bank.SetMenuOpen(true)
  local skills,social=bank.LibraryToggles.skills,bank.LibraryToggles.social
  assert(skills.Visible and social.Visible and glyph(skills).Size.X.Scale==1 and glyph(social).Size.X.Scale==1)
  assert(skills.Size.X.Offset==21 and social.Size.X.Offset==19)
  bank.Gui:Destroy()
  cache.DevInventoryView=original
 end
 assert(configured.aim.Size.X.Offset==54 and bounds.aim.size==54)
 assert(configured.attack.Size.X.Offset==72 and configured.jump.Size.X.Offset==34)
 for _, item in ipairs({{configured.aim,bounds.aim,-18,31},{configured.attack,bounds.attack,6,-29},{configured.jump,bounds.jump,11,7}}) do
    assert(item[1].Position.X.Offset==-item[2].x+item[3] and item[1].Position.Y.Offset==-item[2].y+item[4])
 end
 assert(not configured.gui:FindFirstChild("Skill1") and configured.left.pad.Position.X.Offset==bounds.margin+bounds.stick/2)
 assert(artwork(configured.aim).Size.X.Scale==1)
 assert(glyph(configured.aim).Size.X.Scale==1 and not framed(configured.aim))
 assert(profiles.mobile.Aim.iconPct==50)
 assert(configured.aim:FindFirstChildOfClass("UIStroke").Transparency==1)
 configured.SetAim(character);assert(configured.aim:FindFirstChildOfClass("UIStroke").Transparency==0)
 assert(frac(artwork(configured.attack).Size.X.Scale,.8))
 assert(frac(artwork(configured.jump).Size.X.Scale,1.5))
 profiles.mobile.Aim.frameEnabled=true
 local withFrame=mod("MobileControlsView").Create(ui)
 assert(withFrame.aim.Size.X.Offset==54 and framed(withFrame.aim) and glyph(withFrame.aim).Size.X.Scale==.5)
 withFrame.gui:Destroy()
 profiles.mobile.Aim.frameEnabled=nil
 profiles.mobile.Aim.backgroundOnly=true
 local withBackground=mod("MobileControlsView").Create(ui)
 assert(artwork(withBackground.aim):FindFirstChild("BadgeBackground").Visible and not framed(withBackground.aim))
 assert(glyph(withBackground.aim).Size.X.Scale==.5)
 withBackground.gui.Enabled=true
 withBackground.SetAutomatic(true)
 local active=tweens[#tweens]; assert(active.playing)
 withBackground.gui:Destroy()
 assert(active.cancelled and active.destroyed)
 profiles.mobile.Aim.backgroundOnly=nil
 profiles.mobile.Aim.frameEnabled=true
 profiles.mobile.Aim.iconPct=151
 local invalid=mod("MobileControlsView").Create(ui)
 assert(framed(invalid.aim) and glyph(invalid.aim).Size.X.Scale==.61) -- Invalid authoring data falls back.
 invalid.gui:Destroy()
 assert(configured.aim:FindFirstChildOfClass("UIStroke").Transparency==0)
 assert(not framed(configured.attack) and not framed(configured.jump))
 do
  local art=cache.HudIconArt
  local bindings=art.Bindings
  local attack,jump=profiles.mobile.Attack,profiles.mobile.Jump
  attack.frameEnabled=true;jump.backgroundOnly=true
  -- Approval metadata without an actual exported binding cannot turn frames on.
  art.StandaloneBindings={Attack=true,Jump=true}
  local pending=mod("MobileControlsView").Create(ui)
  assert(not framed(pending.attack) and not framed(pending.jump))
  pending.gui:Destroy()
  bindings.Attack={Image="rbxassetid://777",Rect={1,0,20,20}}
  bindings.Jump={Image="rbxassetid://777",Rect={2,0,20,20}}
  bindings.FrameBadge={Image="rbxassetid://777",Rect={3,0,20,20}}
  local ready=mod("MobileControlsView").Create(ui)
  assert(framed(ready.attack) and artwork(ready.attack):FindFirstChild("BadgeRim").ImageRectOffset.X==3)
  assert(not framed(ready.jump) and artwork(ready.jump):FindFirstChild("BadgeBackground").Visible)
  ready.gui:Destroy()
  bindings.Attack,bindings.Jump,bindings.FrameBadge=nil,nil,nil
  art.StandaloneBindings=nil;attack.frameEnabled=nil;jump.backgroundOnly=nil
 end
 local quest=assert(phone:FindFirstChild("QuestToggle"))
 Input:GetPropertyChangedSignal("TouchEnabled"):Fire()
 plate.AbsolutePosition=Vector2.new(12,510)
 plate:GetPropertyChangedSignal("AbsolutePosition"):Fire()
 assert(mobileToggle.Size.X.Offset==72 and not mobileToggle.Visible and burger.Position.X.Offset==-2)
 do
  local page=touchBar:FindFirstChild("HotbarPage")
  assert(page.Text=="" and page.Size.X.Offset==36 and page.Position.X.Offset==-27 and page.Position.Y.Offset==6)
  assert(not phone:FindFirstChild("SkillsToggle").Visible and not phone:FindFirstChild("EmotesToggle").Visible)
 end
 local panelScale=phoneBag:FindFirstChildOfClass("UIScale").Scale
 assert(quest.Size.X.Offset==54 and not quest.Visible)
 assert(mobileRight.BackgroundColor3==phoneBag:FindFirstChild("Equipment_head").BackgroundColor3 and mobileRight.BackgroundTransparency==0)
 assert(frac(mobileRight:FindFirstChildOfClass("UICorner").CornerRadius.Offset*panelScale,2))
 assert(artwork(mobileToggle).Size.X.Scale==1 and glyph(mobileToggle).Size.X.Scale==.6 and framed(mobileToggle))
 local freshGui=Instance.new("ScreenGui");freshGui.ScreenInsets=Enum.ScreenInsets.CoreUISafeInsets;freshGui.Parent=ui
 local freshPanel=mod("InventoryPanel").Create(freshGui,mod("DevInventoryConfig"))
 local freshQuest=freshPanel.QuestButtons[1]
 local freshScale=freshPanel.Resize(width,height,true)
 freshPanel.Root.AbsoluteSize=Vector2.new(345,250);freshPanel.Root:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 assert(freshPanel.Root.Position.Y.Offset==-75)
 assert(not freshQuest.Visible and not freshPanel.Root:FindFirstChild("QuestToggleMobile"))
 assert(artwork(freshQuest).Size.X.Scale==1 and glyph(freshQuest).Size.X.Scale==.5 and framed(freshQuest))
 freshGui:Destroy()
 local settings=Instance.new("TextButton");settings.Size=UDim2.fromOffset(44,44)
 settings.ClipsDescendants=true
 settings.Parent=ui
 local settingsView=mod("SettingsLauncherView")
 settingsView.Decorate(settings)
 settingsView.Resize(settings,width,height)
 local edge,debugLeft=settingsView.Resolve(width,height)
 assert(framed(settings) and glyph(settings).Size.X.Scale==1.25 and glyph(settings).Size.Y.Scale==1.25)
 assert(artwork(settings).Size.X.Scale==1 and settings.Size.X.Offset==72 and not settings.ClipsDescendants)
 assert(edge==settings.Size.X.Offset and debugLeft==12+edge+4)
 assert(not artwork(settings).ClipsDescendants and artwork(settings):GetAttribute("WorldInputPassthrough"))
 do
  local hits=headerHits
  local guard=mod("UiInputGuard")
  local pressed=point(TOUCH,120,125)
  -- Outside the original hitbox only the enlarged decorative subtree is returned.
  headerHits={glyph(settings):FindFirstChild("AtlasSprite")}
  assert(not guard.IsPointerOverUi(pressed))
  -- Inside, the original button still blocks world input.
  headerHits={headerHits[1],settings}
  assert(guard.IsPointerOverUi(pressed))
  headerHits=hits
 end
 do
  local probe=Instance.new("Frame");probe.Parent=ui
  local icons=mod("HudIcons")
  cache.HudIconArt.GlyphProbe={{2,2,20,20}}
  local _, badge, icon=icons.MountBadge(probe,"GlyphProbe",nil,1.25)
  local vector=assert(icon:FindFirstChildOfClass("Frame"))
  assert(vector.ZIndex>badge:FindFirstChild("BadgeRim").ZIndex)
  imageLoaded=false
  local _, pendingBadge, pendingIcon=icons.MountBadge(probe,"Coins")
  imageLoaded=true
  local waiting=assert(pendingIcon:FindFirstChild("AtlasUnavailable"))
  assert(waiting.ZIndex>pendingBadge:FindFirstChild("BadgeRim").ZIndex)
  probe:Destroy()
 end
 -- PreferredInput alone does not switch profiles; the established form-factor signal does.
 Input.PreferredInput=Enum.PreferredInput.KeyboardAndMouse;Input:GetPropertyChangedSignal("PreferredInput"):Fire()
 assert(framed(settings) and glyph(settings).Size.X.Scale==1.25)
 Input.TouchEnabled=false;Input:GetPropertyChangedSignal("TouchEnabled"):Fire()
 width,height=1280,900
 phone:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 settingsView.Resize(settings,width,height)
 assert(not framed(settings) and glyph(settings).Size.X.Scale==1 and settings.Size.X.Offset==26)
 assert(profiles.desktop.Settings.iconPct==90)
 assert(settings.ClipsDescendants) -- Ordinary-size device profile restores its original clipping.
 assert(framed(coin) and glyph(coin).Size.X.Scale==.83 and coin.Size.X.Offset==76)
 local desktopJournal=phone:FindFirstChild("QuestToggle")
 assert(mobileToggle.Size.X.Offset==84 and desktopJournal.Size.X.Offset==68)
 assert(mobileToggle.Position.X.Offset==-37 and mobileToggle.Position.Y.Offset==-1)
 assert(desktopJournal.Position.X.Offset==-7 and desktopJournal.Position.Y.Offset==-14-84-7-(56+7)-(49+7)-16)
 do
  local skills,emotes=phone:FindFirstChild("SkillsToggle"),phone:FindFirstChild("EmotesToggle")
  local page=touchBar:FindFirstChild("HotbarPage")
  assert(skills.Visible and emotes.Visible and skills.Size.X.Offset==56 and emotes.Size.X.Offset==49)
  assert(skills.Position.X.Offset==-4 and emotes.Position.Y.Offset==-14-84-7-56-7-9)
  assert(page.Size.X.Offset==29 and page.Position.Y.Offset==-5)
  assert(touchBar:FindFirstChild("Shortcut1").Size.X.Offset==38)
  assert(touchBar.Position.X.Offset==-16 and touchBar.Position.Y.Offset==-17)
 end
 assert(settings.Position.X.Offset==72 and settings.Position.Y.Offset==26)
 assert(mobileRight.BackgroundColor3==phoneBag:FindFirstChild("Equipment_head").BackgroundColor3)
 assert(mobileRight:FindFirstChildOfClass("UICorner").CornerRadius.Offset==7)
 assert(not framed(mobileToggle) and artwork(mobileToggle).Size.X.Scale==1)
 assert(glyph(mobileToggle).Size.X.Scale==1 and profiles.desktop.InventoryToggle.iconPct==77)
 Input.TouchEnabled=true;Input:GetPropertyChangedSignal("TouchEnabled"):Fire()
 assert(not framed(coin) and glyph(coin).Size.X.Scale==1 and coin.Size.X.Offset==84)
 assert(profiles.mobile.Coins.iconPct==74)
 local before=plate.Size.X.Offset
 local where=plate.Position
 character:SetAttribute("Gold",12345678)
 assert(plate.Size.X.Offset>before and plate.Position==where and coin.Size.X.Offset==84)
 assert(amountPlate:FindFirstChild("Amount").Text=="12345678")
 width,height=250,220
 wallet:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 coin.AbsoluteSize=Vector2.new(coin.Size.X.Offset,coin.Size.Y.Offset) -- Native layout updates absolute size.
 plate:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 assert(coin.Size.X.Offset==44 and plate.Size.Y.Offset==44 and amountPlate.Position.X.Offset==46)
 assert(mobileToggle.Size.X.Offset==54 and not mobileToggle:FindFirstChild("HudIcon"):FindFirstChild("BadgeBackground").Active)
 assert(burger.Position.X.Scale==1 and burger.Position.X.Offset==-2)
 settingsView.Resize(settings,width,height)
 assert(framed(settings) and artwork(settings).Size.X.Scale==1 and settings.Size.X.Offset==44 and not settings.ClipsDescendants)
 configured.gui:Destroy()
 do -- A fresh Settings mount exercises the native style separately from legacy.
 Input.TouchEnabled=true
 GuiService.ViewportDisplaySize=Enum.DisplaySize.Small
 profiles.mobile.Settings={}
 profiles.desktop.Settings={robloxStyle=false,frameEnabled=true,framePx=60,iconPct=79}
 local settingsView=mod("SettingsLauncherView")
 local button=Instance.new("TextButton")
 button.Parent=ui
 settingsView.Decorate(button)
 local function reflow() settingsView.Resize(button,390,740) end
 reflow()
 local connection=settingsView.WatchGeometry(reflow)
 local function icon() return assert(button:FindFirstChild("HudIcon")) end
 assert(button.Position.X.Offset==0 and button.Position.Y.Offset==0 and button.Size.X.Offset==46)
 assert(button.BackgroundColor3=="000000" and button.BackgroundTransparency==0 and button.Active and button.Text=="")
 assert(button:FindFirstChildOfClass("UICorner").CornerRadius.Scale==.5)
 local function assertSettingsSprite(canvas)
  local art=assert(canvas:FindFirstChild("AtlasSprite"))
  assert(art.Image=="rbxassetid://101433200748201")
  assert(art.ImageRectOffset.X==384 and art.ImageRectOffset.Y==256)
  assert(art.ImageRectSize.X==128 and art.ImageRectSize.Y==128 and art.ImageColor3==nil)
 end
 assert(icon().Size.X.Scale==.61 and not icon():FindFirstChildOfClass("Frame") and not icon():FindFirstChild("BadgeRim"))
 assertSettingsSprite(icon())
 GuiService.TopbarInset={Height=72};GuiService:GetPropertyChangedSignal("TopbarInset"):Fire()
 assert(button.Size.X.Offset==60)
 GuiService.TopbarInset={Height=0};GuiService:GetPropertyChangedSignal("TopbarInset"):Fire()
 assert(button.Size.X.Offset==44)
 GuiService.TopbarInset={Height=36};GuiService:GetPropertyChangedSignal("TopbarInset"):Fire()
 assert(button.Size.X.Offset==32)
 Input.TouchEnabled=false;Input:GetPropertyChangedSignal("TouchEnabled"):Fire();reflow()
 local classicEdge,debugLeft,x,y=settingsView.Resolve(390,740)
 assert(x==12 and y==8 and debugLeft==76 and classicEdge==60 and button.Size.X.Offset==60)
 assert(button.Position.X.Offset==12 and button.Position.Y.Offset==8)
 local rim=assert(icon():FindFirstChild("BadgeRim"));assert(rim.Visible)
 local oldGlyph=assert(icon():FindFirstChild("HudIcon"))
 assert(oldGlyph.Size.X.Scale==.79)
 assertSettingsSprite(oldGlyph)
 profiles.mobile.Settings={framePx=82,iconPct=120,frameEnabled=false}
 Input.TouchEnabled=true;Input:GetPropertyChangedSignal("TouchEnabled"):Fire();reflow()
 local edge,left=settingsView.Resolve(390,740)
 assert(button.BackgroundTransparency==1 and button.Size.X.Offset==82 and edge==82 and left==86)
 assert(button.Position.X.Offset==0 and button.Position.Y.Offset==0 and icon().Size.X.Scale==1)
 assertSettingsSprite(icon())
 assert(not icon():FindFirstChild("BadgeRim") and profiles.mobile.Settings.iconPct==120)
 connection:Disconnect()
 button:Destroy()
 end
end
checkHudProfiles()
do
 (function()
 -- New card starts below a real close/drag strip. Independently derive
 -- scaled extent: X=590.6*scale+38, Y=244.6*scale+22. Gear cells preserve
 -- dimensions; the additional jewelry row consumes only adjusted header spacing.
 local panelModule, config = mod("InventoryPanel"),mod("DevInventoryConfig")
 local originalTestSafe=testSafe
 local skillsProfile,emotesProfile=profiles.mobile.SkillsToggle,profiles.mobile.EmotesToggle
 profiles.mobile.SkillsToggle,profiles.mobile.EmotesToggle=nil,nil
 for _, sample in {{390,740,8,31},{739,300,0,0,58},{659,251,0,0,58},{1024,435,24,0,58},{740,255,37,0,7},{568,320,18,0},{725,320,0,0,58,-58}} do
  width,height=sample[1],sample[2]
  local probe=Instance.new("ScreenGui");probe.ScreenInsets=Enum.ScreenInsets.CoreUISafeInsets;probe.Parent=ui
  local origin=Vector2.new(sample[3],sample[4])
  -- Roblox can report a different absolute origin for the ScreenGui itself:
  -- window coordinates still follow the declared inset mode.
  probe.AbsolutePosition=Vector2.new(origin.X,origin.Y+(sample[6] or 0))
  local coreTop=origin.Y
  testSafe={Min=origin,Max=Vector2.new(origin.X+width,origin.Y+height)}
  local testDeviceSafe=if sample[5] then {Min=Vector2.new(origin.X,coreTop-sample[5]),Max=testSafe.Max} else nil
  testSafe.Device=testDeviceSafe
  local fresh=panelModule.Create(probe,config)
  local scale=fresh.Resize(width,height,true)
  local xSize,ySize=fresh.Root.Size.X.Offset*scale,fresh.Root.Size.Y.Offset*scale
  local expectedScale=math.min(1,(width-62)/590.6,(height-46)/244.6)
  local oldScale=math.min(1,(width-62)/590.6,(height-41)/274.6)
  assert(math.abs(scale-expectedScale)<.00001 and scale>=oldScale-.00001,"mobile slot dimensions were reduced")
  assert(math.abs(xSize-(590.6*scale+38))<.003 and math.abs(ySize-(244.6*scale+22))<.003)
  local gearSlot=fresh.Root:FindFirstChild("Equipment_head")
  local surface=fresh.Root:FindFirstChild("InventorySurface")
  assert(math.abs(gearSlot.Size.X.Offset*scale-(40.2*scale+4))<.001)
  assert(math.abs(fresh.Close.Size.X.Offset*scale-34*scale)<.001)
  assert(math.abs(fresh.Tabs.all.Size.Y.Offset*scale-32*scale)<.001)
  assert(math.abs((fresh.Tabs.all.Position.Y.Offset-surface.Position.Y.Offset)*scale-5)<.001)
  assert(fresh.Close.Position.Y.Offset+fresh.Close.Size.Y.Offset<surface.Position.Y.Offset)
  assert(not fresh.Root:FindFirstChild("Title"))
  local armor=assert(fresh.Root:FindFirstChild("Equipment_armor"))
  for _,slot in {"upper","lower","gloves","boots","shoulders"} do assert(not fresh.Root:FindFirstChild("Equipment_"..slot)) end
  local jewelry=fresh.Root:FindFirstChild("Equipment_amulet")
  local ring=fresh.Root:FindFirstChild("Equipment_ring_right")
  assert(jewelry.Position.Y.Offset==ring.Position.Y.Offset and jewelry.Size.X.Offset==armor.Size.X.Offset)
  assert(jewelry.Position.Y.Offset>armor.Position.Y.Offset+armor.Size.Y.Offset)
  assert(fresh.Hands.Position.Y.Offset>ring.Position.Y.Offset+ring.Size.Y.Offset)
  assert(fresh.Hands.Position.Y.Offset+fresh.Hands.Size.Y.Offset<fresh.Root.Size.Y.Offset)
  fresh.Root.AbsoluteSize=Vector2.new(xSize,ySize)
  fresh.Root.Visible=true;fresh.Root:GetPropertyChangedSignal("Visible"):Fire()
  fresh.Root:GetPropertyChangedSignal("AbsoluteSize"):Fire()
  local center=fresh.Root.Position.Y.Scale*height+fresh.Root.Position.Y.Offset
  local oldCenter=math.clamp(height*.5-45,8+ySize*.5,height-8-ySize*.5)
  local lift=oldCenter-center
  local expectedLift=math.clamp(oldCenter-ySize*.5-1,0,30)
  assert(math.abs(lift-expectedLift)<.001,"opening did not use all available safe lift")
  local top=center-ySize*.5+origin.Y
  local deviceTop=if testDeviceSafe then testDeviceSafe.Min.Y else origin.Y
  assert(top>=deviceTop-.001 and top+ySize<=origin.Y+height-7)
  assert(top+fresh.Close.Position.Y.Offset*scale>=coreTop-.001)
  assert(top+(fresh.Close.Position.Y.Offset+fresh.Close.Size.Y.Offset)*scale<=top+surface.Position.Y.Offset*scale)
  local header=fresh.Root:FindFirstChild("InventoryDragHeader")
  assert(top+header.Size.Y.Offset*scale>=coreTop+math.min(24,header.Size.Y.Offset*scale)-.001)
  probe:Destroy()
 end
 testSafe=originalTestSafe
 profiles.mobile.SkillsToggle,profiles.mobile.EmotesToggle=skillsProfile,emotesProfile
 local origin=Vector2.new(37,18)
 width,height=844,390
 workspace.CurrentCamera={ViewportSize=Vector2.new(width+2*origin.X,height+2*origin.Y)}
 Input.TouchEnabled=true
 Input:GetPropertyChangedSignal("TouchEnabled"):Fire()
 phone.AbsolutePosition=origin
 phone:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 phoneBag:FindFirstChild("Close").Activated:Fire()
 local liveShort=assert(phone:FindFirstChild("ActionShortcut1"))
 assert(liveShort.Visible and not phoneBag.Visible)
 -- Real MobileInputController, UiInputGuard and actual View nodes. This fixture
 -- models native hit-testing of visible transparent Frames as well as buttons.
 Input.TouchStarted,Input.TouchMoved,Input.TouchEnded,Input.TouchPinch=sig(),sig(),sig(),sig()
 Input.GetMouseLocation=function()return Vector2.new(origin.X+width*.62,origin.Y+height*.31)end
 Input.TextBoxFocused,Input.TextBoxFocusReleased=sig(),sig()
 GuiService.MenuOpened,GuiService.MenuClosed=sig(),sig()
 for _, old in ui:GetChildren() do
  if old.Name=="Game1MobileControls" then old:Destroy() end
 end
 character.Parent=Instance.new("Folder")
 local moving,look,pinches,attacks=0,0,0,0
 local attackHeld=false
 local lastPinchRatio=nil
 mod("MobileInputController").Start({
  SetTouchMovement=function(axis,held) if held and axis.Magnitude>0 then moving+=1 end end,
  SetTouchJumpHeld=function()end,RequestJump=function()end,
 },{
  AutoAimTarget=function()return nil end,ToggleAutoAim=function()end,AutoAimChanged=function()end,
  RotateTouch=function(delta) if delta.Magnitude>0 then look+=1 end end,PinchZoom=function(previous,current)pinches+=1;lastPinchRatio=previous/current end,
 },{
  SetAttackHeld=function(_,held)attackHeld=held end,SetAutomaticAttack=function(enabled)return enabled end,
  AutomaticAttackChanged=function()end,RequestAttack=function()attacks+=1 end,
 })
 local touchGui=assert(ui:FindFirstChild("Game1MobileControls"))
 touchGui.AbsolutePosition=origin
 local function hits(_,x,y)
  local out={}
  for _,screen in {phone,touchGui} do
   if screen.Enabled then
    for _,widget in screen:GetChildren() do
     if widget:IsA("GuiObject") and widget.Visible then
      local box=rectangle(widget,origin)
      if x>=box.x and x<box.right and y>=box.y and y<box.bottom then table.insert(out,widget) end
     end
    end
   end
  end
  return out
 end
 local getHits=ui.GetGuiObjectsAtPosition;ui.GetGuiObjectsAtPosition=hits
 Input.TouchPinch:Fire({},1,0,Enum.UserInputState.Begin,true)
 Input.TouchPinch:Fire({},1.25,0,Enum.UserInputState.Change,true)
 Input.TouchPinch:Fire({},1.25,0,Enum.UserInputState.End,true)
 assert(pinches==1,"native Studio pinch was not routed")
 local p1=point(TOUCH,origin.X+width*.60,origin.Y+height*.32)
 local p2=point(TOUCH,origin.X+width*.72,origin.Y+height*.35)
 function p1:GetPropertyChangedSignal()return sig()end
 function p2:GetPropertyChangedSignal()return sig()end
 Input.TouchStarted:Fire(p1,false);Input.TouchStarted:Fire(p2,false)
 Input.TouchPinch:Fire({},1,0,Enum.UserInputState.Begin,true)
 Input.TouchPinch:Fire({},1.2,0,Enum.UserInputState.Change,true)
 assert(pinches==1,"native event duplicated a two-touch gesture")
 Input.TouchEnded:Fire(p1,false);Input.TouchEnded:Fire(p2,false)
 Input.TouchPinch:Fire({},1.2,0,Enum.UserInputState.End,true)

 local function dragWorld(x,y)
  local finger=point(TOUCH,x,y)
  local changed=sig();function finger:GetPropertyChangedSignal()return changed end
  Input.TouchStarted:Fire(finger,false)
  finger.Position=Vector2.new(x+25,y-15)
  Input.TouchMoved:Fire(finger,false)
  Input.TouchEnded:Fire(finger,false)
 end
 dragWorld(origin.X+60,origin.Y+height-65)
 assert(moving>0 and look==0,"a transparent HUD owner intercepted the joystick")
 local oldMoves=moving
 dragWorld(origin.X+width*.62,origin.Y+height*.31)
 assert(look==1 and moving==oldMoves,"a transparent HUD owner intercepted free-look")
 local short=rectangle(liveShort,origin)
 dragWorld((short.x+short.right)*.5,(short.y+short.bottom)*.5)
 assert(look==1 and moving==oldMoves,"an actual skill shortcut leaked touch to the world")
 openMobileBag()
 assert(phoneBag.Visible and touchGui.Enabled)
 phoneBag:FindFirstChild("Tab_all").Activated:Fire()
 assert(liveShort.Visible and assignmentFrame(liveShort))
 local guard=mod("UiInputGuard")
 local function freePoint(left)
  for y=height-25,25,-20 do for x=if left then 20 else math.ceil(width*.6),if left then math.floor(width*.28) else width-20,20 do
   if (not left or y>height*.55) and not guard.BlocksWorldInput(point(TOUCH,origin.X+x,origin.Y+y),false) then return origin.X+x,origin.Y+y end
  end end
 end
 local lx,ly=freePoint(true);assert(lx,"open inventory covers every movement zone")
 dragWorld(lx,ly);assert(moving>oldMoves and look==1,"movement unavailable with inventory open")
 local moved=moving
 local cx,cy=freePoint(false);assert(cx,"open inventory covers every camera zone")
 dragWorld(cx,cy);assert(look==2 and moving==moved,"camera unavailable outside inventory")
 local bounds=rectangle(phoneBag,origin)
 dragWorld((bounds.x+bounds.right)*.5,(bounds.y+bounds.bottom)*.5)
 assert(look==2 and moving==moved,"inventory click leaked into world")
 phoneBag:FindFirstChild("Close").Activated:Fire()
 assert(touchGui.Enabled and not assignmentFrame(liveShort))
 dragWorld(origin.X+width*.62,origin.Y+height*.31)
 assert(look==3,"camera unavailable after inventory close")
 -- Real GUI InputBegan may be raised when a held pointer slides over Attack.
 local attackButton=assert(touchGui:FindFirstChild("Attack"))
 local attackBounds=rectangle(attackButton,origin)
 local ax,ay=(attackBounds.x+attackBounds.right)*.5,(attackBounds.y+attackBounds.bottom)*.5
 local function newFinger(x,y)
  local finger=point(TOUCH,x,y);finger.UserInputState=Enum.UserInputState.Begin
  function finger:GetPropertyChangedSignal()return sig()end
  return finger
 end
 local cameraFinger=newFinger(origin.X+width*.62,origin.Y+height*.31)
 local beforeLook=look
 Input.TouchStarted:Fire(cameraFinger,false)
 cameraFinger.UserInputState=Enum.UserInputState.Change;cameraFinger.Position=Vector2.new(ax,ay)
 attackButton.InputBegan:Fire(cameraFinger);Input.TouchMoved:Fire(cameraFinger,false)
 assert(look==beforeLook+1 and attacks==0 and not attackHeld,"camera gesture became attack while crossing button")
 -- Even a relayed Begin must not take over an already-owned finger.
 cameraFinger.UserInputState=Enum.UserInputState.Begin;attackButton.InputBegan:Fire(cameraFinger)
 cameraFinger.UserInputState=Enum.UserInputState.Change;cameraFinger.Position=Vector2.new(ax+10,ay-10);Input.TouchMoved:Fire(cameraFinger,false)
 assert(look==beforeLook+2 and attacks==0 and not attackHeld,"duplicate Begin stole camera gesture")
 local attackFinger=newFinger(ax,ay)
 Input.TouchStarted:Fire(attackFinger,true);attackButton.InputBegan:Fire(attackFinger)
 assert(attacks==1 and attackHeld,"independent new attack touch was not accepted")
 Input.TouchEnded:Fire(attackFinger,false);assert(not attackHeld)
 Input.TouchEnded:Fire(cameraFinger,false)
 -- Native GUI event may precede the global TouchStarted event.
 attackFinger=newFinger(ax,ay);attackButton.InputBegan:Fire(attackFinger);Input.TouchStarted:Fire(attackFinger,true)
 assert(attacks==2 and attackHeld,"initial attack press lost when GUI event arrived first")
 attackFinger.UserInputState=Enum.UserInputState.Change;attackFinger.Position=Vector2.new(origin.X+width*.62,origin.Y+height*.31);Input.TouchMoved:Fire(attackFinger,false)
 assert(attackHeld and attacks==2,"holding Attack outside button was cancelled")
 Input.TouchEnded:Fire(attackFinger,false);assert(not attackHeld)
 -- Both contacts inside the permitted 83%, including a provisional stick there, pinch in either order.
 local function pair(reverse)
  local leftFinger=newFinger(origin.X+width*.25,origin.Y+height-65)
  local rightFinger=newFinger(origin.X+width*.62,origin.Y+height*.31)
  local baselineMoves,baselineLook,baselinePinches=moving,look,pinches
  if reverse then Input.TouchStarted:Fire(rightFinger,false);Input.TouchStarted:Fire(leftFinger,false)
  else Input.TouchStarted:Fire(leftFinger,false);Input.TouchStarted:Fire(rightFinger,false) end
  rightFinger.UserInputState=Enum.UserInputState.Change
  local original=rightFinger.Position
  rightFinger.Position=Vector2.new(original.X+40,original.Y);Input.TouchMoved:Fire(rightFinger,false)
  assert(pinches==baselinePinches+1 and lastPinchRatio<1 and moving==baselineMoves and look==baselineLook,"wide pinch did not zoom in")
  rightFinger.Position=original;Input.TouchMoved:Fire(rightFinger,false)
  assert(pinches==baselinePinches+2 and lastPinchRatio>1,"narrow pinch did not zoom out")
  attackButton.InputBegan:Fire(rightFinger);assert(attacks==2 and not attackHeld,"pinch triggered attack over button")
  Input.TouchEnded:Fire(leftFinger,false);Input.TouchEnded:Fire(rightFinger,false)
 end
 pair(false);pair(true)
 -- The excluded left zone never becomes pinch, including before movement commits.
 for _,reverse in {false,true} do
  local leftFinger=newFinger(origin.X+width*.10,origin.Y+height-65)
  local rightFinger=newFinger(origin.X+width*.62,origin.Y+height*.31)
  local p,l,m=pinches,look,moving
  if reverse then Input.TouchStarted:Fire(rightFinger,false);Input.TouchStarted:Fire(leftFinger,false)
  else Input.TouchStarted:Fire(leftFinger,false);Input.TouchStarted:Fire(rightFinger,false) end
  rightFinger.Position=Vector2.new(rightFinger.Position.X+40,rightFinger.Position.Y);Input.TouchMoved:Fire(rightFinger,false)
  leftFinger.Position=Vector2.new(leftFinger.Position.X+45,leftFinger.Position.Y);Input.TouchMoved:Fire(leftFinger,false)
  assert(pinches==p and look==l+1 and moving>m,"excluded left finger lost independent movement/camera")
  Input.TouchEnded:Fire(leftFinger,false);Input.TouchEnded:Fire(rightFinger,false)
 end
 -- Even an excluded free-look touch in the upper-left must not be stolen by native pinch later.
 local excluded=newFinger(origin.X+width*.10,origin.Y+height*.25)
 local permitted=newFinger(origin.X+width*.62,origin.Y+height*.31)
 local p=pinches
 Input.TouchStarted:Fire(permitted,false);Input.TouchStarted:Fire(excluded,false)
 local movedPosition=Vector2.new(origin.X+width*.4,origin.Y+height*.25)
 excluded.Position=movedPosition;Input.TouchMoved:Fire(excluded,false)
 Input.TouchPinch:Fire({permitted.Position,movedPosition},1,0,Enum.UserInputState.Begin,false)
 Input.TouchPinch:Fire({permitted.Position,movedPosition},1.2,0,Enum.UserInputState.Change,false)
 assert(pinches==p,"native fallback stole a touch which started outside the zone")
 Input.TouchEnded:Fire(excluded,false);Input.TouchEnded:Fire(permitted,false)
 Input.TouchPinch:Fire({},1,0,Enum.UserInputState.End,false)
 -- An actually engaged movement stick remains independent of a free-look finger.
 local moveFinger=newFinger(origin.X+60,origin.Y+height-65);Input.TouchStarted:Fire(moveFinger,false)
 moveFinger.UserInputState=Enum.UserInputState.Change;moveFinger.Position=Vector2.new(origin.X+95,origin.Y+height-65);Input.TouchMoved:Fire(moveFinger,false)
 local baselinePinches,baselineLook=pinches,look
 local lookFinger=newFinger(origin.X+width*.62,origin.Y+height*.31);Input.TouchStarted:Fire(lookFinger,false)
 lookFinger.Position=Vector2.new(lookFinger.Position.X+25,lookFinger.Position.Y);Input.TouchMoved:Fire(lookFinger,false)
 assert(look==baselineLook+1 and pinches==baselinePinches,"committed movement was stolen by pinch")
 Input.TouchEnded:Fire(moveFinger,false);Input.TouchEnded:Fire(lookFinger,false)
 -- Native mobile pinch uses the touch positions and continues across HUD boundaries.
 local positions={Vector2.new(origin.X+width*.55,origin.Y+height*.25),Vector2.new(origin.X+width*.70,origin.Y+height*.32)}
 baselinePinches=pinches
 local excludedPositions={Vector2.new(origin.X+width*.10,origin.Y+height*.25),positions[2]}
 Input.TouchPinch:Fire(excludedPositions,1,0,Enum.UserInputState.Begin,false)
 Input.TouchPinch:Fire(positions,1.25,0,Enum.UserInputState.Change,false)
 Input.TouchPinch:Fire(positions,1.25,0,Enum.UserInputState.End,false)
 assert(pinches==baselinePinches,"native pinch started in excluded region")
 Input.TouchPinch:Fire(positions,1,0,Enum.UserInputState.Begin,false)
 Input.TouchPinch:Fire({positions[1],Vector2.new(ax,ay)},1.25,0,Enum.UserInputState.Change,true)
 assert(pinches==baselinePinches+1 and lastPinchRatio<1 and attacks==2,"native pinch was blocked by crossing HUD")
 Input.TouchPinch:Fire(positions,1.25,0,Enum.UserInputState.End,false)
 ui.GetGuiObjectsAtPosition=getHits
 workspace.CurrentCamera=nil
 print("PASS: inventory keeps slot sizes; top content 5px, Close outside card and reachable, jewelry row, safe lift, joystick/camera, action hits and modal recovery.")
 end)()
end
print("PASS: real HUD owners translate signed offsets independently for both profiles; mobile journal converts screen pixels under UIScale; background-only and active Aim ring verified.")
print("PASS: Roblox and classic Settings share the same untinted atlas sprite; black circle, Core-safe position, and style-specific sizing remain distinct.")
print("PASS: frameless HUD glyphs fill fitted button sizes; framed percentages are restored and baked controls retain their settings; hitboxes and input unchanged.")
do
  local gradeModule=mod("ItemGrade")
  assert(gradeModule.Weapon(cache.ItemCatalog.Get(202))=="SSS+")
  assert(gradeModule.Weapon(cache.ItemCatalog.Get(76))==nil)
  assert(gradeModule.Color("D")==gradeModule.Color("C") and gradeModule.Color("D")=="65b66b")
  assert(gradeModule.Color("B")==gradeModule.Color("A") and gradeModule.Color("A")=="5599e8")
  assert(gradeModule.Color("S")==gradeModule.Color("S+") and gradeModule.Color("S+")=="b378ea")
  assert(gradeModule.Color("SS")==gradeModule.Color("SS+") and gradeModule.Color("SS+")=="ea6864")
  assert(gradeModule.Color("SSS")==gradeModule.Color("SSS+") and gradeModule.Color("SSS+")=="edc35b")
  assert(gradeModule.Color(nil)==nil)
  local gradeSlot=mod("InventorySlotVisual").Create(ui,"GradeProbe",3,
    {Empty="black",Unillustrated="black",Ink="white",Badge={Background="gold",Text="black"},FillTransparency=0},{})
  gradeSlot.Resize(46,1)
  gradeSlot.Draw({itemId=202,slug="test_bow",name="Bow",quantity=1,upgradeRank=20,iconKey="sample_art"})
  gradeSlot.SetGrade("SSS+",Color3.fromRGB(88,155,245))
  local badge=assert(gradeSlot.Button:FindFirstChild("GradeBadge"))
  local label=badge
  assert(badge.Visible and label.Text=="SSS+" and badge.Size.X.Offset<=math.floor(46*.76))
  assert(badge.Position.X.Offset==4 and badge.Position.Y.Offset==1 and badge.Position.X.Offset+badge.Size.X.Offset<=44)
  assert(badge:IsA("TextLabel") and badge.BackgroundTransparency==1 and badge.TextColor3==Color3.fromRGB(88,155,245))
  assert(#badge:GetChildren()==0 and badge.Font==Enum.Font.BuilderSansExtraBold and not badge.Active and badge.TextStrokeTransparency==.2)
  assert(gradeSlot.Button:FindFirstChild("UpgradeRank").AnchorPoint.Y==1)
  local wide=badge.Size.X.Offset
  gradeSlot.SetGrade("D",Color3.fromRGB(200,206,216))
  assert(label.Text=="D" and badge.Size.X.Offset<wide)
  gradeSlot.Resize(24,.65)
  gradeSlot.SetGrade("SSS+",Color3.fromRGB(88,155,245))
  assert(label.Text=="SSS+" and badge.Size.X.Offset<=math.floor(24*.76) and label.TextSize>=1)
  assert(badge.Position.X.Offset==math.ceil(4/.65) and badge.Position.Y.Offset==math.ceil(1/.65) and badge.Position.X.Offset+badge.Size.X.Offset<=24-math.ceil(2/.65))
  gradeSlot.Draw(nil);gradeSlot.SetGrade(nil,nil);assert(not badge.Visible)
  gradeSlot.Button:Destroy()
  print("PASS: plain colored grade lettering without background and optical margin correction, SSS+ fit at 46/24, canonical grade palette, rank collision and empty cleanup.")
 end
local FishSlot=require(node("InventorySlotVisual")).Create(ui,"FishQualityProbe",3,
 {Empty="black",Unillustrated="black",Ink="white",Badge={Background="gold",Text="black"},FillTransparency=0},{})
FishSlot.Resize(64,1)
-- InventoryPanel is raised by 30 before a newly caught fish creates its lazy decoration.
FishSlot.Button.ZIndex=33
FishSlot.Draw({itemId=76,slug="fish_herring",name="Herring",iconKey="",quantity=1,quality=3})
local stars=assert(FishSlot.Button:FindFirstChild("FishQuality"))
assert(stars.Visible and #stars:GetChildren()==5 and stars.ZIndex==FishSlot.Button.ZIndex+6)
for i=1,5 do local star=assert(stars:FindFirstChild("Star"..i));assert(star.Visible and star.Text==utf8.char(0x2605) and star.TextSize>1 and star.ZIndex==FishSlot.Button.ZIndex+7 and star.TextColor3==(if i<=3 then Color3.fromRGB(255,217,102) else Color3.fromRGB(107,101,112))) end
assert(FishSlot.Button:FindFirstChild("ItemPlaceholder").Position.Y.Offset>3)
FishSlot.Draw({itemId=76,slug="fish_herring",name="Herring",iconKey="",quantity=1,quality=5})
assert(stars.Visible)
for _,star in ipairs(stars:GetChildren())do assert(star.TextColor3==Color3.fromRGB(255,217,102)) end
FishSlot.Resize(44,.65)
assert(stars.Visible and stars.Size.Y.Offset>0)
assert(stars:FindFirstChild("Star5").TextSize>1)
FishSlot.Draw(nil);assert(not stars.Visible)
FishSlot.Button:Destroy()
do
 local oldGet=cache.ItemCatalog.Get
 cache.ItemCatalog.Get=function(id)if id==999 then return {description=string.rep("A very long description with details. ",100)} end return oldGet(id) end
 local popup=mod("InventoryItemPopup").Create(ui,mod("InventoryPanel").ButtonStyle)
 popup.Resize(390,240,1,true)
 popup.Render({itemId=999,slug="long_item",name="A long item name",quantity=2,kind="material"},"use",false)
 local box=popup.Root
 local scroll=box:FindFirstChild("DescriptionScroll")
 assert(box.Visible and box.Size.X.Offset<=370 and box.Size.Y.Offset<=216 and box.Position.Y.Offset>=8
  and box.Position.Y.Offset+box.Size.Y.Offset<=240-8 and scroll.CanvasSize.Y.Offset>scroll.Size.Y.Offset and scroll.ScrollBarThickness==4)
 assert(popup.Use.Position.Y.Offset+popup.Use.Size.Y.Offset<=box.Size.Y.Offset-10)
 popup.Render({itemId=76,slug="fish_herring",name="Herring",quantity=5,quality=2,kind="material"},nil,false)
 assert(box.Size.Y.Offset<165 and scroll.Visible and not popup.Use.Visible)
 popup.Resize(390,300,1,true)
 local blade={itemId=202,slug="test_bow",name="Bow",quantity=1,kind="weapon",upgradeRank=2,upgradeScrollId=94,upgradeScrollCount=3,upgradeGrade="D",upgradeChance=90,upgradeFailureRank=2,upgradeMax=10,weaponAttack=23}
 popup.Render(blade,"equip",false)
 assert(popup.Upgrade.Visible and popup.Upgrade.Interactable and popup.Upgrade.Text:find("+3",1,true) and popup.Upgrade.Text:find("90%",1,true))
 assert(box:FindFirstChild("ItemName").Text:find("+2",1,true) and box:FindFirstChild("UpgradeWarning").Text:find("+2",1,true))
 local prefix=box:FindFirstChild("ItemGrade");local dot=box:FindFirstChild("GradeSeparator");local label=box:FindFirstChild("ItemName")
 assert(prefix.Visible and prefix.Text=="SSS+" and prefix.TextColor3=="edc35b" and dot.Visible and dot.Text==utf8.char(0xB7))
 assert(prefix.Size.X.Offset>0 and prefix.Position.X.Offset+prefix.Size.X.Offset<dot.Position.X.Offset)
 assert(dot.Position.X.Offset+dot.Size.X.Offset<label.Position.X.Offset and dot.Size.Y.Offset==label.Size.Y.Offset)
 assert(not box:FindFirstChild("ItemSummary").Text:find(utf8.char(0xB7),1,true))
 assert(popup.Upgrade.Position.Y.Offset+popup.Upgrade.Size.Y.Offset<=box.Size.Y.Offset-10)
 blade.upgradeScrollCount=0;popup.Render(blade,"equip",false);assert(not popup.Upgrade.Interactable)
 blade.upgradeScrollCount=1;popup.Render(blade,"equip",true);assert(not popup.Upgrade.Interactable)
 cache.ItemCatalog.Get=oldGet
 box:Destroy()
end
do
 -- Real popup owner with moved-screen coordinates, not fixed menu placement.
 local screen=Instance.new("ScreenGui");screen.AbsolutePosition=Vector2.new(21,37);screen.Parent=ui
 local bag=Instance.new("Frame");bag.AbsolutePosition=Vector2.new(221,117);bag.AbsoluteSize=Vector2.new(640,510);bag.Parent=screen
 local source=Instance.new("TextButton");source.AbsoluteSize=Vector2.new(64,64);source.Parent=bag
 local popup=mod("InventoryItemPopup").Create(screen,mod("InventoryPanel").ButtonStyle,bag)
 popup.Resize(1280,720,1,false)
 local row={itemId=76,slug="fish_herring",name="Herring",quantity=5,quality=2,kind="material"}
 source.AbsolutePosition=Vector2.new(235,240)
 popup.Render(row,nil,false,source)
 local card=popup.Root;local cardWidth=card.Size.X.Offset
 assert(card.Visible and card.Position.X.Offset+cardWidth<=source.AbsolutePosition.X-screen.AbsolutePosition.X-6)
 assert(not card:FindFirstChild("ItemGrade").Visible and not card:FindFirstChild("GradeSeparator").Visible)
 source.AbsolutePosition=Vector2.new(775,240);source:GetPropertyChangedSignal("AbsolutePosition"):Fire()
 assert(card.Position.X.Offset>=source.AbsolutePosition.X-screen.AbsolutePosition.X+source.AbsoluteSize.X+6)
 source.AbsolutePosition=Vector2.new(1240,670);source:GetPropertyChangedSignal("AbsolutePosition"):Fire()
 assert(card.Position.X.Offset+cardWidth<=1280-8 and card.Position.Y.Offset+card.Size.Y.Offset<=720-8)
 source.Visible=false;source:GetPropertyChangedSignal("Visible"):Fire();assert(not card.Visible)
 source.Visible=true;source:GetPropertyChangedSignal("Visible"):Fire();assert(card.Visible)
 popup.Render(nil,nil,false);assert(not card.Visible)
 screen:Destroy()
 print("PASS: grade dot and name align, popup chooses minimum-inventory-overlap side, follows moved source and clamps to viewport.")
end
do
 local modalGui=Instance.new("ScreenGui");modalGui.Parent=ui
 local confirmed,closed=nil,false
 local modal=mod("WeaponUpgradeModal").Create(modalGui,mod("DevInventoryConfig"),cache.EnchantPresetData.presentation,function()closed=true end,function(r)confirmed=r end)
 local overlay=modalGui:FindFirstChild("WeaponUpgradeModal");local card=overlay:FindFirstChild("Card")
 local list=card:FindFirstChild("Weapons");local action=card:FindFirstChild("Upgrade")
 local blade={slot=1,itemId=202,slug="test_bow",name="Bow",quantity=1,instanceId="bow",upgradeRank=2,upgradeMax=10,upgradeChance=90,upgradeFailureRank=2,upgradeScrollId=94}
 local sword=table.clone(blade);sword.instanceId="sword";sword.upgradeRank=0
 modal.Open("D",nil);modal.Update({blade,sword},2)
 local actualW,actualH=width,height;width,height=1280,720;modalGui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
 assert(overlay.Size.Y.Offset==270 and not list.ScrollingEnabled and list.ScrollBarThickness==0)
 local axe=table.clone(blade);axe.instanceId="axe"
 local dagger=table.clone(blade);dagger.instanceId="dagger"
 modal.Update({blade,sword,axe,dagger},2)
 assert(overlay.Size.Y.Offset==328 and list.Size.Y.Offset==176 and list.CanvasSize.Y.Offset==234 and list.ScrollingEnabled and list.ScrollBarThickness==4)
 modal.Update({blade,sword,axe},2)
 assert(overlay.Size.Y.Offset==328 and not list.ScrollingEnabled and list.ScrollBarThickness==0)
 modal.Update({blade,sword},2)
 assert(overlay.Size.Y.Offset==270)
 local resultTap=card:FindFirstChild("ResultContinueTap")
 assert(not resultTap.Visible)
 assert(overlay.Visible and card:FindFirstChild("Title").Text=="Upgrade Weapon D" and #list:GetChildren()==2 and not action.Interactable)
 list:FindFirstChild("Weapon_bow").Activated:Fire()
 assert(list:FindFirstChild("Weapon_bow"):FindFirstChild("Selection").Enabled and not list:FindFirstChild("Weapon_sword"):FindFirstChild("Selection").Enabled and action.Interactable)
 assert(tweens[#tweens].info.time==.35 and tweens[#tweens].info.repeatCount==-1)
 action.Activated:Fire();assert(confirmed==blade)
 modal.Begin();assert(action.Interactable and action.Text=="Cancel" and not card:FindFirstChild("Dismiss").Interactable and tweens[#tweens].info.time==1)
 modal.Commit();assert(not action.Interactable and action.Text=="Applying...")
 modal.Result(blade,{success=true,rank=3});assert(card:FindFirstChild("Result").Visible and card:FindFirstChild("Result"):FindFirstChild("ResultRank").Text=="+3")
 local resultHeader=card:FindFirstChild("Title")
 assert(resultTap.Position.Y.Offset==resultHeader.Position.Y.Offset+resultHeader.Size.Y.Offset and resultTap.Size.Y.Scale==1 and resultTap.Size.Y.Offset==-resultTap.Position.Y.Offset)
 local beforeResultDrag=overlay.Position
 headerHits={resultHeader}
 resultHeader.InputBegan:Fire(point(M1,440,220));Input.InputChanged:Fire(point(MOVE,470,240));Input.InputEnded:Fire(point(M1,470,240))
 assert(overlay.Position.X.Offset==beforeResultDrag.X.Offset+30 and overlay.Position.Y.Offset==beforeResultDrag.Y.Offset+20 and resultTap.Visible and card:FindFirstChild("Result").Visible and not list.Visible)
 headerHits={}
 print("PASS: Upgrade result header drag remains in result phase; body click continues")
 local newer=table.clone(blade);newer.upgradeRank=3;modal.Update({newer,sword},1);assert(resultTap.Visible);resultTap.Activated:Fire();assert(not resultTap.Visible)
 assert(list.Visible and list:FindFirstChild("Weapon_bow"):FindFirstChild("Name").Text=="Bow +3")
 modal.Begin();modal.Result(newer,{success=false,rank=2});assert(card:FindFirstChild("Result"):FindFirstChild("ResultRank").Text=="+2")
 modal.Update({sword},0);resultTap.Activated:Fire();assert(not action.Interactable and #list:GetChildren()==1 and overlay.Size.Y.Offset==212 and not resultTap.Visible)
 width,height=actualW,actualH
 card:FindFirstChild("Dismiss").Activated:Fire();assert(closed);modal.Hide();assert(not overlay.Visible)
 modalGui:Destroy()
 print("PASS: scroll grade modal, two independent selectable weapons, gold flash, 1s progress, compact 1/2/3 rows, scroll beyond three, click-anywhere receipt, refresh.")
end
return true
`;
try {
 for (const [name,path] of Object.entries(modules)) vm.loadstring(read(path),name,true);
 const source=[pre,...Object.entries(modules).map(([name,path])=>'defs.'+name+'=function()\n'+read(path)+'\nend'),"local ok,value=xpcall(function()\n"+post+"\nend,debug.traceback) if not ok then error(value,0) end return ok"].join('\n');
 try {assert.deepEqual(await vm.loadstring(source,'inventory-slot-attach',true)(),[true]);} catch(e) {const i=Number(String(e).match(/:([0-9]+):/)?.[1]); if(i) console.error(source.split(String.fromCharCode(10)).slice(i-3,i+2).join(String.fromCharCode(10))); throw e;}
console.log("PASS: identical Key/Skills/Emotes fills in both profiles; desktop All/Gear/Materials grids lack a decorative rim, equipment and controls use dark fills, active/disabled states and foreground rims preserved.");
 console.log('PASS: PC/touch assignment rims and live foreground hotbar/page control, exact restoration, overlapping drop priority, and emote/skill gestures.');
 console.log('PASS: distinct town/house art and ID-only intents on desktop and touch, no destination toggle, Skills tab localized fallback, independent server-confirmed skill icon cooldown, clockwise quarters, active countdown, expiry, failure notices, rebind, page and touch');
 console.log('PASS: Controller.Attach pointer/keyboard/touch; inventory item information and consumption; confirmed hotbar toggles, same-GUID double click, GUID drop to either hand, native bow, two-handed and pair layouts, hover and touch skill hint, linked-hand icon drag, stale/cancel guards, transparent corner numbers, 5 touch/10 desktop, stable preferred-input alternation, portrait/landscape safe-area footer and no overlap with the actual stick/dock.');
} finally {vm.destroy();}
