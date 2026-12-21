// Real cooking controller and modal renderer with deterministic Roblox/Remote fixtures.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const paths={
 ShopUi:'src/client/npc/ShopUi.luau',NpcModal:'src/client/npc/NpcModal.luau',NpcText:'src/client/npc/NpcText.luau',
 CampfireCookingView:'src/client/world/CampfireCookingView.luau',CampfireCookingController:'src/client/world/CampfireCookingController.luau',
 FireplaceFuelPanel:'src/client/world/FireplaceFuelPanel.luau',FireplaceFuelView:'src/client/world/FireplaceFuelView.luau',
};
const pre=String.raw`
local function signal()
 local handlers={}
 local function connect(_,f) handlers[f]=true;return {Disconnect=function()handlers[f]=nil end}end
 return {Connect=connect,Once=connect,Fire=function(_,...) for f in table.clone(handlers) do f(...) end end}
end
local v=setmetatable({},{__index=function(_,k)return k end})
local Enum=setmetatable({},{__index=function()return v end})
local Vector2={new=function(x,y)return {X=x,Y=y}end}
local UDim={new=function(s,o)return {Scale=s,Offset=o}end}
local UDim2={new=function(sx,ox,sy,oy)return {X=UDim.new(sx,ox),Y=UDim.new(sy,oy)}end}
UDim2.fromOffset=function(x,y)return UDim2.new(0,x,0,y)end
UDim2.fromScale=function(x,y)return UDim2.new(x,0,y,0)end
local Color3={fromRGB=function(...)return {...}end,new=function(...)return {...}end}
local function object(class)
 local o={}
 local children,signals,attributes={},{},{}
 local props={ClassName=class,Name=class,Visible=true,Activated=signal(),InputBegan=signal(),FocusLost=signal(),Destroying=signal(),AncestryChanged=signal(),AbsoluteSize=Vector2.new(0,0)}
 function o:IsFocused()return props.focused==true end
 function o:CaptureFocus()props.focused=true end
 function o:ReleaseFocus()props.focused=false;props.FocusLost:Fire() end
 function o:IsA(k)return class==k end
 function o:FindFirstChild(name) for _,child in children do if child.Name==name then return child end end end
 function o:FindFirstChildOfClass(k) for _,child in children do if child:IsA(k) then return child end end end
 function o:WaitForChild(name)return self:FindFirstChild(name) end
 function o:GetPropertyChangedSignal(k) signals[k]=signals[k] or signal();return signals[k] end
 function o:GetAttributeChangedSignal(k) return self:GetPropertyChangedSignal("attr_"..k)end
 function o:GetAttribute(k)return attributes[k]end
 function o:SetAttribute(k,val) attributes[k]=val;self:GetAttributeChangedSignal(k):Fire()end
 function o:_Add(x)table.insert(children,x)end
 function o:_Remove(x)local i=table.find(children,x);if i then table.remove(children,i) end end
 function o:IsDescendantOf(p)local node=self.Parent;while node do if node==p then return true end;node=node.Parent end;return false end
 function o:Destroy()props.Destroying:Fire();for _,child in table.clone(children) do child:Destroy() end; self.Parent=nil end
 return setmetatable(o,{__index=function(_,k)return props[k]end,__newindex=function(_,k,next)
  local old=props[k];props[k]=next
  if k=="Parent" then if old then old:_Remove(o) end;if next then next:_Add(o) end;props.AncestryChanged:Fire() end
  if old~=next and signals[k] then signals[k]:Fire() end
 end})
end
local Instance={new=object}
local realType=typeof
local function typeof(v)return if type(v)=="table" and v.ClassName then "Instance" else realType(v) end
local scene,player,rs=object("Workspace"),object("Player"),object("ReplicatedStorage")
local serverNow=100
function scene:GetServerTimeNow() return serverNow end
local playerGui=object("PlayerGui");playerGui.Parent=player
local avatar=object("Model"); avatar:SetAttribute("LifeState","Alive");player.Character=avatar;player.CharacterRemoving=signal()
local root={Position=Vector2.new(5,5)}
local socket=object("Attachment");socket.Name="fire_socket";socket.Parent=scene;socket:SetAttribute("Game1FireplaceFuelState","fire")
local network=object("Folder");network.Name="Game1Remotes";network.Parent=rs
local remote=object("RemoteFunction");remote.Name="CampfireCookingRequest";remote.Parent=network
local events=object("RemoteEvent");events.Name="ItemInventoryChanged";events.OnClientEvent=signal();events.Parent=network
local heartbeat=signal()
local input={InputEnded=signal(),WindowFocusReleased=signal()}
local scope={Workspace=scene,Players={LocalPlayer=player},ReplicatedStorage=rs,RunService={Heartbeat=heartbeat},UserInputService=input}
local game={GetService=function(_,k)return assert(scope[k],k)end}
local function node(name)return {Name=name,WaitForChild=function(_,key)return node(key)end}end
local script={Parent=node("world")};script.Parent.Parent=node("client");script.Parent.Parent.Parent=node("root")
local parentWait=rs.WaitForChild
function rs:WaitForChild(name)
 return if name=="Game1Shared" then node(name) else parentWait(self,name)
end
local eventQueue={}
local task={spawn=function(fn)table.insert(eventQueue,fn)end,delay=function(n,fn)assert(n>=.15);table.insert(eventQueue,fn)end}
local function flush()
 local guard=0
 while #eventQueue>0 do guard+=1;assert(guard<20);table.remove(eventQueue,1)() end
end
local inRange=true
local locale="en-us"
local texts={["items.soup"]={"Vegetable soup","Овощной суп"}}
local mods={
  LanguageState={Current=function()return locale end,Has=function(key)return texts[key]~=nil end,
    Translate=function(key)return texts[key][if locale=="ru-ru" then 2 else 1]end,Changed=signal()},
  ItemCatalog={GetBySlug=function(slug) if slug=="wood" then return {iconKey="wood"} end end},NpcDisplayNameFormatter={},
  HudIcons={Has=function(key)return key~=""end,Mount=function(node,key)
    local canvas=object("Frame");canvas.Name="HudIcon";canvas.Parent=node
    local ink=object("ImageLabel");ink.Name="AtlasSprite";ink:SetAttribute("Art",key);ink.Parent=canvas
    return nil,canvas
   end,RoundAtlasImage=function(canvas,radius)
    local ink=assert(canvas:FindFirstChild("AtlasSprite"))
    local corner=object("UICorner");corner.CornerRadius=UDim.new(0,radius);corner.Parent=ink
    return true
   end},
  CharacterSpatialRoot={Get=function()return root end},
  SocketSpatialRegistry={Get=function(value)return value==socket and value.Parent~=nil and {use=true} or nil end,
    Use=function(entry,pos)return inRange and entry.use and pos==root.Position end},
}
local defs={}
local function require(ref)local name=ref.Name;if not mods[name] then mods[name]=assert(defs[name],name)()end;return mods[name]end
`;
const post=String.raw`
local function recipe(id,dish,ingredients)
 local rslt={id=id,result={itemId=if id=="soup" then 45 else 47,name=dish,iconKey=id,count=1},ingredients=ingredients}
 return rslt
end
local function item(id,name,count,owned) return {itemId=id,name=name,iconKey=name,count=count,owned=owned} end
local soup=recipe("soup","Soup",{item(2,"cabbage",1,2),item(3,"carrot",1,2),item(4,"onion",2,3)})
soup.result.nameKey="items.soup"
local salad=recipe("salad","Salad",{item(9,"cucumber",2,0),item(7,"tomato",1,1)})
local bad=recipe("bad","Bad",{item(1,"unknown",1,nil)})
local function group(total,completed,ready,remaining,ends)
 return {total=total,completed=completed,ready=ready,unitSeconds=10,remainingSeconds=remaining,activeEndsAt=ends}
end
local function snap(state,canCook,revision,soupGroup,saladGroup)
 return {ok=true,state=state,recipes={soup,salad,bad},canCook=canCook,queue={
  revision=revision,byRecipe={soup=soupGroup,salad=saladGroup},
 }}
end
local responses={
 inspect=snap("ready",true,1,nil,nil),
 cook=snap("cooking",true,2,group(10,0,0,10,110),group(2,0,0,10)),
}
local calls={}
function remote:InvokeServer(action,attached,...)
 assert(attached==socket)
 local args=table.pack(...)
 if action=="inspect" or action=="collect_all" then assert(args.n==0) else
  assert(args.n==1 and args[1]==(if action=="prioritize" then "salad" else "soup"))
 end
 calls[#calls+1]=action
 return responses[action]
end
local controller=require({Name="CampfireCookingController"})
local function window()
 local gui=assert(playerGui:FindFirstChild("Game1CampfireCooking"))
 local panel=assert(gui:FindFirstChild("CookingWindow"))
 local list=assert(panel:FindFirstChild("CookingRecipes"))
 return gui,panel,list
end
assert(not controller.Open({}))
assert(controller.Open(socket) and controller.Open(socket) and #calls==0)
flush();assert(table.concat(calls,",")=="inspect")
local gui,panel,recipes=window()
local footer=assert(panel:FindFirstChild("CookingFooter"))
local refresh=assert(footer:FindFirstChild("Refresh"))
local collectAll=assert(footer:FindFirstChild("CollectAll"))
local status=assert(footer:FindFirstChild("CookingStatus"))
assert(collectAll.Text=="Collect all" and not collectAll.Interactable and refresh.Interactable)
collectAll.Activated:Fire();assert(#eventQueue==0)
for _,width in ipairs({300,640}) do
 panel.AbsoluteSize=Vector2.new(width,400)
 local refreshX=width*refresh.Position.X.Scale+refresh.Position.X.Offset
 local allX=width*collectAll.Position.X.Scale+collectAll.Position.X.Offset
 assert(refreshX+refresh.Size.X.Offset<allX and allX+collectAll.Size.X.Offset<width)
 assert(refresh.Position.Y.Offset==collectAll.Position.Y.Offset and collectAll.Size.Y.Offset==44)
 if width<340 then assert(status.Position.Y.Offset+status.Size.Y.Offset<refresh.Position.Y.Offset)
 else assert(status.Position.X.Offset+width+status.Size.X.Offset<refreshX) end
 assert(53+footer.Size.Y.Offset==-recipes.Size.Y.Offset)
end
local soupNode=assert(recipes:FindFirstChild("Recipe_soup"))
local saladNode=assert(recipes:FindFirstChild("Recipe_salad"))
assert(not recipes:FindFirstChild("Recipe_bad"))
local ingredients=soupNode:FindFirstChild("Ingredients")
local dish=soupNode:FindFirstChild("Dish"):FindFirstChild("ItemIcon")
local dishImage=dish:FindFirstChild("HudIcon"):FindFirstChild("AtlasSprite")
assert(dishImage:GetAttribute("Art")=="soup" and dishImage:FindFirstChildOfClass("UICorner").CornerRadius.Offset==3)
local inputArt=ingredients:FindFirstChild("Ingredient_4"):FindFirstChild("ItemIcon"):FindFirstChild("HudIcon"):FindFirstChild("AtlasSprite")
assert(not inputArt:FindFirstChildOfClass("UICorner"))
local cook,blocked=soupNode:FindFirstChild("Cook"),saladNode:FindFirstChild("Cook")
assert(cook.Interactable and not blocked.Interactable)
assert(saladNode:FindFirstChild("Ingredients"):FindFirstChild("Ingredient_9"):FindFirstChild("RequiredCount").Text=="0/2")
assert(ingredients:FindFirstChild("Ingredient_4"):FindFirstChild("RequiredCount").Text=="×2")
for _,width in ipairs({300,640}) do
 recipes.AbsoluteSize=Vector2.new(width,330)
 local inside=ingredients.Position.X.Offset+ingredients.Size.X.Offset
 local buttonLeft=soupNode.Size.X.Offset+cook.Position.X.Offset-cook.Size.X.Offset
 assert(inside<=buttonLeft and cook.Size.Y.Offset==44 and ingredients.Size.Y.Offset>0)
 if width==300 then assert(soupNode.Size.Y.Offset>76) end -- extra ingredients wrap in the middle.
end
assert(soupNode:FindFirstChild("Dish"):FindFirstChild("DishName").Text=="Vegetable soup")
locale="ru-ru";mods.LanguageState.Changed:Fire()
assert(collectAll.Text=="Забрать всё")
assert(recipes:FindFirstChild("Recipe_soup"):FindFirstChild("Dish"):FindFirstChild("DishName").Text=="Овощной суп")
soupNode=recipes:FindFirstChild("Recipe_soup")
cook=soupNode:FindFirstChild("Cook")
blocked=recipes:FindFirstChild("Recipe_salad"):FindFirstChild("Cook")
blocked.Activated:Fire();assert(#eventQueue==0)
cook.Activated:Fire();cook.Activated:Fire();assert(#eventQueue==1 and not cook.Interactable)
flush()
assert(table.concat(calls,",")=="inspect,cook" and cook.Interactable)
assert(soupNode==recipes:FindFirstChild("Recipe_soup")) -- repeated mutations don't rebuild focus/rows
assert(panel:FindFirstChild("CookingFooter"):FindFirstChild("CookingStatus").Text=="В очередь добавлена порция.")
local soupProgress=soupNode:FindFirstChild("QueueProgress")
local saladProgress=saladNode:FindFirstChild("QueueProgress")
local soupFill=soupProgress:FindFirstChild("Fill")
local saladFill=saladProgress:FindFirstChild("Fill")
local priority=saladNode:FindFirstChild("Dish")
assert(soupProgress.Visible and soupProgress:FindFirstChild("QueueCount").Text=="1/10")
assert(priority.Interactable and not soupNode:FindFirstChild("Dish").Interactable)
assert(soupFill.Size.X.Scale==0 and saladFill.Size.X.Scale==0 and saladProgress.Visible)
serverNow=103;heartbeat:Fire(.21)
assert(math.abs(soupFill.Size.X.Scale-.3)<.001 and saladFill.Size.X.Scale==0)
responses.prioritize=snap("cooking",true,3,group(10,0,0,7),group(2,0,0,10,113))
priority.Activated:Fire();priority.Activated:Fire();assert(#eventQueue==1)
flush()
assert(table.concat(calls,",")=="inspect,cook,prioritize")
assert(soupProgress:FindFirstChild("QueueState").Text=="На паузе")
serverNow=107;heartbeat:Fire(.21)
assert(math.abs(soupFill.Size.X.Scale-.3)<.001 and math.abs(saladFill.Size.X.Scale-.4)<.001)
assert(not priority.Interactable)

responses.inspect=snap("cooking",true,4,group(10,5,5,7),group(2,0,0,6,113))
socket:SetAttribute("Game1FireplaceQueueRevision",4)
events.OnClientEvent:Fire()
assert(#eventQueue==1)
flush()
local collect=soupNode:FindFirstChild("Collect")
assert(collect.Visible and collect.Interactable and collect.Text=="Забрать ×5" and soupProgress:FindFirstChild("QueueCount").Text=="6/10")
for _,width in ipairs({300,640}) do
 recipes.AbsoluteSize=Vector2.new(width,330)
 local inside=ingredients.Position.X.Offset+ingredients.Size.X.Offset
 local buttonLeft=soupNode.Size.X.Offset+cook.Position.X.Offset-cook.Size.X.Offset
 assert(inside<=buttonLeft and collect.Size.Y.Offset==44 and cook.Size.Y.Offset==44)
 assert(cook.Position.Y.Offset+22<collect.Position.Y.Offset-22 and collect.Position.Y.Offset+22<soupProgress.Position.Y.Offset)
 assert(soupProgress.Position.Y.Offset+soupProgress.Size.Y.Offset<soupNode.Size.Y.Offset)
end
responses.collect=snap("cooking",true,5,group(10,5,0,7),group(2,0,0,6,113))
collect.Activated:Fire();flush()
assert(not collect.Visible and cook.Interactable and calls[#calls]=="collect")

-- An in-flight serving can finish on embers; subsequent queued servings freeze.
responses.inspect=snap("cooking",false,6,group(10,1,1,7),group(2,0,0,6,113))
socket:SetAttribute("Game1FireplaceFuelState","embers");flush()
assert(not cook.Interactable and collect.Interactable and not priority.Interactable)
serverNow=110;heartbeat:Fire(.21)
assert(math.abs(saladFill.Size.X.Scale-.7)<.001 and math.abs(soupFill.Size.X.Scale-.3)<.001)
responses.inspect=snap("meal_ready",false,7,group(10,1,1,7),group(2,1,1,10))
socket:SetAttribute("Game1FireplaceQueueRevision",7);flush()
serverNow=120;heartbeat:Fire(.21)
assert(saladFill.Size.X.Scale==0 and math.abs(soupFill.Size.X.Scale-.3)<.001)
assert(saladProgress:FindFirstChild("QueueState").Text=="На паузе")
cook.Activated:Fire();priority.Activated:Fire();assert(#eventQueue==0)
responses.collect=snap("meal_ready",false,7,group(10,1,1,7),group(2,1,1,10))
responses.collect.ok=false;responses.collect.error="inventory_full"
events.OnClientEvent:Fire({full=true});assert(#eventQueue==0)
collect.Activated:Fire();flush()
assert(collect.Visible and collect.Interactable and panel:FindFirstChild("CookingFooter"):FindFirstChild("CookingStatus").Text=="Инвентарь заполнен.")
local saladCollect=saladNode:FindFirstChild("Collect")
assert(collect.Visible and saladCollect.Visible and collectAll.Interactable)
responses.collect_all=snap("meal_ready",false,7,group(10,1,1,7),group(2,1,1,10))
responses.collect_all.ok=false;responses.collect_all.error="inventory_full"
local beforeBulk=#calls
collectAll.Activated:Fire();collectAll.Activated:Fire();assert(#eventQueue==1)
flush()
assert(#calls==beforeBulk+1 and calls[#calls]=="collect_all")
assert(collect.Visible and saladCollect.Visible and collectAll.Interactable and status.Text=="Инвентарь заполнен.")
responses.collect_all=snap("cold",false,8,group(10,1,0,7),group(2,1,0,10))
collectAll.Activated:Fire();flush()
assert(#calls==beforeBulk+2 and calls[#calls]=="collect_all" and not collect.Visible and not saladCollect.Visible)
assert(not collectAll.Interactable and gui.Parent==playerGui and soupNode==recipes:FindFirstChild("Recipe_soup"))

panel:FindFirstChild("Close").Activated:Fire()
assert(not playerGui:FindFirstChild("Game1CampfireCooking"))
responses.inspect=snap("ready",true,9,nil,nil)
assert(controller.Open(socket));flush()
gui,panel,recipes=window()
responses.cook=false -- No documented reply; exercise the ambiguous transport recovery path.
local button=recipes:FindFirstChild("Recipe_soup"):FindFirstChild("Cook")
button.Activated:Fire();flush();button.Activated:Fire();assert(#eventQueue==0)
assert(not button.Interactable and panel:FindFirstChild("CookingFooter"):FindFirstChild("Refresh").Visible)
responses.cook=snap("cooking",true,10,group(1,0,0,10,130),nil)
panel:FindFirstChild("CookingFooter"):FindFirstChild("Refresh").Activated:Fire();flush()
assert(recipes:FindFirstChild("Recipe_soup"):FindFirstChild("Cook").Interactable)
inRange=false;heartbeat:Fire(.21);assert(not playerGui:FindFirstChild("Game1CampfireCooking"))
assert(not controller.Open(socket))
inRange=true;controller.Open(socket)
local former=playerGui:FindFirstChild("Game1CampfireCooking")
former:Destroy()
controller.Open(socket);flush()
assert(former.Parent==nil and playerGui:FindFirstChild("Game1CampfireCooking"))
player.CharacterRemoving:Fire();assert(not playerGui:FindFirstChild("Game1CampfireCooking"))

-- Actual embedded fuel transport + view, with the exact source and server clock.
local function fuel(available,recommended,seconds,burning)
 return {available=available,recommended=recommended,remainingSeconds=seconds,secondsPerWood=5,
  queueRemainingSeconds=25,canAdd=true,burning=burning,syncedAt=serverNow}
end
serverNow=125
local response={ok=true,fuel=fuel(12,3,10,true)}
local callsFuel={}
function remote:InvokeServer(op,attached,...)
 assert(attached==socket)
 local args=table.pack(...)
 assert(op=="inspect_fuel" and args.n==0 or op=="add_fuel" and args.n==1)
 table.insert(callsFuel,{op,args[1]})
 return response
end
local allowed=true
local parent=object("Frame");parent.Parent=playerGui
local fuelPanel=require({Name="FireplaceFuelPanel"}).Create(parent,function(at)return allowed and at==socket end)
assert(fuelPanel.Open(socket));flush()
local form=assert(parent:FindFirstChild("FuelDetails"))
assert(form.Visible and not playerGui:FindFirstChild("Game1CampfireCooking"))
local quantity=assert(form:FindFirstChild("Quantity"))
local plus,minus=assert(form:FindFirstChild("Increase")),assert(form:FindFirstChild("Decrease"))
local add,all=assert(form:FindFirstChild("Add")),assert(form:FindFirstChild("AddAll"))
local back,burn,stock=form:FindFirstChild("Back"),form:FindFirstChild("ProjectedBurn"),form:FindFirstChild("Stock")
assert(form:FindFirstChild("WoodIcon"):FindFirstChild("ItemIcon"):FindFirstChild("HudIcon"):FindFirstChild("AtlasSprite"):GetAttribute("Art")=="wood")
assert(quantity.Text=="3" and #callsFuel==1 and fuelPanel.Height==144)
assert(stock.Text=="Всего есть: 12" and burn.Text=="Горение после: 0:25")
serverNow=129;fuelPanel.Step(socket,.2,serverNow)
assert(burn.Text=="Горение после: 0:21")
for _,width in ipairs({216,312}) do
 form.AbsoluteSize=Vector2.new(width,if width==216 then 120 else 144)
 local left=quantity.Position.X.Offset
 local quantityRight=left+width*quantity.Size.X.Scale+quantity.Size.X.Offset
 assert(minus.Position.X.Offset+minus.Size.X.Offset<=left and quantityRight<=width+plus.Position.X.Offset)
 assert(width*(add.Position.X.Scale+add.Size.X.Scale)+add.Size.X.Offset<=width*all.Position.X.Scale)
 assert(form.ScrollingEnabled==(width==216))
end
local function pointer(kind)
 local p=object("InputObject");p.UserInputType=Enum.UserInputType[kind]
 return p
end
local mouse=pointer("MouseButton1")
plus.InputBegan:Fire(mouse);assert(quantity.Text=="4")
fuelPanel.Step(socket,.2,129);assert(quantity.Text=="4")
fuelPanel.Step(socket,.2,129);assert(quantity.Text=="5")
input.InputEnded:Fire(pointer("MouseButton1"))
plus.Activated:Fire(mouse)
fuelPanel.Step(socket,1,129);assert(quantity.Text=="5")
local touch=pointer("Touch")
minus.InputBegan:Fire(touch);assert(quantity.Text=="4")
touch.UserInputState=Enum.UserInputState.Cancel
fuelPanel.Step(socket,1,129);assert(quantity.Text=="4")
plus.InputBegan:Fire(pointer("Touch"));assert(quantity.Text=="5")
input.WindowFocusReleased:Fire()
fuelPanel.Step(socket,1,129);assert(quantity.Text=="5")
plus.Activated:Fire(pointer("Gamepad1"));assert(quantity.Text=="6")
quantity:CaptureFocus();quantity.Text="99";quantity:ReleaseFocus();assert(quantity.Text=="12")
quantity:CaptureFocus();quantity.Text="bad";quantity:ReleaseFocus();assert(quantity.Text=="0" and not add.Interactable)
quantity:CaptureFocus();quantity.Text="2";assert(add.Interactable);quantity:ReleaseFocus()
response={ok=true,fuel=fuel(1,1,20,true)}
add.Activated:Fire();add.Activated:Fire();assert(#eventQueue==1)
flush()
assert(#callsFuel==2 and callsFuel[2][1]=="add_fuel" and callsFuel[2][2]==2)
assert(quantity.Text=="2" and stock.Text=="Всего есть: 1" and not add.Interactable and all.Interactable)
add.Activated:Fire();assert(#eventQueue==0)
-- The following replicated stock change must not restore the recommendation.
socket:SetAttribute("Game1FireplaceFuelEndsAt",149);flush()
assert(quantity.Text=="2" and not add.Interactable and minus.Interactable)
assert(callsFuel[#callsFuel][1]=="inspect_fuel")
response={ok=true,fuel=fuel(0,0,70,true)}
all.Activated:Fire();flush()
assert(#callsFuel==4 and callsFuel[4][2]=="all" and quantity.Text=="0" and not all.Interactable and not add.Interactable)
back.Activated:Fire();assert(not form.Visible)
response={ok=true,fuel=fuel(4,4,0,false)}
assert(fuelPanel.Open(socket));flush();assert(form.Visible and burn.Text=="Горение после: 0:20")
response=false
all.Activated:Fire();flush();assert(not all.Interactable and add.Text=="Обновить")
response={ok=true,fuel=fuel(4,1,10,true)}
add.Activated:Fire();flush();assert(add.Interactable)
local count=#callsFuel
all.Activated:Fire();allowed=false;flush()
assert(#callsFuel==count and not form.Visible and not fuelPanel.Step(socket,1,130))
allowed=true;assert(fuelPanel.Open(socket));back.Activated:Fire();flush()
assert(#callsFuel==count and not form.Visible)
return true
`;
const vm=await LuauState.createAsync();
try{
 const body=Object.entries(paths).map(([m,path])=>'defs.'+m+'=function()\n'+readFileSync(new URL('../../'+path,import.meta.url),'utf8')+'\nend').join('\n');
 const source=pre+body+post;
 try { assert.deepEqual(await vm.loadstring(source,'campfire-cooking-ui',true)(),[true]); }
 catch (error) {
  const line=Number(String(error).match(/:(\d+):/)?.[1]);
  if (line) console.error(source.split('\n').slice(line-3,line+2).join('\n'));
  throw error;
 }
 console.log('PASS: real cooking modal, both viewport widths, queue counter/clock, priority/held progress, cold collect, capacity layout, ID-only ops, single/bulk claim including full inventory and adaptive footer, 3px dish-only rounding, embedded fuel clock, exact amounts/All, PC/touch hold and cancel, retry and range.');
}finally{vm.destroy();}

