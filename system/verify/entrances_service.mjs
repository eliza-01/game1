import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const {LuauState}=await import(process.env.LUAU_WEB_MODULE||'luau-web');
const root=new URL('../../',import.meta.url),file=p=>readFileSync(new URL(p,root),'utf8');
const test=`
local V={}
local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
V.__add=function(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
V.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
V.__mul=function(a,b)return v(a.X*b,a.Y*b,a.Z*b)end
V.__index=function(a,k)
 if k=="Magnitude"then return math.sqrt(a.X*a.X+a.Y*a.Y+a.Z*a.Z)end
 if k=="Unit"then return a*(1/a.Magnitude)end
 if k=="Dot"then return function(s,b)return s.X*b.X+s.Y*b.Y+s.Z*b.Z end end
end
local Vector3={new=v}
local F={}
local function f(p)return setmetatable({Position=p},F)end
F.__add=function(a,b)return f(a.Position+b)end
F.__mul=function(a,b)return f(a.Position+b.Position)end
F.__index=function(a,k)
 if k=="RightVector"then return v(1,0,0)end
 if k=="X"or k=="Y"or k=="Z"then return a.Position[k]end
 if k=="PointToObjectSpace"then return function(s,p)return p-s.Position end end
 if k=="PointToWorldSpace"then return function(s,p)return p+s.Position end end
 if k=="VectorToObjectSpace"then return function(s,p)return p end end
end
local CFrame={new=function(p)return f(p)end}
local function typeof(a)return if getmetatable(a)==V then "Vector3"else type(a)end
local function signal()
 local s={handlers={}}
 function s:Connect(cb) self.handlers[cb]=true;return {Disconnect=function()self.handlers[cb]=nil end}end
 function s:Fire(...)local c={};for cb in pairs(self.handlers)do table.insert(c,cb)end;for _,cb in ipairs(c)do if self.handlers[cb]then cb(...)end end end
 return s
end
local function obj(class,name,parent)
 local o={Name=name,ClassName=class,Parent=parent,attrs={},children={},pivot=f(v(0,0,0)),CanCollide=true,Anchored=true,ModelStreamingMode="Default"}
 function o:IsA(k)return self.ClassName==k or (self.ClassName=="Part" and k=="BasePart")end
 function o:IsDescendantOf(p)local n=self.Parent;while n do if n==p then return true end;n=n.Parent end;return false end
 function o:GetFullName()return self.Name end
 function o:GetAttribute(k)return self.attrs[k]end
 function o:SetAttribute(k,val)self.attrs[k]=val end
 function o:FindFirstChild(k)for _,c in ipairs(self.children)do if c.Name==k and c.Parent then return c end end end
 function o:GetDescendants()local list={};local function walk(node)for _,c in ipairs(node.children)do if c.Parent then list[#list+1]=c;walk(c)end end end;walk(self);return list end
 function o:GetPivot()return self.pivot end
 function o:PivotTo(frame)self.pivot=frame end
 function o:Destroy()self.Parent=nil;self.destroyed=true end
 if parent then parent.children[#parent.children+1]=o end
 return o
end
local workspace=obj("Workspace","Workspace");local occupied=false
function workspace:GetPartBoundsInBox()return if occupied then {{}}else {}end
local model=obj("Model","Gate",workspace);model:SetAttribute("Game1EntranceId","zone_d_1")
model:SetAttribute("Game1EntranceSlideDistance",20)
local sliding=obj("Model","SlidingDoor",model)
local leaf=obj("Part","Leaf",sliding);leaf.Size=v(18,14,1);leaf.CFrame=f(v(0,0,0))
local brace=obj("Part","Brace",sliding);brace.Size=v(18,1,1);brace.CFrame=f(v(0,1,0));brace.CanCollide=false
local fixed=obj("Part","Arch",model);fixed.Size=v(22,16,2);fixed.CFrame=f(v(0,1,0))
local created={}
local Instance={new=function(class)local o=obj(class,class);o.Changed=signal();o.Value=0;created[#created+1]=o;return o end}
local function livePass(root)
 local count=0;for _,o in ipairs(created)do if o.ClassName=="NoCollisionConstraint"and not o.destroyed and o.Part1==root then count+=1 end end
 return count
end
local function makePlayer(name,level,p)
 local c=obj("Model",name,workspace);c:SetAttribute("Level",level)
 local r=obj("Part","RootCollider",c);r.Position=p;r.Size=v(2,2,2)
 function c:GetPivot()return f(r.Position)end
 return {Character=c,root=r}
end
local low=makePlayer("Low",4,v(0,0,8))
local high=makePlayer("High",5,v(0,0,100))
local Players={GetPlayers=function()return {low,high}end,PlayerRemoving=signal()}
local added,removed=signal(),signal();local tagged={model}
local CS={GetTagged=function()return tagged end,GetInstanceAddedSignal=function()return added end,GetInstanceRemovedSignal=function()return removed end}
local latest
local TS={}
function TS:Create(value,info,goal)
 local t={value=value,info=info,goal=goal,Completed=signal()}
 function t:Play()latest=self end
 function t:Cancel()self.cancelled=true end
 function t:Destroy()self.destroyed=true end
 return t
end
local Enum={EasingStyle={Linear="Linear"},ModelStreamingMode={Atomic="Atomic"},RaycastFilterType={Include="Include"},PlaybackState={Completed="Completed"}}
local TweenInfo={new=function(d,s)return {duration=d,style=s}end}
local OverlapParams={new=function()return {}end}
local co
local task={spawn=function(cb)co=coroutine.create(cb);assert(coroutine.resume(co))end,wait=function()coroutine.yield()end}
local function tick()local ok,why=coroutine.resume(co);assert(ok,why)end
local function advance(frac,complete)local t=latest;t.value.Value=frac;t.value.Changed:Fire(frac);if complete then t.Completed:Fire("Completed")end end
local function folder(t)t.WaitForChild=function(s,k)return assert(s[k],k)end;return t end
local Policy=(function() POLICY end)()
local Grid=(function() GRID end)()
local Proximity=(function() PROXIMITY end)()
local registry={zone_d_1={label="Zone D-1",minimumLevel=5,openingSpeed=10}}
local Root={Get=function(player)return player.root end}
local Warp={Attribute="Game1WorldWarpRevision"}
local corrected=0
local Transfer={Apply=function(player,char,root,target,reason)assert(reason=="entrance-level");root.Position=target.Position;corrected+=1;char:SetAttribute(Warp.Attribute,(char:GetAttribute(Warp.Attribute)or 0)+1)end}
local Shared=folder{world=folder{EntranceRegistry=registry,SpatialEnvelopeGrid=Grid},character=folder{CharacterSpatialRoot=Root,CharacterWorldWarp=Warp}}
local game={GetService=function(_,k)return ({Players=Players,CollectionService=CS,TweenService=TS,ReplicatedStorage=folder{Game1Shared=Shared}})[k]end}
local script={Parent=folder{GateProximity=Proximity,EntrancePolicy=Policy,Parent=folder{character=folder{CharacterWorldTransfer=Transfer}}}}
local require=function(t)return t end
local S=(function() SERVICE end)()
S.Start()
assert(model:GetAttribute("Game1EntranceOpen")==false and latest==nil)
local blocker
for _,o in ipairs(created)do if o.Name=="EntranceLevelBarrier"then blocker=o end end
assert(blocker and blocker.CanCollide and blocker.Transparency==1 and leaf.CanCollide and not brace.CanCollide)
high.root.Position=v(0,0,8);tick()
assert(latest and latest.info.duration==2 and model:GetAttribute("Game1EntranceMoving"))
assert(not leaf.CanCollide and not brace.CanCollide and fixed.CanCollide)
advance(.5,false);assert(sliding:GetPivot().X==10)
advance(1,true);tick()
assert(sliding:GetPivot().X==20 and model:GetAttribute("Game1EntranceOpen"))
assert(livePass(high.root)==1 and livePass(low.root)==0)
low.root.Position=v(0,0,-2);tick()
assert(corrected==1 and low.root.Position.Z==8 and livePass(low.root)==0)
-- A legitimate arrival inside bypasses the entry check (different warp revision).
low.Character:SetAttribute(Warp.Attribute,99);low.root.Position=v(0,0,-4);tick()
assert(livePass(low.root)==1)
low.root.Position=v(0,0,.2);tick();assert(livePass(low.root)==1,"full body must clear")
low.root.Position=v(0,0,5);tick();assert(livePass(low.root)==0)
-- Closure never starts over an occupied conservative sweep.
high.root.Position=v(0,0,100);low.root.Position=v(0,0,100);occupied=true;tick()
assert(model:GetAttribute("Game1EntranceOpen"))
occupied=false;tick();assert(model:GetAttribute("Game1EntranceMoving"))
advance(.75,false);assert(sliding:GetPivot().X==15)
local closing=latest;occupied=true;advance(.5,false);assert(closing.cancelled and latest~=closing)
assert(sliding:GetPivot().X==15,"closing step blocked before movement")
advance(1,true);occupied=false;tick();advance(0,true)
assert(sliding:GetPivot().X==0 and leaf.CanCollide and not brace.CanCollide and fixed.CanCollide)
assert(not model:GetAttribute("Game1EntranceOpen") and not model:GetAttribute("Game1EntranceMoving"))
tagged={};removed:Fire();assert(blocker.destroyed and model.ModelStreamingMode=="Default")
return true
`.replace('POLICY',file('src/server/world/EntrancePolicy.luau')).replace('GRID',file('src/shared/world/SpatialEnvelopeGrid.luau')).replace('PROXIMITY',file('src/server/world/GateProximity.luau')).replace('SERVICE',file('src/server/world/EntranceService.luau'));
const vm=await LuauState.createAsync({print:console.log,warn:console.warn});
try{assert.deepEqual(await vm.loadstring(test,'entrance lifecycle doubles',true)(),[true]);console.log('PASS Entrances service under API doubles: clearance, level, physical passes, invalid crossing correction, safe close reversal, authored collision restoration.')}finally{vm.destroy()}
