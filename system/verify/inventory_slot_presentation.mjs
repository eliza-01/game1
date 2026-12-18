// Drive the real desktop inventory entry point with Roblox GUI/input doubles.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url), read=p=>readFileSync(new URL(p,root),'utf8');
const modules={WalletHud:'src/client/combat/WalletHud.luau',MobileLayout:'src/client/character/mobile/MobileLayout.luau',
 InventoryItemPopup:'src/client/inventory/InventoryItemPopup.luau',HudIcons:'src/client/HudIcons.luau',DevInventoryConfig:'src/shared/inventory/DevInventoryConfig.luau',
 InventorySlotVisual:'src/client/inventory/InventorySlotVisual.luau',InventoryPanel:'src/client/inventory/InventoryPanel.luau',
 InventoryKeyList:'src/client/inventory/InventoryKeyList.luau',DevInventoryView:'src/client/inventory/DevInventoryView.luau',
 HotbarBindings:'src/client/inventory/HotbarBindings.luau',DevInventoryController:'src/client/inventory/DevInventoryController.luau'};
const vm=await LuauState.createAsync();
const pre=`
local function sig()
 local funcs={}
 local function connect(_,f) funcs[f]=true; return {Disconnect=function()funcs[f]=nil end}end
 return {Connect=connect,Once=connect,Fire=function(_,...) for f in table.clone(funcs) do f(...) end end}
end
local Vector2={}
local vec={__sub=function(a,b)return Vector2.new(a.X-b.X,a.Y-b.Y)end}
Vector2.new=function(x,y)return setmetatable({X=x,Y=y,Magnitude=math.sqrt(x*x+y*y)},vec)end
local UDim={new=function(s,o)return {Scale=s,Offset=o}end}
local UDim2={new=function(sx,ox,sy,oy)return {X=UDim.new(sx,ox),Y=UDim.new(sy,oy)}end}
UDim2.fromScale=function(x,y)return UDim2.new(x,0,y,0)end
UDim2.fromOffset=function(x,y)return UDim2.new(0,x,0,y)end
local function color(r,g,b)return string.format("%02x%02x%02x",r,g,b)end
local Color3={fromRGB=color,new=color}
local codes={};for i,name in ipairs({"One","Two","Three","Four","Five","Six","Seven","Eight","Nine","Zero"})do
 codes[name]={Name=name,Value=48+(i%10)}
end
local function enum()return setmetatable({},{__index=function(_,k)return k end})end
local Enum=setmetatable({KeyCode=codes,ContextActionPriority={High={Value=3000}}},{__index=function(_,k)local e=enum();return e end})
local width,height=1280,900
local function object(kind)
 local props={ClassName=kind,Enabled=true,Visible=true,ZIndex=1,IsLoaded=true,InputBegan=sig(),Activated=sig(),Destroying=sig()}
 local children,attributes,signals={},{},{}
 local o={}
 local function signal(key)
  if not signals[key] then signals[key]=sig() end
  return signals[key]
 end
 function o:FindFirstChild(name) for _,v in children do if v.Name==name then return v end end end
 function o:WaitForChild(name) return self:FindFirstChild(name) end
 function o:GetChildren()return table.clone(children)end
 function o:GetAttribute(name)return attributes[name]end
 function o:SetAttribute(name,value)if attributes[name]~=value then attributes[name]=value;signal('attribute:'..name):Fire()end end
 function o:IsA(k)return kind==k end
 function o:GetPropertyChangedSignal(key)return signal(key)end
 function o:GetAttributeChangedSignal(key)return signal('attribute:'..key)end
 function o:Destroy()
  props.Destroying:Fire();for _,c in table.clone(children)do c:Destroy()end;o.Parent=nil
 end
 function o:_Add(child)children[#children+1]=child end
 function o:_Delete(child)local i=table.find(children,child);if i then table.remove(children,i) end end
 return setmetatable(o,{__index=function(_,k)
  if k=="AbsoluteSize" and kind=="ScreenGui" then return Vector2.new(width,height) end
  if k=="AbsoluteSize" and props[k]==nil and props.Size then return Vector2.new(props.Size.X.Offset,props.Size.Y.Offset) end
  return props[k]
 end,__newindex=function(_,k,v)
  if k=="Parent" then
   if props.Parent then props.Parent:_Delete(o) end
   props.Parent=v;if v then v:_Add(o)end
  else props[k]=v end
 end})
end
local Instance={new=object}
local function node(name)return {Name=name,WaitForChild=function(_,key)return node(key) end}end
local ui=object("PlayerGui");local wallet=object("ScreenGui");wallet.DisplayOrder=20;wallet.Parent=ui
local plate=object("Frame");plate.AbsoluteSize=Vector2.new(150,56);plate.Parent=wallet
local coin=object("Frame");coin.Parent=plate
local character=object("Model");character:SetAttribute("LifeState","Alive");character:SetAttribute("Level",1)
local player=object("Player");ui.Name="PlayerGui";ui.Parent=player;player.Character=character;player.CharacterAdded=sig();player.CharacterRemoving=sig()
local Players={LocalPlayer=player}
local Input={TouchEnabled=false,KeyboardEnabled=true,InputChanged=sig(),InputEnded=sig(),WindowFocusReleased=sig(),
 GetFocusedTextBox=function()return nil end,GetStringForKeyCode=function(_,code)return if code==codes.One then "é" else string.char(code.Value) end}
local Actions={}
function Actions:BindActionAtPriority(name,callback,createTouch,priority,...)
 self.callback=callback;self.keys={...};assert(createTouch==false and priority==3001)
end
function Actions:UnbindAction()end
local GuiService={MenuIsOpen=false,GetPropertyChangedSignal=function()return sig()end}
local TextService={GetTextSize=function(_,text,size)
 return Vector2.new(math.ceil((utf8.len(text) or #text)*size*.62),math.ceil(size*1.04))
end}
local revision=1
local rows={
 {slot=1,itemId=200,slug="sample_axe",name="Test Axe",iconKey="sample_art",quantity=1,kind="tool",weaponType="axe",instanceId="modern-axe",equippable=true},
 {slot=2,itemId=61,slug="gold",name="Gold",iconKey="sample_art",quantity=1000000,kind="currency"},
 {slot=3,itemId=201,slug="blank_tool",name="Missing design",iconKey="",quantity=1,kind="tool",weaponType="sword",instanceId="blank-tool",equippable=true},
 {slot=4,itemId=202,slug="test_bow",name="Bow",iconKey="sample_art",quantity=1,kind="weapon",weaponType="bow",instanceId="bow",equippable=true},
 {slot=5,itemId=203,slug="test_pair",name="Pair",iconKey="sample_art",quantity=1,kind="weapon",weaponType="dualswords",instanceId="pair",equippable=true},
 {slot=6,itemId=204,slug="food",name="Meal",iconKey="sample_art",quantity=2,kind="material",consumable=true},
}
local changes=object("RemoteEvent");changes.OnClientEvent=sig();changes.Name="ItemInventoryChanged"
local get=object("RemoteFunction");get.Name="GetItemInventory";get:SetAttribute("InventoryMode","session_owned")
function get:InvokeServer()return {enabled=true,ready=true,items=rows,revision=revision,keys={}}end
local equipped={}
local use=object("RemoteFunction");use.Name="UseOwnedInventoryItem"
local deferCommit,fail,nextLoadout=false,false,nil
local function commit(id)
 local hands=({["modern-axe"]="right",["blank-tool"]="right",bow="both_left",pair="both_right"})[id]
 character:SetAttribute("EquippedWeaponHands",hands)
 character:SetAttribute("EquippedItemInstanceId",if id=="" then nil else id)
end
function use:InvokeServer(id,avatar,expected)
 assert(avatar==character);equipped[#equipped+1]=id
 if expected then assert(expected==character:GetAttribute("EquippedItemInstanceId")) end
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
local ReplicatedStorage={WaitForChild=function(_,key)return if key=="Game1Remotes" then remotes else node(key)end}
local ContentProvider={PreloadAsync=function()end,GetAssetFetchStatus=function()return "Success"end}
local game={GetService=function(_,key)return ({Players=Players,UserInputService=Input,ContextActionService=Actions,
 GuiService=GuiService,TextService=TextService,ReplicatedStorage=ReplicatedStorage,ContentProvider=ContentProvider})[key]end}
local task={spawn=function(fn)fn()end,delay=function()end}
local function warn(_)end
local script={Parent=node("Inventory")};script.Parent.Parent=node("Client")
local defs={}
local sprites={};for _,name in {"InventoryToggle","Coins","GearHead","GearShoulders","GearUpper","GearGloves","GearLower","GearBoots"}do sprites[name]=name end
local rects={};for _,name in pairs(sprites)do rects[name]={0,0,20,20} end
local cache={HudButtonTheme={Apply=function()end},ItemCatalog={Get=function(id)return if id==204 then {description="Restores health"} else nil end},LanguageState={Translate=function(key)return if key=="items.blank_tool" then "Имя предмета" else key end,
 Has=function(key)return key=="items.blank_tool"end,Current=function()return "ru-ru"end,Changed=sig()},
 HudIconArt={DefaultSprites=sprites,Bindings={sample_art={Image="rbxassetid://777",Rect={4,2,60,30}}},Atlas={Image="rbxassetid://777",Sprites=rects}},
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
cache.HotbarBindings={Create=function(config)bindings=realBindings.Create(config);return bindings end}
mod("DevInventoryController").Attach(wallet,plate,coin)
assert(wallet:GetAttribute("DevInventoryState")=="ready" and #Actions.keys==10 and Actions.keys[1]==codes.One and Actions.keys[10]==codes.Zero)
assert(bindings.Assign(1,1) and bindings.Assign(2,3) and not bindings.Assign(3,2))
revision=2;changes.OnClientEvent:Fire({items=rows,revision=revision})
local gui=assert(ui:FindFirstChild("Game1DevInventory"));local panel=assert(gui:FindFirstChild("InventoryPanel"))
local bag=assert(panel:FindFirstChild("Inventory"));local bar=assert(gui:FindFirstChild("Hotbar"));local all=assert(panel:FindFirstChild("Tab_all"))
local function item(i)return assert(bag:FindFirstChild("Item"..i))end
local function key(i)return assert(assert(bar:FindFirstChild("Shortcut"..i)):FindFirstChild("ShortcutKey"))end
local function amount(i)return assert(item(i):FindFirstChild("ItemCount"))end
local function stepWidth(w)
 width=w; gui:GetPropertyChangedSignal("AbsoluteSize"):Fire()
end
assert(key(1).Text=="é" and key(2).Text=="2" and key(10).Text=="0" and key(10).Visible)
assert(amount(1).Text=="1" and amount(1).Visible and amount(2).Text=="1000000" and amount(2).Visible and amount(3).Text=="1")
assert(amount(1).TextSize==33 and amount(2).TextSize<33 and key(1).TextSize==20 and key(2).TextSize==20)
local function cornerBadge(badge, slot)
 assert(badge.AnchorPoint.X==1 and badge.AnchorPoint.Y==1)
 assert(badge.Position.X.Scale==1 and badge.Position.Y.Scale==1 and badge.Position.X.Offset==0 and badge.Position.Y.Offset==0)
 assert(badge.TextXAlignment==Enum.TextXAlignment.Right and badge.TextYAlignment==Enum.TextYAlignment.Bottom)
 assert(badge.BackgroundTransparency==1 and badge.TextColor3==all.BackgroundColor3 and badge.TextStrokeColor3==all.TextColor3)
 assert(badge.Font==Enum.Font.BuilderSansExtraBold and badge.Active==false and badge.Size.X.Offset<=slot.Size.X.Offset)
end
for _,i in {1,2,3}do cornerBadge(amount(i),item(i)) end
for _,i in {1,2,10}do cornerBadge(key(i),assert(bar:FindFirstChild("Shortcut"..i))) end
local hot1=assert(bar:FindFirstChild("Shortcut1"));local hot2=assert(bar:FindFirstChild("Shortcut2"));local hot10=assert(bar:FindFirstChild("Shortcut10"))
assert(hot1.Text=="" and hot2.Text=="" and not hot1:FindFirstChild("ItemCount") and not hot2:FindFirstChild("ItemCount"))
local function picture(button,viewScale)
 local icon=assert(button:FindFirstChild("MaterialIcon"));local spriteCanvas=assert(icon:FindFirstChild("HudIcon"))
 local sprite=assert(spriteCanvas:FindFirstChild("AtlasSprite"));local empty=(button.Size.X.Offset-icon.Size.X.Offset)/2*viewScale
 assert(empty>=3 and empty<4.2 and icon.AnchorPoint.X==.5 and icon.AnchorPoint.Y==.5 and icon.Position.X.Scale==.5 and icon.Position.Y.Scale==.5)
 assert(icon.Size.X.Offset==icon.Size.Y.Offset and spriteCanvas.Size.X.Scale==1 and spriteCanvas.Size.Y.Scale==1)
 assert(sprite.ScaleType==Enum.ScaleType.Fit and sprite.ImageRectSize.X==60 and sprite.ImageRectSize.Y==30)
 return icon
end
local stableIcon=picture(hot1,1); picture(item(2),1)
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
stepWidth(1280);assert(hot10.Position.Y.Offset==0 and bar.Position.Y.Offset==-14)
assert(picture(hot1,1)==stableIcon)
deferCommit=false
gui.AbsolutePosition=Vector2.new(0,0)
panel:FindFirstChild("Tab_gear").Activated:Fire()
gui:FindFirstChild("InventoryToggle").Activated:Fire()
local gear=assert(panel:FindFirstChild("WeaponHands"))
local left=assert(gear:FindFirstChild("Weapon_left"));local right=assert(gear:FindFirstChild("Weapon_right"))
local info=assert(gui:FindFirstChild("InventoryItemInfo"))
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
local function click(button,kind)
 local p=button.AbsolutePosition
 local i=point(kind,p.X+2,p.Y+2)
 button.InputBegan:Fire(i);Input.InputEnded:Fire(i)
end
local hot3=assert(bar:FindFirstChild("Shortcut3"))
place(item(1),310,100);place(item(2),374,100);place(item(3),438,100)
place(item(4),502,100);place(item(5),566,100);place(item(6),630,100)
place(left,57,246);place(right,132,246)
for i=1,10 do place(assert(bar:FindFirstChild("Shortcut"..i)),100+(i-1)*65,600) end
local function art(b)return b:FindFirstChild("MaterialIcon") end
assert(math.abs((left.Position.X.Offset+right.Position.X.Offset+left.Size.X.Offset)/2-217/2)<.01)
click(item(1),M1); assert(info.Visible and name.Text=="Test Axe" and #equipped==2)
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
click(right,M2);assert(art(item(4)) and not art(left) and not right:FindFirstChild("LinkedHands").Visible)
click(item(5),M2);assert(not art(item(5)) and art(right) and left:FindFirstChild("LinkedHands").Visible)
click(left,M2);assert(art(item(5)) and not art(right) and not left:FindFirstChild("LinkedHands").Visible)
all.Activated:Fire()
click(item(6),TOUCH);assert(info.Visible and name.Text=="Meal" and desc.Text=="Restores health" and eaten==0)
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
Input.InputChanged:Fire(point(MOVE,232,602));Input.InputEnded:Fire(point(M1,232,602))
assert(bindings.Bound(3)==6 and eaten==1 and not info.Visible)
click(hot3,M1);assert(eaten==2 and #equipped==9)
local oldCount=#equipped
local begin=point(M1,102,602);bar:FindFirstChild("Shortcut1").InputBegan:Fire(begin)
Input.InputChanged:Fire(point(MOVE,167,602));Input.InputEnded:Fire(point(M1,167,602))
assert(#equipped==oldCount and bindings.Bound(2)==1 and bindings.Bound(1)==3)
click(bar:FindFirstChild("Shortcut2"),M1);assert(#equipped==oldCount+1 and equipped[#equipped]=="modern-axe")
-- An unbind or stale slot must never substitute a different item.
local b=realBindings.Create(mod("DevInventoryConfig"))
b.SetItems(rows);assert(b.Assign(1,1));local one=table.clone(rows[1]);one.slot=7
b.SetItems({rows[3],one});assert(b.Bound(1)==7);b.SetItems({rows[3]});assert(b.Bound(1)==nil)
wallet:Destroy()
-- Real mobile entry path accepts touch-only devices; no synthetic keyboard buttons.
Input.TouchEnabled=true;Input.KeyboardEnabled=false
width,height=390,740
mod("WalletHud").Start()
wallet=assert(ui:FindFirstChild("Game1Wallet"));plate=assert(wallet:FindFirstChild("Gold"))
coin=assert(plate:FindFirstChild("Coin"));place(coin,12,240)
local phone=assert(ui:FindFirstChild("Game1DevInventory"))
assert(not phone:FindFirstChild("InventoryToggle").Visible)
local touchKey=phone:FindFirstChild("Hotbar"):FindFirstChild("Shortcut1"):FindFirstChild("ShortcutKey")
assert(not touchKey.Visible and touchKey.Text=="")
local mobileBag=phone:FindFirstChild("InventoryPanel"):FindFirstChild("Inventory")
local mobileStack=mobileBag:FindFirstChild("Item2")
cornerBadge(mobileStack:FindFirstChild("ItemCount"),mobileStack)
local phoneBag=phone:FindFirstChild("InventoryPanel")
click(coin,TOUCH);assert(phoneBag.Visible)
local fish=phoneBag:FindFirstChild("Inventory"):FindFirstChild("Item2");place(fish,230,200)
click(fish,TOUCH);assert(phone:FindFirstChild("InventoryItemInfo").Visible)
return true
`;
try {
 for (const [name,path] of Object.entries(modules)) vm.loadstring(read(path),name,true);
 const source=[pre,...Object.entries(modules).map(([name,path])=>'defs.'+name+'=function()\n'+read(path)+'\nend'),post].join('\n');
 assert.deepEqual(await vm.loadstring(source,'inventory-slot-attach',true)(),[true]);
 console.log('PASS: Controller.Attach pointer/keyboard/touch; inventory item information and consumption; confirmed right/left/both equipment, failure and unequip; drag/rebind safety, transparent gold corner numbers and unchanged icon fit.');
} finally {vm.destroy();}
