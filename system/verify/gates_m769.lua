-- Actual Gate modules under deterministic Roblox API doubles (M769/M770; not Studio).
local root=arg[1] or '.'
table.freeze=function(t)return t end
math.atan2=math.atan2 or math.atan
local V,F={},{}
local function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
Vector3={new=vec}
V.__add=function(a,b)return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
V.__sub=function(a,b)return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
V.__unm=function(a)return vec(-a.X,-a.Y,-a.Z)end
V.__mul=function(a,b)return vec(a.X*b,a.Y*b,a.Z*b)end
local function frame(p,yaw)return setmetatable({Position=p,yaw=yaw or 0},F)end
local function rotate(v,a)return vec(v.X*math.cos(a)+v.Z*math.sin(a),v.Y,-v.X*math.sin(a)+v.Z*math.cos(a))end
F.__mul=function(a,b)return frame(a.Position+rotate(b.Position,a.yaw),a.yaw+b.yaw)end
F.__index=function(f,k)
    if k=='Rotation' then return frame(vec(0,0,0),f.yaw) end
    if k=='PointToWorldSpace' then return function(self,v)return self.Position+rotate(v,self.yaw)end end
    if k=='PointToObjectSpace' then return function(self,v)return rotate(v-self.Position,-self.yaw)end end
    if k=='ToObjectSpace' then return function(self,v)return frame(self:PointToObjectSpace(v.Position),v.yaw-self.yaw)end end
