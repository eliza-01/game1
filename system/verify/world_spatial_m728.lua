-- Real grid, anchor registry and windmill visual controller with small Instance doubles.
local function eq(a,b) assert(a==b,debug.traceback(tostring(a)..' ~= '..tostring(b),2)) end
local function signal()
    local s={callbacks={}}
    function s:Connect(fn)
        local c={}; self.callbacks[c]=fn
        function c:Disconnect() s.callbacks[self]=nil end
        return c
    end
    function s:Fire(...)
        local copy={}; for c,f in pairs(self.callbacks) do copy[c]=f end
        for c,f in pairs(copy) do if self.callbacks[c] then f(...) end end
    end
    return s
end
local function count(t) local n=0; for _ in pairs(t) do n=n+1 end; return n end
table.freeze=function(t) return t end
typeof=type
table.clear=function(t) for k in pairs(t) do t[k]=nil end end
math.clamp=function(x,a,b) return math.max(a,math.min(b,x)) end
local vmt={}
local function pos(x,y,z) return setmetatable({X=x,Y=y,Z=z,Magnitude=math.sqrt(x*x+y*y+z*z)},vmt) end
vmt.__sub=function(a,b) return pos(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
local fmt={}
local function frame(x,y,z,r) return setmetatable({Position=pos(x,y,z),angle=r or 0},fmt) end
fmt.__mul=function(a,b) return frame(a.Position.X+b.Position.X,a.Position.Y+b.Position.Y,a.Position.Z+b.Position.Z,a.angle+b.angle) end
fmt.__index=function(f,k) if k=='Inverse' then return function(self) return frame(-self.Position.X,-self.Position.Y,-self.Position.Z,-self.angle) end end end
CFrame={Angles=function(_,y,z) return frame(0,0,0,y+z) end,identity=frame(0,0,0)}
local Node={}
local mt={__index=function(o,k) return Node[k] or o.values[k] end,__newindex=function(o,k,v)
    local old=o.values[k]; o.values[k]=v; o.writes[k]=(o.writes[k] or 0)+1
    if old~=v and o.signals[k] then o.signals[k]:Fire() end
end}
local function node(class,name,parent,x,z)
    local n=setmetatable({values={ClassName=class,Name=name,Parent=parent,Anchored=true,CFrame=frame(x or 0,0,z or 0)},writes={},attrs={},signals={},attrSignals={},children={},DescendantAdded=signal(),DescendantRemoving=signal(),ChildAdded=signal(),ChildRemoved=signal(),AncestryChanged=signal()},mt)
    if parent then parent.children[n]=true end
    return n
end
function Node:IsA(k) return self.ClassName==k or (k=='BasePart' and (self.ClassName=='Part' or self.ClassName=='MeshPart')) or (k=='Attachment' and self.ClassName=='Bone') end
function Node:IsDescendantOf(root) local p=self.Parent; while p do if p==root then return true end; p=p.Parent end; return false end
function Node:GetPropertyChangedSignal(k) if not self.signals[k] then self.signals[k]=signal() end; return self.signals[k] end
function Node:GetAttributeChangedSignal(k) if not self.attrSignals[k] then self.attrSignals[k]=signal() end; return self.attrSignals[k] end
function Node:GetAttribute(k) return self.attrs[k] end
function Node:SetAttribute(k,v) self.attrs[k]=v; if self.attrSignals[k] then self.attrSignals[k]:Fire() end end
function Node:GetChildren() local list={}; for c in pairs(self.children) do list[#list+1]=c end; return list end
function Node:GetDescendants() local list={}; for c in pairs(self.children) do list[#list+1]=c; for _,d in ipairs(c:GetDescendants()) do list[#list+1]=d end end; return list end
function Node:FindFirstChildOfClass(k) for c in pairs(self.children) do if c.ClassName==k then return c end end end
function Node:FindFirstChildWhichIsA(k,recursive) for _,c in ipairs(recursive and self:GetDescendants() or self:GetChildren()) do if c:IsA(k) then return c end end end
function Node:GetPivot() return self.PrimaryPart and self.PrimaryPart.CFrame or self.CFrame end
local workspace=node('Workspace','Workspace')
local now=0
function Node:GetServerTimeNow() return now end
workspace.CurrentCamera={CFrame=frame(0,0,0)}
local render=signal()
local scans={}; local deferred={}
task={defer=function(fn) deferred[#deferred+1]=fn end,spawn=function(fn) local co=coroutine.create(fn); scans[#scans+1]=co; assert(coroutine.resume(co)) end,wait=function() coroutine.yield() end}
local function flush() local batch=deferred; deferred={}; for _,fn in ipairs(batch) do fn() end end
local shared={WaitForChild=function(_,name) return name end}; local world={WaitForChild=function(_,name) return name end}
local storage={WaitForChild=function() return shared end}
function shared:WaitForChild(name) if name=='world' then return world end; return name end
local parent={WaitForChild=function(_,name) return name end}; parent.Parent=parent
script={Parent=parent}
game={GetService=function(_,k) return assert(({Workspace=workspace,ReplicatedStorage=storage,RunService={RenderStepped=render}})[k],k) end}
local Grid=dofile('src/shared/world/SpatialEnvelopeGrid.luau')
local modules={SpatialEnvelopeGrid=Grid,PerformanceProbe={Wrap=function(_,f) return f end},GameOptionsRegistry={rotations={windmill_02={enabled=true,secondsPerRevolution=3}}},GameOptions={WorldSocketsEnabled=function() return true end}}
require=function(name) return assert(modules[name],name) end
modules.WorldEffectAnchorIndex=dofile('src/client/world/WorldEffectAnchorIndex.luau')
local Policy=dofile('src/shared/world/WorldEffectDistancePolicy.luau')
modules.WorldEffectDistances={SearchRadius=function() return 360 end,InRange=function(_,distance,previous) return Policy.InRange(distance,350,10,previous) end}
-- Actual point index: 1000 stationary sources read once, local queries do
-- not reread any poses. Move/remove/stream/animated anchors stay correct.
local reads=0
local index=modules.WorldEffectAnchorIndex.new(function(m) reads=reads+1; return m:GetPivot().Position end)
local models={}
for i=1,1000 do local m=node('Model','Effect'..i,workspace,i*100,0); m.PrimaryPart=node('Part','carrier',m,i*100,0); models[i]=m; index:Track(m) end
local found=index:Query(pos(0,0,0),70); eq(reads,1000); assert(not found[models[1000]])
for i=1,50 do index:Query(pos(i,0,0),70) end
eq(reads,1000)
local m=models[1000]; m.PrimaryPart.CFrame=frame(0,0,0)
found=index:Query(pos(0,0,0),70); assert(found[m]); eq(reads,1001)
index:Remove(m); assert(not index:Query(pos(0,0,0),70)[m]); eq(count(m.PrimaryPart:GetPropertyChangedSignal('CFrame').callbacks),0)
local carrier=models[999].PrimaryPart; carrier.Anchored=false
index:Query(pos(0,0,0),70); local before=reads
carrier.values.CFrame=frame(0,0,0) -- physics update without property signal
assert(index:Query(pos(0,0,0),70)[models[999]]); eq(reads,before+1)
carrier.Anchored=true; index:Query(pos(0,0,0),70); before=reads; index:Query(pos(0,0,0),70); eq(reads,before)
-- Exact candidate parity for random point queries, including negative cells.
math.randomseed(728)
local grid=Grid.new(64); local locations={}
for i=1,1000 do local x,z=math.random(-1000,1000),math.random(-1000,1000); locations[i]={x,z}; grid:Set(i,x,z,0) end
for _=1,300 do local x,z,r=math.random(-1000,1000),math.random(-1000,1000),math.random(1,500); local bucket=grid:QueryRadius(x,z,r); for i,p in ipairs(locations) do if (p[1]-x)^2+(p[2]-z)^2<=r*r then assert(bucket[i],i) end end end
-- Windmill production controller; Rotor and Door are syntax-adapted real modules.
modules.WindmillRotorVisual=dofile(arg[1]); modules.WindmillDoorVisual=dofile(arg[2]);
local function mill(x)
    local m=node('Model','Windmill',workspace,x,0); m:SetAttribute('Game1DecoAssetSlug','windmill_02')
    local blades=node('MeshPart','blades',m,x,0); local fabric=node('MeshPart','fabric',m,x,0); local hinge=node('Bone','windmill_door_socket',fabric)
    return m,blades,fabric,hinge
end
local near,b,f,h=mill(0); local far,fb,ff,fh=mill(1000)
dofile('src/client/world/WindmillVisualController.luau').Start()
eq(#scans,1); eq(count(render.callbacks),1)
local function tick(dt) now=now+dt; render:Fire(dt) end
local function scan() assert(coroutine.resume(scans[1])); flush() end
local closed=h.writes.Transform; local farClosed=fh.writes.Transform; local initial=b.writes.CFrame or 0; local farInitial=fb.writes.CFrame or 0
for _=1,60 do tick(1/60) end
assert(b.writes.CFrame-initial>=29 and b.writes.CFrame-initial<=30); eq(fb.writes.CFrame or 0,farInitial); eq(h.writes.Transform,closed); eq(fh.writes.Transform,farClosed)
near:SetAttribute('Game1WindmillDoorChangedAt',now); near:SetAttribute('Game1WindmillDoorOpen',true)
for _=1,40 do tick(1/60) end
assert(math.abs(h.Transform.angle-math.pi/2)<1e-8); local settled=h.writes.Transform
for _=1,60 do tick(1/60) end; eq(h.writes.Transform,settled)
-- Far door immediately settles once; no repeated writes. Leaving all
-- windmills disconnects the visual loop; re-entry uses current server phase.
far:SetAttribute('Game1WindmillDoorChangedAt',now); far:SetAttribute('Game1WindmillDoorOpen',true)
assert(math.abs(fh.Transform.angle-math.pi/2)<1e-8)
workspace.CurrentCamera.CFrame=frame(500,0,0); scan(); eq(count(render.callbacks),0)
workspace.CurrentCamera.CFrame=frame(1000,0,0); scan(); eq(count(render.callbacks),1); assert((fb.writes.CFrame or 0)>farInitial)
-- Stable door has no further writes; remove streamed model and stop.
local endWrites=fh.writes.Transform; for _=1,60 do tick(1/60) end; eq(fh.writes.Transform,endWrites)
far.Parent=nil; far.AncestryChanged:Fire(); eq(count(render.callbacks),0)
print('M728: 1000 static anchors, dynamic invalidation, 300 randomized queries, rotor 30Hz, stable doors, LOD re-entry and stream removal OK')
