// Real health HUD and meal-ready slot on PC/mobile, with deterministic GUI/time.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const paths={
 ProgressionToastView:'src/client/combat/ProgressionToastView.luau',
 PlayerHealthHudController:'src/client/combat/PlayerHealthHudController.luau',
 HudIcons:'src/client/HudIcons.luau',HudIconArt:'src/client/HudIconArt.luau',
};
const pre=String.raw`
local function signal()
 local handlers={}
 local function connect(_,f) handlers[f]=true;return {Disconnect=function()handlers[f]=nil end}end
 return {Connect=connect,Once=connect,Fire=function(_,...) for f in table.clone(handlers) do f(...) end end}
end
local v=setmetatable({},{__index=function(_,k)return k end})
local Enum=setmetatable({},{__index=function()return v end})
local UDim={new=function(a,b)return {Scale=a,Offset=b}end}
local UDim2={new=function(sx,ox,sy,oy)return {X=UDim.new(sx,ox),Y=UDim.new(sy,oy)}end}
UDim2.fromOffset=function(x,y)return UDim2.new(0,x,0,y)end
UDim2.fromScale=function(x,y)return UDim2.new(x,0,y,0)end
local Vector2={new=function(x,y)return {X=x,Y=y}end}
local Color3={fromRGB=function(...)return {...}end,new=function(...)return {...}end}
local ColorSequence={new=function()return {}end}
local TweenInfo={new=function()return {}end}
local function object(kind)
 local o={}
 local props={Name=kind,Enabled=true,Visible=true,ZIndex=1,Destroying=signal(),IsLoaded=true,AbsoluteSize=Vector2.new(0,0)}
 function o:IsA(k)return kind==k end

 local children,signals,attributes={},{},{}
 function o:FindFirstChildOfClass(k) for _,child in children do if child:IsA(k) then return child end end end
 function o:GetPropertyChangedSignal(k) signals[k]=signals[k] or signal();return signals[k] end
 function o:GetAttributeChangedSignal(k) return self:GetPropertyChangedSignal("attr_"..k)end
 function o:GetAttribute(k)return attributes[k]end
 function o:SetAttribute(k,value) attributes[k]=value;self:GetAttributeChangedSignal(k):Fire()end
 function o:FindFirstChild(name) for _,child in children do if child.Name==name then return child end end end
 function o:WaitForChild(name)return self:FindFirstChild(name)end
 function o:_Add(child)table.insert(children,child)end
 function o:_Remove(child)local i=table.find(children,child);if i then table.remove(children,i) end end
 function o:Destroy()self.Destroying:Fire();for _,child in table.clone(children) do child:Destroy() end; self.Parent=nil end
 return setmetatable(o,{__index=function(_,k)return props[k]end,__newindex=function(_,k,next)
  local old=props[k];props[k]=next
  if k=="Parent" then if old then old:_Remove(o) end;if next then next:_Add(o) end end
  if old~=next and signals[k] then signals[k]:Fire() end
 end})
end
local Instance={new=object}
local player=object("Player")
player.CharacterAdded=signal();player.CharacterRemoving=signal()
local playerGui=object("PlayerGui");playerGui.Parent=player
local profiles={
 desktop={enabled=true,top=28,width=270,height=26,border=2,textSize=16},
 mobile={enabled=true,top=16,width=185,height=20,border=1,textSize=14},
}
local selected="desktop"
local changed
local settings={
 Current=function()return {screen=profiles[selected],colors={green="#21FF62",yellow="#BB9900",red="#FF2E42"}}end,
 Changed=function(f)changed=f end,
}
local Tween={Create=function()return {Play=function()end,Cancel=function()end}end}
local branch={}
function branch:WaitForChild(key)
 return if key=="Game1Shared" or key=="items" then branch else key
end
local services={Players={LocalPlayer=player},TweenService=Tween,ReplicatedStorage=branch,
 TextService={GetTextSize=function(_,text,px)return Vector2.new((utf8.len(text) or #text)*7,px)end},
 ContentProvider={PreloadAsync=function()end}}
local game={GetService=function(_,key)return assert(services[key],key)end}
local timeout,now={},100
local os={clock=function()return now end}
local task={delay=function(n,fn)table.insert(timeout,{n,fn})end,spawn=function(fn)fn()end}
local script={Parent=branch};branch.Parent=branch
local mods={HealthUiSettings=settings,StatusEffectVisuals={Start=function()end},BuffHud={Start=function()end},
 HudButtonTheme={},HudPressFeedback={}}
local defs={}
local function require(name) if not mods[name] then mods[name]=assert(defs[name])() end;return mods[name]end
`;
const post=String.raw`
local Toast=require("ProgressionToastView")
Toast.Show("Блюдо готово",3,45)
assert(#timeout==0) -- pending until the actual visible XP widget exists
require("PlayerHealthHudController").Start()
local hud=assert(playerGui:FindFirstChild("Game1PlayerHealth"))
local plate=assert(hud:FindFirstChild("HealthTrack"))
local anchor=assert(plate:FindFirstChild("ProgressionValue"))
local toast=assert(anchor:FindFirstChild("ProgressionToast"))
local caption=assert(toast:FindFirstChild("Message"))
local dish=assert(toast:FindFirstChild("DishIcon"))
local gear=assert(plate:FindFirstChild("TestEquipment"))
local effects=assert(plate:FindFirstChild("SkillEffects"))
assert(not hud.Enabled and not anchor.Visible and not toast.Visible and #timeout==0)
local avatar=object("Model");avatar.Parent=object("World")
avatar:SetAttribute("LifeState","Alive");avatar:SetAttribute("MaxHP",55);avatar:SetAttribute("HP",42)
avatar:SetAttribute("Level",4);avatar:SetAttribute("XPIntoLevel",21);avatar:SetAttribute("XPNext",50)
avatar:SetAttribute("ActiveSkillEffects","Buff")
avatar:SetAttribute("GameplayTestKind","player");avatar:SetAttribute("GameplayTestEquipment","Equipment")
player.Character=avatar;player.CharacterAdded:Fire(avatar)
assert(hud.Enabled and not anchor.Visible and not toast.Visible)
avatar:SetAttribute("XP",123)
assert(anchor.Visible and toast.Visible and caption.Text=="Блюдо готово" and #timeout==1)
assert(not toast.Active and not caption.Selectable and toast:GetAttribute("WorldInputPassthrough")==true)
assert(caption.Font==Enum.Font.GothamBold and table.concat(caption.TextColor3,",")=="105,230,151")
assert(dish.Visible and dish.Size.X.Offset==24 and dish.Size.Y.Offset==24)
local function asset()
 local sprite=assert(dish:FindFirstChild("HudIcon"):FindFirstChild("AtlasSprite"))
 assert(sprite.Image=="rbxassetid://114337879063725")
 assert(sprite.Size.X.Scale==1 and sprite.Size.Y.Scale==1)
 assert(sprite:FindFirstChildOfClass("UICorner").CornerRadius.Offset==2)
 return sprite
end
local soupSprite=asset()
assert(soupSprite.ImageRectOffset.X==384 and soupSprite.ImageRectOffset.Y==640)
soupSprite.IsLoaded=false
assert(not dish.Visible and toast.Visible and toast.Size.Y.Offset==18)
soupSprite.IsLoaded=true
assert(dish.Visible and toast.Size.Y.Offset==24)
assert(toast.BackgroundTransparency==1 and toast.Parent==anchor)
for _,profile in ipairs({"desktop","mobile"}) do
 selected=profile;changed()
 anchor.AbsoluteSize=Vector2.new(profiles[profile].width,anchor.Size.Y.Offset)
 assert(toast.Size.X.Offset<=anchor.AbsoluteSize.X and toast.Size.Y.Offset==24)
 assert(dish.Position.X.Offset==caption.Size.X.Offset+5 and dish.Position.X.Offset+24==toast.Size.X.Offset)
 assert(plate.Position.Y.Offset==profiles[profile].top and plate.Size.X.Offset==profiles[profile].width)
 local healthBottom=plate.Position.Y.Offset+plate.Size.Y.Offset
 local xpBottom=healthBottom+anchor.Position.Y.Offset+anchor.Size.Y.Offset
 assert(toast.Position.Y.Scale==1 and xpBottom+toast.Position.Y.Offset==xpBottom+2)
 local toastBottom=xpBottom+toast.Position.Y.Offset+toast.Size.Y.Offset
 assert(healthBottom+gear.Position.Y.Offset>=toastBottom and gear.Position.Y.Offset<effects.Position.Y.Offset)
 assert(toast.Visible and toast.Parent==anchor and #timeout==1)
end
Toast.Show("Meal ready",4,44)
assert(timeout[1][1]==3 and timeout[2][1]==4)
assert(asset().ImageRectOffset.X==640 and asset().ImageRectOffset.Y==512)
timeout[1][2]();assert(caption.Text=="Meal ready" and toast.Visible)
Toast.Show("Meal ready without art",3,987654)
assert(toast.Visible and not dish.Visible and not dish:FindFirstChild("HudIcon") and toast.Size.Y.Offset==18)
timeout[2][2]();assert(toast.Visible)
timeout[3][2]();assert(not toast.Visible and gear.Position.Y.Offset==22 and effects.Position.Y.Offset==42)
profiles.mobile.enabled=false;changed();Toast.Show("stale",3)
now=110;profiles.mobile.enabled=true;changed()
assert(not toast.Visible and #timeout==3)
return true
`;
const vm=await LuauState.createAsync();
try {
 const sources=Object.entries(paths).map(([m,p])=>'defs.'+m+'=function()\n'+readFileSync(new URL('../../'+p,import.meta.url),'utf8')+'\nend').join('\n');
 const raw=readFileSync(new URL('../../src/shared/items/ItemCatalog.luau',import.meta.url),'utf8');
 const food=JSON.parse(raw.match(/\[=\[(.*?)\]=\]/s)[1]).filter(item=>item.id===44||item.id===45);
 const items='local actualItems={'+food.map(item=>'['+item.id+']={iconKey='+JSON.stringify(item.iconKey)+'}').join(',')+'}\n'+
  'mods.ItemCatalog={Get=function(id)return actualItems[id]end}\n';
 const actual=pre+sources+'\n'+items+post;
 try { assert.deepEqual(await vm.loadstring(actual,'meal-ready-actual',true)(),[true]); }
 catch (error) {
  const line=Number(String(error).match(/:(\d+):/)?.[1]);
  if (line) console.error(actual.split('\n').slice(line-3,line+2).join('\n'));
  throw error;
 }
 console.log('PASS: green input-transparent meal toast under the actual PC/mobile XP label, exact 24px soup/eggs atlas regions and 2px rounded image, text fallback, late visibility, expiry and no effects overlap.');
} finally { vm.destroy(); }
