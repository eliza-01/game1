// Real health HUD and meal-ready slot on PC/mobile, with deterministic GUI/time.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const paths={
 ProgressionToastView:'src/client/combat/ProgressionToastView.luau',
 PlayerHealthHudController:'src/client/combat/PlayerHealthHudController.luau',
 BuffDefinitions:'src/shared/combat/BuffDefinitions.luau',
 RewardReceiptView:'src/client/inventory/RewardReceiptView.luau',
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
 local props={Name=kind,Enabled=true,Visible=true,ZIndex=1,Destroying=signal(),IsLoaded=true,AbsoluteSize=Vector2.new(0,0),
  AbsolutePosition=Vector2.new(0,0),ChildAdded=signal(),ChildRemoved=signal(),Event=signal()}
 function o:Fire(...)props.Event:Fire(...)end
 function o:IsA(k)return kind==k end

 local children,signals,attributes={},{},{}
 function o:FindFirstChildOfClass(k) for _,child in children do if child:IsA(k) then return child end end end
 function o:GetPropertyChangedSignal(k) signals[k]=signals[k] or signal();return signals[k] end
 function o:GetAttributeChangedSignal(k) return self:GetPropertyChangedSignal("attr_"..k)end
 function o:GetAttribute(k)return attributes[k]end
 function o:SetAttribute(k,value) attributes[k]=value;self:GetAttributeChangedSignal(k):Fire()end
 function o:FindFirstChild(name) for _,child in children do if child.Name==name then return child end end end
 function o:WaitForChild(name)return self:FindFirstChild(name)end
 function o:_Add(child)table.insert(children,child);props.ChildAdded:Fire(child)end
 function o:_Remove(child)local i=table.find(children,child);if i then table.remove(children,i);props.ChildRemoved:Fire(child) end end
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
 mobile={enabled=true,top=16,width=185,height=20,border=2,textSize=14},
}
local selected="desktop"
local changed
local settings={
 Current=function()return {screen=profiles[selected],colors={green="#21FF62",yellow="#BB9900",red="#FF2E42"}}end,
 CurrentDevice=function()return selected end,
 Changed=function(f)changed=f end,
}
local Tween={Create=function()return {Play=function()end,Cancel=function()end}end}
local branch={}
function branch:WaitForChild(key)
 return if key=="Game1Shared" or key=="items" or key=="balance" or key=="combat" or key=="localization" then branch else key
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
 HudButtonTheme={},HudPressFeedback={},LanguageState={Current=function()return "en-us" end,Changed=signal()}}