end
CFrame={new=function(v)return frame(v)end,Angles=function(_,a,_)return frame(vec(0,0,0),a)end}
local function approx(a,b)assert(math.abs(a-b)<1e-7,('%s != %s'):format(a,b))end
local function same(a,b)approx(a.X,b.X);approx(a.Y,b.Y);approx(a.Z,b.Z)end
local function equalFrame(a,b)same(a.Position,b.Position);approx(a.yaw,b.yaw)end
local function signal()
    local s={handlers={}}
    function s:Connect(fn)
        self.handlers[fn]=true
        return {Disconnect=function() self.handlers[fn]=nil end}
    end
    function s:Fire(...)
        local copy={};for fn in pairs(self.handlers)do copy[#copy+1]=fn end
        for _,fn in ipairs(copy)do if self.handlers[fn]then fn(...)end end
    end
    return s
end
local function object(class)
    local o={class=class,attrs={}}
    function o:IsA(k)return self.class==k or ((self.class=='MeshPart' or self.class=='Part' or self.class=='WedgePart' or self.class=='CornerWedgePart') and k=='BasePart')end
    function o:SetAttribute(k,v)self.attrs[k]=v end
    function o:GetAttribute(k)return self.attrs[k]end
    function o:IsDescendantOf(p)local n=self.Parent;while n do if n==p then return true end;n=n.Parent end;return false end
    function o:Destroy()self.Parent=nil;self.destroyed=true end
    return o
end
local function mesh(name,pivot,center,size,yaw)
    local p=object('MeshPart');p.Name=name;p.Size=size;p.CFrame=frame(center,yaw);p.pivot=frame(pivot,yaw)
    p.CanCollide=false;p.CanQuery=false;p.Anchored=true
    function p:GetPivot()return self.pivot end
    function p:PivotTo(f)local offset=self.pivot:ToObjectSpace(self.CFrame);self.pivot=f;self.CFrame=f*offset end
    return p
end
local function model()
    local m=object('Model');m.Name='gates_01';m.ModelStreamingMode='Default';m.DescendantRemoving=signal()
    local parts={
        mesh('door_arc',vec(0,0,0),vec(0,2,0),vec(8,4,0.5),0),
        mesh('door_l',vec(-4,0,0),vec(-2,2,0),vec(4,4,0.2),0),
        mesh('door_r',vec(4,0,0),vec(2,2,0),vec(4,4,0.2),0),
        mesh('door_handle_l',vec(-4,0,0),vec(-0.3,2,0.2),vec(0.3,0.3,0.3),0.2),
        mesh('door_handle_r',vec(4,0,0),vec(0.3,2,0.2),vec(0.3,0.3,0.3),-0.2),
    }
    for _,p in ipairs(parts)do p.Parent=m end
    function m:GetDescendants()return parts end
    function m:GetScale()return 2 end
    function m:FindFirstChild()return nil end
    function m:GetFullName()return self.Name end
    return m,parts
end
local Assembly=dofile(root..'/src/server/world/GatePivotAssembly.luau')
local Proximity=dofile(root..'/src/server/world/GateProximity.luau')
local Grid=dofile(root..'/src/shared/world/SpatialEnvelopeGrid.luau')
typeof=function(v)if getmetatable(v)==V then return 'Vector3' elseif type(v)=='table' and v.class then return 'Instance' end;return type(v)end
local m,parts=model()
local binding=assert(Assembly.Bind(m,false));local left,right=binding.pairs[1],binding.pairs[2]
local initial={};for _,p in ipairs(parts)do initial[p]=p:GetPivot()end
local arc=parts[1]
Assembly.Apply(binding,1,false)
same(left.leaf:GetPivot().Position,initial[left.leaf].Position);approx(left.leaf:GetPivot().yaw,math.pi/2)
approx(right.leaf:GetPivot().yaw,-math.pi/2)
equalFrame(left.leaf:GetPivot():ToObjectSpace(left.handle:GetPivot()),left.handleOffset)
equalFrame(right.leaf:GetPivot():ToObjectSpace(right.handle:GetPivot()),right.handleOffset)
equalFrame(arc:GetPivot(),initial[arc])
for i=1,20 do Assembly.Apply(binding,1,false);Assembly.Apply(binding,0,false) end
for _,p in ipairs(parts)do equalFrame(p:GetPivot(),initial[p])end
local reversed=assert(Assembly.Bind(m,true));Assembly.Apply(reversed,1,true)
approx(left.leaf:GetPivot().yaw,-math.pi/2);approx(right.leaf:GetPivot().yaw,math.pi/2)
Assembly.Apply(reversed,0,true)
-- Exact swept envelope includes all leaf and handle corners at every sample.
for _,reverse in ipairs({false,true})do
    local b=assert(Assembly.Bind(m,reverse));local half=b.sweepSize*0.5
    for step=0,30 do
        Assembly.Apply(b,step/30,reverse)
        for _,p in ipairs({parts[2],parts[3],parts[4],parts[5]})do
            for _,x in ipairs({-1,1})do for _,y in ipairs({-1,1})do for _,z in ipairs({-1,1})do
                local v=b.sweepFrame:PointToObjectSpace(p.CFrame:PointToWorldSpace(vec(x*p.Size.X/2,y*p.Size.Y/2,z*p.Size.Z/2)))
                assert(math.abs(v.X)<=half.X+1e-7 and math.abs(v.Y)<=half.Y+1e-7 and math.abs(v.Z)<=half.Z+1e-7,'sweep clips a corner')
            end end end
        end
    end
    Assembly.Apply(b,0,reverse)
end
parts[#parts+1]=parts[2];assert(Assembly.Bind(m)==nil);parts[#parts]=nil
-- Exact distance to the closed opening, including height and edge positions.
approx(Proximity.DistanceSquared(binding,vec(0,2,0)),0)
approx(Proximity.DistanceSquared(binding,vec(0,2,12.1)),144)
approx(Proximity.DistanceSquared(binding,vec(16,2,0)),144)
approx(Proximity.DistanceSquared(binding,vec(0,16,0)),144)
local grid=Grid.new(32);grid:Set(m,0,0,Proximity.EnvelopeRadius(binding,16))
assert(grid:Query(0,16)[m]);assert(not grid:Query(200,200))
-- Runtime lifecycle with and without the registered M343C arch collision.
-- Three direct generated primitive children, same shape and ownership as
-- the real gates_01 blueprint revision 1 (two posts and a lintel).
local staticParts={}
local function collisionPart(id,center,size,class)
    local p=mesh('__Game1Collision_'..id,center,center,size,0)
    p.class=class or 'Part';p.Parent=m
    p:SetAttribute('Game1LocationCollisionOwned',true)
    p:SetAttribute('Game1LocationCollisionPartId',id)
    p.CanCollide=true;p.CanQuery=true;p.CanTouch=true;p.Anchored=true
    return p
end
if arg[2]=='blueprint' or arg[2]=='mixed' then
    staticParts={
        collisionPart('part_0001',vec(-6.6399,6.6414,0.0170),vec(0.7382,13.3211,2.1507)),
        collisionPart('part_0002',vec(0.0318,12.9124,0.0066),vec(13.3211,0.5881,2.1507)),
        collisionPart('part_0003',vec(6.6602,6.6414,-0.0037),vec(0.7382,13.3211,2.1507)),
    }
    for _,p in ipairs(staticParts)do parts[#parts+1]=p;initial[p]=p:GetPivot()end
    local b=assert(Assembly.Bind(m,false))
    same(b.openingSize,binding.openingSize);equalFrame(b.openingFrame,binding.openingFrame)
    same(b.sweepSize,binding.sweepSize);equalFrame(b.sweepFrame,binding.sweepFrame)
    -- Still reject arbitrary extra geometry and corrupted ownership markers.
    local extra=collisionPart('part_0004',vec(0,0,0),vec(1,1,1))
    parts[#parts+1]=extra
    extra:SetAttribute('Game1LocationCollisionOwned',nil);assert(Assembly.Bind(m)==nil)
    extra:SetAttribute('Game1LocationCollisionOwned',true)
    extra:SetAttribute('Game1LocationCollisionPartId','part_0001');assert(Assembly.Bind(m)==nil)
    extra:SetAttribute('Game1LocationCollisionPartId','part_0004')
    extra.class='MeshPart';assert(Assembly.Bind(m)==nil)
    extra.class='Part';extra.Parent=parts[1];assert(Assembly.Bind(m)==nil)
    extra.Parent=m;extra:SetAttribute('Game1LocationCollisionPartId',nil);assert(Assembly.Bind(m)==nil)
    parts[#parts]=nil
end
local function checkStatic()
    for _,p in ipairs(staticParts)do
        equalFrame(p:GetPivot(),initial[p]);assert(p.CanCollide and p.CanQuery and p.CanTouch and p.Anchored)
    end
end
-- M785: authored collision properties must remain unchanged at every pose.
-- Test both solid Box leaves and intentionally non-solid / query-only parts.
parts[2].CanCollide=true;parts[2].CanQuery=true;parts[2].CanTouch=true;parts[2].CollisionFidelity='Box'
parts[3].CanCollide=arg[2]~='mixed';parts[3].CanQuery=true;parts[3].CanTouch=false;parts[3].CollisionFidelity='Box'
parts[4].CanCollide=false;parts[4].CanQuery=true;parts[4].CanTouch=false
parts[5].CanCollide=false;parts[5].CanQuery=false;parts[5].CanTouch=true
local originalPhysics={}
for _,p in ipairs(parts)do
    originalPhysics[p]={p.CanCollide,p.CanQuery,p.CanTouch,p.CollisionFidelity,p.CollisionGroup}
end
local function checkPhysics()
    for p,v in pairs(originalPhysics)do
        assert(p.CanCollide==v[1] and p.CanQuery==v[2] and p.CanTouch==v[3]
            and p.CollisionFidelity==v[4] and p.CollisionGroup==v[5], 'authored collision changed: '..p.Name)
    end
    checkStatic()
end
-- Two players, hysteresis, interrupted closure and cleanup.
local workspace=object('Workspace');m.Parent=workspace
local occupied=false;local queries=0
function workspace:FindFirstChild()return nil end
function workspace:GetPartBoundsInBox(_,_,params)
    assert(params.MaxParts==1 and params.RespectCanCollide==true and #params.FilterDescendantsInstances>0)
    queries=queries+1;return occupied and {true} or {}
end
local player={Character=object('Model'),position=vec(0,2,100)}
local second={Character=object('Model'),position=vec(0,2,100)}
local playerList={player,second};local players={GetPlayers=function()return playerList end}
local lastTween
Instance={new=function(class)
    assert(class=='NumberValue','unexpected instance: '..class)
    local o=object(class);o.Changed=signal();return o
end}
Enum={RaycastFilterType={Include='include'},EasingStyle={Quad='quad'},EasingDirection={InOut='inout'},
    PlaybackState={Completed='completed'},ModelStreamingMode={Atomic='Atomic'},ProximityPromptStyle={Custom='custom'},KeyCode={F='F'}}
OverlapParams={new=function()return {}end};TweenInfo={new=function(d)return {duration=d}end}
local tweens={Create=function(_,value,info,target)
    local t={value=value,info=info,target=target,Completed=signal()}
    function t:Play()lastTween=self end
    function t:Cancel()self.cancelled=true end
    function t:Destroy()self.destroyed=true end
    return t
end}
local observer;local asset={slug='gates_01'};local current=asset
local environment={Observe=function(fn)observer=fn;fn(m,asset)end,GetDefinition=function()return current end}
local modules={GameOptionsRegistry={assetMechanics={gates_01={openSeconds=1.5,closeSeconds=2.5,reverse=false,openDistance=12,closeDistance=16}}},
    GateProximity=Proximity,SpatialEnvelopeGrid=Grid,CharacterSpatialRoot={Get=function(p)return p.position and {Position=p.position}end},GatePivotAssembly=Assembly,EnvironmentAssetService=environment}
local proxy={};function proxy:WaitForChild(name)if modules[name]then return name end;return proxy end
local services={Players=players,ReplicatedStorage=proxy,TweenService=tweens,Workspace=workspace}
game={GetService=function(_,k)return assert(services[k],k)end};script={Parent=proxy}
require=function(key)return assert(modules[key],key)end
local worker;local workers=0
local function tick()
    assert(worker and coroutine.status(worker)=='suspended')
    local ok,err=coroutine.resume(worker);assert(ok,err)
end
task={defer=function(fn)fn()end,spawn=function(fn)workers=workers+1;worker=coroutine.create(fn);tick()end,wait=function(seconds)approx(seconds,0.2);coroutine.yield()end}
warn=function(...)error(table.concat({...},' '))end
local service=dofile(root..'/src/server/world/GateDoorService.luau');service.Start()
assert(m:GetAttribute('Game1GateOpen')==false and m.ModelStreamingMode=='Atomic');checkPhysics()
local function step(t,f,finish)t.value.Value=f;t.value.Changed:Fire(f);checkPhysics();if finish then t.Completed:Fire('completed')end;checkPhysics()end
assert(lastTween==nil and workers==1)
player.position=vec(0,2,14);tick();assert(lastTween==nil) -- hysteresis alone does not open
player.position=vec(0,25,0);tick();assert(lastTween==nil) -- other floor
player.position=vec(0,2,10);tick();local opening=lastTween;approx(opening.info.duration,1.5)
assert(m:GetAttribute('Game1GateMoving'));checkPhysics()
tick();assert(lastTween==opening);step(opening,0.5,false);approx(parts[2]:GetPivot().yaw,math.pi/4);step(opening,1,true)
assert(m:GetAttribute('Game1GateOpen') and opening.destroyed);checkPhysics()
player.position=vec(0,2,100);second.position=vec(0,2,15);tick();assert(lastTween==opening) -- last player holds
second.position=nil;occupied=true;tick();assert(lastTween==opening and queries==1)
occupied=false;tick();local closing=lastTween;approx(closing.info.duration,2.5)
step(closing,0.4,false);player.position=vec(0,2,15);tick()
local reopening=lastTween;assert(reopening~=closing and closing.destroyed and reopening.target.Value==1)
approx(reopening.info.duration,0.9);step(reopening,1,true)
player.position=vec(0,2,100);tick();closing=lastTween;occupied=true;step(closing,0,true)
reopening=lastTween;assert(reopening~=closing and reopening.target.Value==1);step(reopening,1,true)
occupied=false;tick();closing=lastTween
player.position=vec(0,2,15);step(closing,0,true) -- re-entry between scheduler ticks
reopening=lastTween;assert(reopening~=closing and reopening.target.Value==1);step(reopening,1,true)
player.position=vec(0,2,100);tick();closing=lastTween;step(closing,0,true)
assert(not m:GetAttribute('Game1GateOpen') and not m:GetAttribute('Game1GateMoving'));checkPhysics()
for _,p in ipairs(parts)do equalFrame(p:GetPivot(),initial[p])end
player.position=vec(0,2,10);tick();opening=lastTween;current=nil;observer(m,nil)
assert(opening.destroyed and m.ModelStreamingMode=='Default');checkPhysics()
tick();assert(coroutine.status(worker)=='dead');checkPhysics()
current=asset;observer(m,asset);assert(workers==2);current=nil;observer(m,nil);tick()
checkPhysics()
print('Gate assembly, proximity, hysteresis and server lifecycle PASS · '..(arg[2] or 'legacy'))
