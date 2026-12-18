// Roblox UI/RPC doubles exercise the real shop router, responsive steps and pulse.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url);
const names=['InteractionWindowRouter','ShopWindow','ShopUi','ShopDetail','ShopQuestFocus','NpcModal','NpcText'];
const vm=await LuauState.createAsync();
try {
 const source=[
`local function signal()
 local handlers={}
 local function connect(_,f) handlers[f]=true;return {Disconnect=function()handlers[f]=nil end}end
 return {Connect=connect,Once=function(self,f)local c;c=connect(self,function(...)c.Disconnect();f(...)end);return c end,
 Fire=function(_,...)for fn in pairs(table.clone(handlers))do fn(...)end end}
end
local w,h=900,700
local Vector2={new=function(x,y)return {X=x,Y=y}end,zero={X=0,Y=0}}
local UDim={new=function(s,o)return {Scale=s,Offset=o}end}
local UDim2={new=function(sx,ox,sy,oy)return {X=UDim.new(sx,ox),Y=UDim.new(sy,oy)}end}
UDim2.fromScale=function(x,y)return UDim2.new(x,0,y,0)end
UDim2.fromOffset=function(x,y)return UDim2.new(0,x,0,y)end
local function rgb(r,g,b)
 return setmetatable({R=r,G=g,B=b},{__index={Lerp=function(a, c, t)
  return rgb(a.R+(c.R-a.R)*t,a.G+(c.G-a.G)*t,a.B+(c.B-a.B)*t)
 end}})
end
local Color3={fromRGB=function(r,g,b)return rgb(r/255,g/255,b/255)end,new=rgb}
local function enum()return setmetatable({},{__index=function(_,k)return k end})end
local Enum=setmetatable({},{__index=function()return enum()end})
local function gui(kind)
 local p={Name=kind,Visible=true,Enabled=true,ZIndex=1,Activated=signal(),Destroying=signal(),Changed=signal()}
 local children,signals,attrs={}, {},{}
 local o={}
 function o:IsA(k)return kind==k end
 function o:GetChildren()return table.clone(children)end
 function o:FindFirstChild(n)for _,ch in ipairs(children)do if ch.Name==n then return ch end end end
 function o:WaitForChild(n)return self:FindFirstChild(n)end
 function o:GetPropertyChangedSignal(n)if not signals[n] then signals[n]=signal() end;return signals[n]end
 function o:SetAttribute(k,v)attrs[k]=v end
 function o:GetAttribute(k)return attrs[k]end
 function o:_drop(ch)local at=table.find(children,ch);if at then table.remove(children,at)end end
 function o:_add(ch)table.insert(children,ch)end
 function o:Destroy()p.Destroying:Fire();for _,c in table.clone(children)do c:Destroy()end;o.Parent=nil end
 return setmetatable(o,{__index=function(_,key)
  if key=="AbsoluteSize" then return Vector2.new(w,h) end
  if key=="AbsoluteContentSize" then return Vector2.new(0,100)end
  return p[key]
 end,__newindex=function(_,key,v)
  if key=="Parent" then if p.Parent then p.Parent:_drop(o)end;p.Parent=v;if v then v:_add(o)end
  else p[key]=v end
  if key=="Value" then p.Changed:Fire(v) end
 end})
end
local Instance={new=gui}
local playerGui=gui("PlayerGui")
local player={CharacterRemoving=signal(),WaitForChild=function()return playerGui end}
local Players={LocalPlayer=player}
local remotes=gui("Folder")
remotes.ChildAdded=signal()
local opened=gui("RemoteEvent");opened.Name="NpcInteractionOpened";opened.OnClientEvent=signal();opened.Parent=remotes
local buyRemote=gui("RemoteFunction");buyRemote.Name="NpcShopPurchase";buyRemote.Parent=remotes
local calls,reply={},nil
function buyRemote:InvokeServer(session,key,seq)
 table.insert(calls,{session,key,seq})
 return assert(reply)
end
local function node(n)return {Name=n,WaitForChild=function(_,key)return if key=="Game1Remotes" then remotes else node(key)end}end
local TweenInfo={new=function(time,style,direction,repeatCount,reverse)
 assert(time>.4 and repeatCount==-1 and reverse)
 return time
end}
local started,stopped=0,0
local tween={Create=function(_,phase,timing,target)return {
 Play=function()started+=1;phase.Value=target.Value end,
 Cancel=function()stopped+=1 end,
}end}
local game={GetService=function(_,k)return ({Players=Players,ReplicatedStorage=node("RS"),TweenService=tween})[k]end}
local task={spawn=function(fn)fn()end}
local warn=function()end
local script={Parent=node("Npc")};script.Parent.Parent=node("Client")
local modules={}
local locale="ru-ru"
local languageChanged=signal()
local longLabel="items.a_long_registered_ingredient_with_a_localized_label"
local cache={LanguageState={Current=function()return locale end,Has=function(k)return k==longLabel end,
 Translate=function()return if locale=="ru-ru"
  then "\\u{041e}\\u{0447}\\u{0435}\\u{043d}\\u{044c} \\u{0434}\\u{043b}\\u{0438}\\u{043d}\\u{043d}\\u{043e}\\u{0435} \\u{043d}\\u{0430}\\u{0437}\\u{0432}\\u{0430}\\u{043d}\\u{0438}\\u{0435} \\u{0438}\\u{043d}\\u{0433}\\u{0440}\\u{0435}\\u{0434}\\u{0438}\\u{0435}\\u{043d}\\u{0442}\\u{0430}"
  else "A long localized ingredient label which needs to wrap in a small window" end,Changed=languageChanged},
 HudIcons={Has=function(k)return k=="art" end,Mount=function(icon,k,_,size)
  local canvas=gui("Frame");canvas.Name="TestArt";canvas.Size=UDim2.fromScale(size,size);canvas.Parent=icon
 end},
 ItemCatalog={GetBySlug=function(s)return {name=s,iconKey=if s=="newbie_axe" or s=="iron_ore" then "art" else nil}end}}
local function require(ref)local name=ref.Name;if not cache[name] then cache[name]=assert(modules[name],name)()end;return cache[name]end`,
 ...names.map(n=>'modules.'+n+'=function()\n'+readFileSync(new URL('src/client/npc/'+n+'.luau',root),'utf8')+'\nend'),
`require({Name="ShopWindow"}).Start();require({Name="InteractionWindowRouter"}).Start()
local function offer(slug,key)
 return {offerKey=key,product={slug=slug,count=1},ingredients={{slug="iron_ore",count=1},
  {slug="a_long_registered_ingredient_with_a_localized_label",count=3},{slug="planks",count=2},
  {slug="steel",count=1},{slug="gold",count=1},{slug="seasonal_ore",count=99}}}
end
local sectionA={id="a",title="Mixed",iconKey="art",recipes={offer("steel","1:1"),offer("newbie_axe","1:2"),offer("newbie_pickaxe","1:3")}}
local sectionB={id="b",title="No goals",recipes={offer("planks","2:1")}}
local data={session="verified session",nextSeq=1,title="Workshop",pages={sectionA,sectionB}}
-- More sections than a full row; force partial rows on desktop and compact layouts.
for i=3,7 do table.insert(data.pages,{id=tostring(i),title="A longer section label "..i,recipes={}}) end
local function show(goals)
 data.questGuide=goals
 opened.OnClientEvent:Fire({windowType="blacksmith",payload=table.clone(data)})
 return assert(playerGui:FindFirstChild("Game1BlacksmithWindow"))
end
local function find(p,n)return assert(p:FindFirstChild(n),n)end
local function frame(window)
 local view=find(window,"SafeViewport")
 local card=find(view,"ShopCard")
 return view,find(card,"Header"),find(card,"Body")
end
local function tile(body,list,index)
 local k=find(find(body,list),"Grid")
 for _,o in ipairs(k:GetChildren())do if o:IsA("TextButton") and o.LayoutOrder==index then return o end end
 error("missing tile")
end
local ui=require({Name="ShopUi"})
local function checkSectionIcon(parent, size, hasArt)
 local f=find(parent,"IconFrame")
 assert(f.Size.X.Offset==size+10 and f.Size.Y.Offset==size+10)
 assert(not parent:FindFirstChild("UIStroke") and not parent:FindFirstChild("QuestPulse"))
 local stroke=find(f,"IconBorder")
 local round=assert(f:FindFirstChild("UICorner"))
 assert(stroke.Thickness==3 and stroke.BorderStrokePosition==Enum.BorderStrokePosition.Inner)
 assert(stroke.Color==ui.Accent and not parent:FindFirstChild("QuestDim"))
 assert(round.CornerRadius.Offset==3)
 local art=find(f,"ItemIcon")
 assert(art.Size.X.Offset==size and art.Size.Y.Offset==size)
 assert(art.Position.X.Offset-stroke.Thickness==2 and art.Position.Y.Offset-stroke.Thickness==2)
 assert(f.Size.X.Offset-art.Size.X.Offset-art.Position.X.Offset-stroke.Thickness==2)
 assert(f.Size.Y.Offset-art.Size.Y.Offset-art.Position.Y.Offset-stroke.Thickness==2)
 assert((art:FindFirstChild("TestArt")~=nil)==hasArt)
 local label=find(parent,"Caption")
 assert(label.Parent==parent and label.TextXAlignment==Enum.TextXAlignment.Center and label.TextWrapped)
 assert(f.Position.X.Scale==.5 and f.AnchorPoint.X==.5)
 assert(label.TextSize==14 and label.Position.Y.Offset == f.Position.Y.Offset+f.Size.Y.Offset+5 and parent.Size.Y.Offset>=44)
end
local function checkGrid(body, list, expectedCount)
 local scroll=find(body,list)
 local grid=find(scroll,"Grid")
 local rows={}
 local pad=find(scroll,"UIPadding")
 local bodyHeight=math.min(h-12,465)-68
 local top=grid.Position.Y.Offset
 local content=grid.Size.Y.Offset
 assert(pad.PaddingTop.Offset==4 and pad.PaddingBottom.Offset==4)
 if content+8<=bodyHeight then
  assert(math.abs(top+4+content/2-bodyHeight/2)<=.5,"fitting group is vertically centered")
 else
  assert(top==0 and scroll.AutomaticCanvasSize==Enum.AutomaticSize.Y,"overflow starts at the top and scrolls")
 end
 for i=1,expectedCount do
  local b=tile(body,list,i)
  local x,y=b.Position.X,b.Position.Y.Offset
  assert(x.Scale==.5 and b.AnchorPoint.X==.5 and b.Size.X.Offset>=67)
  local row=rows[y]
  if not row then row={first=x.Offset,last=x.Offset,width=b.Size.X.Offset,count=0};rows[y]=row end
  if row.count>0 then assert(x.Offset-row.last>=row.width+8) end
  row.count+=1
  row.last=x.Offset
 end
 local number=0
 for _,row in pairs(rows) do assert(math.abs(row.first+row.last)<.001);number+=1 end
 if expectedCount>=7 then assert(number>1) end
end
local function checkHeader(header, firstScreen)
 local label=find(header,"ShopTitle")
 if firstScreen then
  assert(label.TextXAlignment==Enum.TextXAlignment.Center and label.TextWrapped)
  assert(label.Position.X.Offset*2==-label.Size.X.Offset)
 else
  assert(label.TextXAlignment==Enum.TextXAlignment.Left and not label.TextWrapped)
  assert(label.Position.X.Offset==56 and label.Size.X.Offset==-112)
 end
end
local function checkOfferGrid(body)
 local grid=find(find(body,"MultisellRecipes"),"Grid")
 local layout=find(grid,"UIGridLayout")
 assert(layout.CellSize.Y.Offset==101 and layout.CellPadding.X.Offset==8)
 local b=tile(body,"MultisellRecipes",2)
 assert(find(b,"ItemIcon").Size.X.Offset==38 and not b:FindFirstChild("IconFrame"))
 assert(find(b,"ProductName").TextColor3==ui.ProductName and ui.ProductName.R==1 and ui.ProductName.G==1 and ui.ProductName.B==1)
 assert(find(b,"Quantity").TextColor3==ui.BrightGold and ui.BrightGold.G>ui.Accent.G)
 local bright=0
 for _, tile in ipairs(grid:GetChildren()) do
  if tile:IsA("TextButton") then
   local border=find(tile,"UIStroke")
   if border.Color==ui.BrightGold then
    bright+=1
    assert(tile.BackgroundColor3==ui.Selected)
   else
    assert(border.Color==ui.Edge and tile.BackgroundColor3~=ui.Selected)
   end
   local guide=tile:FindFirstChild("QuestPulse")
   if guide then assert(guide.Color==ui.BrightGold) end
  end
 end
 assert(bright==1)
 local iconArt=find(find(b,"ItemIcon"),"TestArt")
 assert(iconArt.Size.X.Scale==.83)
end
local function checkCheckout(details, windowHeight)
 local footer=find(details,"CheckoutFooter")
 local scroll=find(details,"Details")
 local button=find(footer,"Buy")
 local content=find(scroll,"Content")
 local ingredientCount=0
 local product=find(content,"Product")
 local hasArt=product:FindFirstChild("ItemIcon")~=nil
 local icon=find(product,if hasArt then "ItemIcon" else "UnillustratedItem")
 assert(icon.Size.X.Offset==44 and icon.Position.X.Offset==0 and not product:FindFirstChild("IconFrame"))
 local identification=find(product,"Identification")
 assert(identification.Position.X.Offset==56)
 assert(find(identification,"ProductName").TextColor3==ui.ProductName)
 assert(find(identification,"Quantity").TextColor3==ui.BrightGold)
 for _, row in ipairs(content:GetChildren()) do
  if row.Name=="Ingredient" then
   ingredientCount+=1
   assert(row.Size.Y.Offset==36 and not row:FindFirstChild("IconFrame"))
   assert(find(row,"IngredientName").Font==Enum.Font.GothamBold)
   local quantity=find(row,"Quantity")
   assert(quantity.Font==Enum.Font.GothamBold and quantity.TextColor3==ui.BrightGold)
   assert(find(row,if ingredientCount==1 then "ItemIcon" else "UnillustratedItem").Size.X.Offset==28)
   if ingredientCount==2 then
    for _, child in ipairs(row:GetChildren()) do
     if child:IsA("TextLabel") and child.Position.X.Offset==40 then
      assert(child.Text==cache.LanguageState.Translate(longLabel))
     end
    end
   end
  end
 end
 assert(ingredientCount==6 and scroll.AutomaticCanvasSize==Enum.AutomaticSize.Y and scroll.ClipsDescendants)
 local paneHeight=math.min(windowHeight-12,465)-68
 local lowerDetail=scroll.Position.Y.Offset + scroll.Size.Y.Scale*paneHeight + scroll.Size.Y.Offset
 local upperFooter=footer.Position.Y.Scale*paneHeight+footer.Position.Y.Offset-footer.AnchorPoint.Y*footer.Size.Y.Offset
 assert(lowerDetail+6<=upperFooter and lowerDetail>scroll.Position.Y.Offset)
 assert(button.Size.Y.Offset>=44 and button.TextWrapped and footer.Position.Y.Offset==-10)
 local round,padding
 for _, c in ipairs(button:GetChildren())do
  if c:IsA("UICorner")then round=c end
  if c:IsA("UIPadding")then padding=c end
 end
 assert(round.CornerRadius.Offset==5)
 for _,k in {"PaddingLeft","PaddingRight","PaddingTop","PaddingBottom"}do assert(padding[k].Offset==3)end
 -- Scroll all the way through a long recipe: the viewport stays behind the footer
 -- and the actual last row is in the auto-sized scrolling content, never its sibling.
 scroll.CanvasPosition=Vector2.new(0,9*36)
 assert(scroll.CanvasPosition.Y>0 and content.Parent==scroll and button.Parent==footer)
end
local function glows(b)
 local stroke=b:FindFirstChild("QuestPulse")
 return stroke and stroke.Enabled
end
local function dim(b)
 local layer=b:FindFirstChild("QuestDim")
 return layer and layer.Visible
end
local window=show(nil)
local _,hdr,body=frame(window)
assert(not glows(tile(body,"MultisellSections",1)) and not dim(tile(body,"MultisellSections",2)))
assert(not glows(find(hdr,"Close")) and started==0)
find(hdr,"Close").Activated:Fire()
local goals={["1:2"]="newbie_axe",["1:3"]="newbie_pickaxe"}
window=show(goals)
local view,hdr,body=frame(window)
local a,b=tile(body,"MultisellSections",1),tile(body,"MultisellSections",2)
checkHeader(hdr,true);checkGrid(body,"MultisellSections",7)
checkSectionIcon(a,57,true);checkSectionIcon(b,57,false)
assert(not glows(a) and not dim(a) and not glows(b) and not dim(b) and not dim(find(hdr,"Close")))
assert(started==0)
b.Activated:Fire() -- There is no quest highlight on the way into any section.
local veil=find(tile(body,"MultisellRecipes",1),"QuestDim")
assert(not veil.Active and not veil.Interactable and veil:GetAttribute("WorldInputPassthrough"))
assert(glows(find(hdr,"Back")) and dim(tile(body,"MultisellRecipes",1)))
find(hdr,"Back").Activated:Fire();checkHeader(hdr,true);checkGrid(body,"MultisellSections",7);a.Activated:Fire()
local steel,axe,pick=tile(body,"MultisellRecipes",1),tile(body,"MultisellRecipes",2),tile(body,"MultisellRecipes",3)
local details=find(body,"SelectedRecipe");local buy=find(find(details,"CheckoutFooter"),"Buy")
assert(dim(steel) and glows(axe) and glows(pick) and glows(buy))
assert(find(axe,"UIStroke").Color==ui.BrightGold and find(pick,"UIStroke").Color==ui.Edge)
assert(find(buy,"QuestPulse").Color==ui.Accent)
checkHeader(hdr,false);checkOfferGrid(body)
checkCheckout(details,h)
reply={ok=false,error="insufficient_items",nextSeq=2};buy.Activated:Fire()
assert(calls[1][1]=="verified session" and calls[1][2]=="1:2" and calls[1][3]==1)
assert(glows(axe) and glows(pick) and glows(buy))
checkCheckout(details,h) -- failure message also has its own footer space
locale="en-us";languageChanged:Fire();assert(buy.Text=="Buy")
checkCheckout(details,h)
reply={ok=true,nextSeq=3};buy.Activated:Fire()
assert(calls[2][3]==2 and dim(axe) and not glows(axe) and glows(pick))
pick.Activated:Fire();assert(glows(buy));checkOfferGrid(body)
assert(find(axe,"UIStroke").Color==ui.Edge and find(pick,"UIStroke").Color==ui.BrightGold)
reply={ok=true,nextSeq=4};buy.Activated:Fire()
assert(not glows(axe) and not glows(pick) and not dim(steel) and not dim(buy))
assert(started>0 and stopped>0)
find(hdr,"Close").Activated:Fire()
w,h=375,520
window=show(goals)
local view,hdr,body=frame(window)
checkHeader(hdr,true);checkGrid(body,"MultisellSections",7)
a=tile(body,"MultisellSections",1);a.Activated:Fire()
checkOfferGrid(body)
steel,axe,pick=tile(body,"MultisellRecipes",1),tile(body,"MultisellRecipes",2),tile(body,"MultisellRecipes",3)
details=find(body,"SelectedRecipe");buy=find(find(details,"CheckoutFooter"),"Buy")
assert(not details.Visible and glows(axe) and glows(pick) and not glows(buy))
axe.Activated:Fire()
assert(details.Visible and not find(body,"MultisellRecipes").Visible and glows(buy) and not glows(pick))
checkCheckout(details,h)
reply={ok=true,nextSeq=2};buy.Activated:Fire()
assert(not glows(buy) and glows(find(hdr,"Back")))
find(hdr,"Back").Activated:Fire()
assert(glows(pick) and not glows(axe))
pick.Activated:Fire()
w,h=568,265;view:GetPropertyChangedSignal("AbsoluteSize"):Fire()
assert(details.Visible and not find(body,"MultisellRecipes").Visible and glows(buy))
checkCheckout(details,h)
w,h=700,265;view:GetPropertyChangedSignal("AbsoluteSize"):Fire()
assert(details.Visible and find(body,"MultisellRecipes").Visible and glows(buy))
checkOfferGrid(body)
checkCheckout(details,h)
w,h=900,700;view:GetPropertyChangedSignal("AbsoluteSize"):Fire()
checkCheckout(details,h)
local beforeStop=stopped
find(hdr,"Close").Activated:Fire()
assert(stopped>beforeStop and not playerGui:FindFirstChild("Game1BlacksmithWindow"))
window=show(nil)
_,hdr,body=frame(window)
assert(not glows(tile(body,"MultisellSections",1)))
tile(body,"MultisellSections",1).Activated:Fire()
checkOfferGrid(body)
assert(not glows(tile(body,"MultisellRecipes",1)) and find(tile(body,"MultisellRecipes",1),"UIStroke").Color==ui.BrightGold)
find(hdr,"Back").Activated:Fire()
checkGrid(body,"MultisellSections",7)
find(hdr,"Close").Activated:Fire()
w,h=375,520
data.pages={sectionA,sectionB}
window=show(goals)
local view,hdr,body=frame(window)
checkGrid(body,"MultisellSections",2) -- portrait with ample vertical room
w,h=600,205;view:GetPropertyChangedSignal("AbsoluteSize"):Fire()
checkGrid(body,"MultisellSections",2) -- same group in a short view must not have a negative offset
return true`].join('\n');
 assert.deepEqual(await vm.loadstring(source,'shop-quest-focus',true)(),[true]);
 console.log('PASS: Centered and neutral sections, brighter real selection and quantities, white product names, bold ingredients, preserved checkout and quest guidance on desktop and phone.');
} finally {vm.destroy();}
