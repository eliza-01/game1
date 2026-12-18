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
local Color3={fromRGB=function(...)return {...}end,new=function(...)return {...}end}
local function enum()return setmetatable({},{__index=function(_,k)return k end})end
local Enum=setmetatable({},{__index=function()return enum()end})
local function gui(kind)
 local p={Visible=true,ZIndex=1,Activated=signal(),Destroying=signal(),Changed=signal()}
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
local cache={LanguageState={Current=function()return "ru-ru"end,Has=function()return false end,Changed=signal()},
 HudIcons={Has=function()return false end,Mount=function()end},
 ItemCatalog={GetBySlug=function(s)return {name=s}end}}
local function require(ref)local name=ref.Name;if not cache[name] then cache[name]=assert(modules[name],name)()end;return cache[name]end`,
 ...names.map(n=>'modules.'+n+'=function()\n'+readFileSync(new URL('src/client/npc/'+n+'.luau',root),'utf8')+'\nend'),
`require({Name="ShopWindow"}).Start();require({Name="InteractionWindowRouter"}).Start()
local function offer(slug,key)
 return {offerKey=key,product={slug=slug,count=1},ingredients={{slug="iron_ore",count=1}}}
end
local sectionA={id="a",title="Mixed",recipes={offer("steel","1:1"),offer("newbie_axe","1:2"),offer("newbie_pickaxe","1:3")}}
local sectionB={id="b",title="No goals",recipes={offer("planks","2:1")}}
local data={session="verified session",nextSeq=1,title="Workshop",pages={sectionA,sectionB}}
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
assert(glows(a) and dim(b) and not glows(b) and not dim(find(hdr,"Close")))
local veil=find(b,"QuestDim")
assert(not veil.Active and not veil.Interactable and veil:GetAttribute("WorldInputPassthrough"))
assert(find(a,"QuestPulse").Transparency==.06)
b.Activated:Fire() -- dimmed UI is still interactive.
assert(glows(find(hdr,"Back")) and dim(tile(body,"MultisellRecipes",1)))
find(hdr,"Back").Activated:Fire();a.Activated:Fire()
local steel,axe,pick=tile(body,"MultisellRecipes",1),tile(body,"MultisellRecipes",2),tile(body,"MultisellRecipes",3)
local details=find(body,"SelectedRecipe");local buy=find(details,"Buy")
assert(dim(steel) and glows(axe) and glows(pick) and glows(buy))
reply={ok=false,error="insufficient_items",nextSeq=2};buy.Activated:Fire()
assert(calls[1][1]=="verified session" and calls[1][2]=="1:2" and calls[1][3]==1)
assert(glows(axe) and glows(pick) and glows(buy))
reply={ok=true,nextSeq=3};buy.Activated:Fire()
assert(calls[2][3]==2 and dim(axe) and not glows(axe) and glows(pick))
pick.Activated:Fire();assert(glows(buy));reply={ok=true,nextSeq=4};buy.Activated:Fire()
assert(not glows(axe) and not glows(pick) and not dim(steel) and not dim(buy))
assert(started>0 and stopped>0)
find(hdr,"Close").Activated:Fire()
w,h=375,520
window=show(goals)
local view,hdr,body=frame(window)
a=tile(body,"MultisellSections",1);a.Activated:Fire()
steel,axe,pick=tile(body,"MultisellRecipes",1),tile(body,"MultisellRecipes",2),tile(body,"MultisellRecipes",3)
details=find(body,"SelectedRecipe");buy=find(details,"Buy")
assert(not details.Visible and glows(axe) and glows(pick) and not glows(buy))
axe.Activated:Fire()
assert(details.Visible and not find(body,"MultisellRecipes").Visible and glows(buy) and not glows(pick))
reply={ok=true,nextSeq=2};buy.Activated:Fire()
assert(not glows(buy) and glows(find(hdr,"Back")))
find(hdr,"Back").Activated:Fire()
assert(glows(pick) and not glows(axe))
pick.Activated:Fire()
w,h=900,700;view:GetPropertyChangedSignal("AbsoluteSize"):Fire()
assert(details.Visible and find(body,"MultisellRecipes").Visible and glows(buy))
local beforeStop=stopped
find(hdr,"Close").Activated:Fire()
assert(stopped>beforeStop and not playerGui:FindFirstChild("Game1BlacksmithWindow"))
window=show(nil)
_,hdr,body=frame(window)
assert(not glows(tile(body,"MultisellSections",1)))
return true`].join('\n');
 assert.deepEqual(await vm.loadstring(source,'shop-quest-focus',true)(),[true]);
 console.log('PASS: real shop window routing, desktop/mobile steps, pulse and nonblocking dim; failed and successful purchases; ordinary, close and reopen.');
} finally {vm.destroy();}