local defs={}
local function require(name) if not mods[name] then mods[name]=assert(defs[name])() end;return mods[name]end
`;
const buffCaptionOnly=process.argv.includes('--buff-caption');
const post=String.raw`
local Toast=require("ProgressionToastView")
Toast.Show("Блюдо готово",3,45)
assert(#timeout==0) -- pending until the actual visible XP widget exists
require("PlayerHealthHudController").Start()
local hud=assert(playerGui:FindFirstChild("Game1PlayerHealth"))
local plate=assert(hud:FindFirstChild("HealthTrack"))
local anchor=assert(plate:FindFirstChild("ProgressionTrack"))
local level=assert(anchor:FindFirstChild("ProgressionValue"))
local xpOutline=assert(anchor:FindFirstChild("ProgressionOutline"))
local hpOutline=assert(plate:FindFirstChildOfClass("UIStroke"))
local lane=assert(anchor:FindFirstChild("ProgressionLane"))
local fill=assert(lane:FindFirstChild("ProgressionFill"))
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
-- Haste and every other registered grade are owned by the buff icon strip.
local buffNames={}
for _,row in pairs(require("BuffDefinitions").ById) do table.insert(buffNames,row.name) end
avatar:SetAttribute("ActiveSkillEffects",table.concat(buffNames," · "))
assert(not effects.Visible and effects.Text=="","registered buff leaked into effect caption")
avatar:SetAttribute("ActiveSkillEffects","Haste · Poison · Might · Stun")
assert(effects.Visible and effects.Text=="Poison · Stun","debuff names must survive the buff filter")
avatar:SetAttribute("ActiveSkillEffects",nil)
assert(not effects.Visible and effects.Text=="")
if buffCaptionOnly then return true end
avatar:SetAttribute("ActiveSkillEffects","Buff")
avatar:SetAttribute("XP",123)
assert(anchor.Visible and toast.Visible and caption.Text=="Блюдо готово" and #timeout==1)
assert(level.Text=="Lvl 4" and level.Parent==anchor and level.Size.X.Scale==1 and level.Size.Y.Scale==1)
assert(level.TextXAlignment==Enum.TextXAlignment.Center and level.TextYAlignment==Enum.TextYAlignment.Center)
assert(level.TextStrokeTransparency==0 and table.concat(level.TextStrokeColor3,",")=="0,0,0")
assert(fill.Visible and math.abs(fill.Size.X.Scale-.42)<.000001 and fill.Size.Y.Scale==1)
assert(table.concat(fill.BackgroundColor3,",")=="243,187,69" and table.concat(anchor.BackgroundColor3,",")=="43,32,22")
assert(lane.Position.X.Offset==2 and lane.Size.X.Offset==-4 and level.ZIndex>fill.ZIndex)
avatar:SetAttribute("XPIntoLevel",63);assert(fill.Size.X.Scale==1 and level.Text=="Lvl 4")
avatar:SetAttribute("XPIntoLevel",-5);assert(fill.Size.X.Scale==0 and not fill.Visible)
avatar:SetAttribute("XPNext",nil);assert(anchor.Visible and level.Text=="Lvl 4" and not fill.Visible)
avatar:SetAttribute("XPNext",0);assert(not fill.Visible)
avatar:SetAttribute("Level",mods.Balance.MaxLevel)
assert(level.Text=="Lvl "..mods.Balance.MaxLevel and fill.Size.X.Scale==1 and fill.Visible)
avatar:SetAttribute("Level",4);avatar:SetAttribute("XPIntoLevel",21);avatar:SetAttribute("XPNext",50)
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
 local expected=if profile=="mobile" then 1 else 2
 assert(hpOutline.Thickness==expected and xpOutline.Thickness==expected)
 assert(anchor.Size.Y.Offset==18 and anchor.Position.Y.Offset==2 and xpOutline.BorderStrokePosition==Enum.BorderStrokePosition.Inner)
 assert(level.Text=="Lvl 4" and math.abs(fill.Size.X.Scale-.42)<.000001)
 local healthBottom=plate.Position.Y.Offset+plate.Size.Y.Offset
 local xpBottom=healthBottom+anchor.Position.Y.Offset+anchor.Size.Y.Offset
 assert(toast.Position.Y.Scale==1 and xpBottom+toast.Position.Y.Offset==xpBottom+2)
 local toastBottom=xpBottom+toast.Position.Y.Offset+toast.Size.Y.Offset
 assert(healthBottom+gear.Position.Y.Offset>=toastBottom and gear.Position.Y.Offset<effects.Position.Y.Offset)
 assert(toast.Visible and toast.Parent==anchor and #timeout==1)
end
profiles.mobile.border=.5;changed()
assert(hpOutline.Thickness==0 and xpOutline.Thickness==0 and not xpOutline.Enabled)
selected="desktop";profiles.desktop.border=0;changed()
assert(hpOutline.Thickness==0 and xpOutline.Thickness==0)
selected="mobile";profiles.mobile.border=2;changed()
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

-- Use the actual receipt layout and actual HP/XP owner, including a late XP
-- anchor, two different overlay origins and both active producer lifetimes.
local receipts=require("RewardReceiptView").Create(playerGui)
local overlay=assert(playerGui:FindFirstChild("Game1RewardReceipt"))
local large=assert(overlay:FindFirstChild("Receipt"))
local compact=assert(overlay:FindFirstChild("InventoryReceipt"))
overlay.AbsolutePosition=Vector2.new(12,-44)
overlay.AbsoluteSize=Vector2.new(780,480)
avatar:SetAttribute("XP",nil)
receipts.Push("currency:gold","Coins",8,true)
assert(not compact.Visible and overlay.DisplayOrder>1000 and not large.Interactable and large.Visible)
assert(large.Position.X.Offset==390 and large.Position.Y.Offset==52 and timeout[4][1]==.95)
assert(large:FindFirstChild("Received").Text=="Received" and large:FindFirstChild("Quantity").Text=="x8")
assert(large:FindFirstChild("RewardIcon"):FindFirstChild("HudIcon"))
Toast.Show("Meal ready",3,45)
assert(not toast.Visible and #timeout==4)
avatar:SetAttribute("XP",123)
assert(toast.Visible and large.Visible and #timeout==5)
for _,profile in ipairs({"desktop","mobile"}) do
 selected=profile;changed()
 local w=if profile=="mobile" then 316 else 1204
 overlay.AbsoluteSize=Vector2.new(w,480)
 overlay.AbsolutePosition=if profile=="mobile" then Vector2.new(18,-38) else Vector2.new(0,-54)
 local barWidth=profiles[profile].width
 local barX=(w-barWidth)/2+overlay.AbsolutePosition.X
 local barY=if profile=="mobile" then 20 else 32
 anchor.AbsoluteSize=Vector2.new(barWidth,18)
 anchor.AbsolutePosition=Vector2.new(barX,barY)
 assert(large.Position.X.Offset==w/2 and large.Size.Y.Offset==(if profile=="mobile" then 42 else 48))
 assert(large.Position.Y.Offset+overlay.AbsolutePosition.Y==barY+18+2)
 local receiptBottom=large.Position.Y.Offset+overlay.AbsolutePosition.Y+large.Size.Y.Offset
 local mealTop=barY+18+toast.Position.Y.Offset
 assert(mealTop==receiptBottom+3 and toast.Size.Y.Offset==24)
 assert(gear.Position.Y.Offset+barY-2>=mealTop+24 and effects.Position.Y.Offset>gear.Position.Y.Offset)
 assert(large.Visible and toast.Visible and not compact.Visible and #timeout==5)
end
timeout[4][2]()
assert(not large.Visible and toast.Visible and toast.Position.Y.Offset==2 and #timeout==5)
receipts.Push("currency:gold","Coins",2,true)
assert(toast.Position.Y.Offset==2+large.Size.Y.Offset+3)
timeout[5][2]()
assert(large.Visible and not toast.Visible and gear.Position.Y.Offset==22+large.Size.Y.Offset+3)
receipts.Clear()
assert(not overlay.Enabled and gear.Position.Y.Offset==22 and effects.Position.Y.Offset==42)
timeout[6][2]() -- no queue callback may re-add a cleared receipt
assert(not overlay.Enabled and gear.Position.Y.Offset==22)
for _,profile in ipairs({"desktop","mobile"}) do
 selected=profile;changed()
 local base=#timeout
 local summary=if profile=="mobile" then "Все блюда готовы!" else "All meals are ready!"
 Toast.Show("Earlier serving",3,44)
 receipts.Push("currency:gold","Coins",1,true)
 Toast.ShowAllMealsReady(summary)
 assert(caption.Text==summary and table.concat(caption.TextColor3,",")=="255,227,155")
 assert(toast.Visible and toast.Size.Y.Offset==18 and not dish.Visible and not dish:FindFirstChild("HudIcon"))
 assert(timeout[base+3][1]==2 and toast.Position.Y.Offset==2+large.Size.Y.Offset+3)
 timeout[base+1][2]()
 assert(toast.Visible and caption.Text==summary) -- obsolete ordinary toast timer does not clear gold
 Toast.Show("Later serving",3,45)
 assert(#timeout==base+3 and caption.Text==summary)
 timeout[base+2][2]()
 assert(not large.Visible and toast.Visible and toast.Position.Y.Offset==2)
 timeout[base+3][2]()
 assert(#timeout==base+4 and timeout[base+4][1]==3)
 assert(caption.Text=="Later serving" and table.concat(caption.TextColor3,",")=="105,230,151" and dish.Visible)
 timeout[base+4][2]()
 assert(not toast.Visible and gear.Position.Y.Offset==22 and effects.Position.Y.Offset==42)
end
return true
`;
const vm=await LuauState.createAsync();
try {
 const sources=Object.entries(paths).map(([m,p])=>'defs.'+m+'=function()\n'+readFileSync(new URL('../../'+p,import.meta.url),'utf8')+'\nend').join('\n');
 const raw=readFileSync(new URL('../../src/shared/items/ItemCatalog.luau',import.meta.url),'utf8');
 const food=JSON.parse(raw.match(/\[=\[(.*?)\]=\]/s)[1]).filter(item=>item.id===44||item.id===45);
 const items='local actualItems={'+food.map(item=>'['+item.id+']={iconKey='+JSON.stringify(item.iconKey)+'}').join(',')+'}\n'+
  'mods.ItemCatalog={Get=function(id)return actualItems[id]end}\n';
 const balance=JSON.parse(readFileSync(new URL('../../config/balance/gameplay.json',import.meta.url),'utf8'));
 assert.equal(balance.levels.at(-1).xpNext,0);
 const buffRows=balance.skills.filter(row=>['might','earth','life','wind','haste'].includes(row.effect));
 const skillRows='local skillRows={'+buffRows.map(row=>'['+JSON.stringify(row.id)+']={'+['id','name','effect','grade','minLevel','maxLevel','power','duration'].map(k=>k+'='+JSON.stringify(row[k])).join(',')+'}').join(',')+'}\n';
 const max=skillRows+'mods.Balance={MaxLevel='+balance.levels.length+',Skill=function(id)return skillRows[id]end}\n';
 const actual=pre+sources+'\n'+items+max+'local buffCaptionOnly='+String(buffCaptionOnly)+'\n'+post;
 try { assert.deepEqual(await vm.loadstring(actual,'meal-ready-actual',true)(),[true]); }
 catch (error) {
  const line=Number(String(error).match(/:(\d+):/)?.[1]);
  if (line) console.error(actual.split('\n').slice(line-3,line+2).join('\n'));
  throw error;
 }
 if(buffCaptionOnly)console.log('PASS: real HUD caption excludes all 50 graded buffs, keeps debuffs, clears empty state.');
 else console.log('PASS: actual gold XP ratio, capped and unknown states, centred Lvl only, mobile-only 1px HP/XP border delta, and ordered receipts/green meal toast under the same true XP anchor on both profiles.');
} finally { vm.destroy(); }
