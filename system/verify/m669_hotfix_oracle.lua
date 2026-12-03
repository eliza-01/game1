-- Test actual pure helpers and the actual targeting module under a small
-- engine double. The Python harness only translates Luau type syntax.
table.freeze = table.freeze or function(t) return t end
table.clear = table.clear or function(t) for k in pairs(t) do t[k]=nil end end
math.clamp = math.clamp or function(x,a,b) return math.max(a,math.min(b,x)) end
local Repeat = assert(loadfile('src/client/combat/AttackRepeatInput.luau'))()
local events = {}
local repeatInput = Repeat.New(function(on) events[#events+1]=on end)
repeatInput.SetAutomatic(true)
repeatInput.SetHeld('mouse',true)
repeatInput.SetAutomatic(false)
assert(not repeatInput.IsAutomatic() and repeatInput.IsActive())
assert(repeatInput.ShouldAttempt(1,false))
repeatInput.SetHeld('mouse',false)
assert(not repeatInput.IsActive())
repeatInput.SetAutomatic(true); repeatInput.Clear(); repeatInput.Clear()
assert(#events==4 and events[1] and not events[2] and events[3] and not events[4])

local art = assert(loadfile('src/client/HudIconArt.luau'))()
local seen={}
for name,paths in pairs(art) do
    -- M672+ carries atlas metadata alongside the vector fallback paths.
    if name ~= "Atlas" and name ~= "DefaultSprites" and name ~= "Bindings" then
    local signature={}
    assert(#paths>0,name)
    for _,path in ipairs(paths) do
        assert(#path>=4 and #path%2==0,name)
        for _,v in ipairs(path) do assert(v>=0 and v<=24,name); signature[#signature+1]=v end
        signature[#signature+1]=';'
    end
    local key=table.concat(signature,',')
    assert(not seen[key],name); seen[key]=true
    end
end
assert(art.Aim and art.Settings and not art.AP)
assert(art.DefaultSprites.Attack=="badge.sword" and art.DefaultSprites.Jump=="badge.run")
assert(not art.LockClosed and not art.Attack and not art.Jump) -- authored atlas owns these since M672

local vmt={}
local function v(x,y,z) return setmetatable({X=x,Y=y or 0,Z=z or 0},vmt) end
vmt.__sub=function(a,b) return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
vmt.__index={Dot=function(a,b) return a.X*b.X+a.Y*b.Y+a.Z*b.Z end}
function typeof(x) return getmetatable(x)==vmt and 'Vector3' or type(x) end
local function signal()
    local s={listeners={}}
    function s:Connect(fn) self.listeners[fn]=true;return {Disconnect=function() self.listeners[fn]=nil end} end
    function s:Fire(x) local copy={};for fn in pairs(self.listeners) do copy[#copy+1]=fn end;for _,fn in ipairs(copy) do fn(x) end end
    return s
end
local world={CurrentCamera={CFrame={Position=v(0,2,0)}},ChildAdded=signal(),ChildRemoved=signal()}
local visits, rays, boneWalks=0,0,0
local function folder(name)
    local f={Name=name,Parent=world,children={},ChildAdded=signal(),ChildRemoved=signal()}
    function f:IsA(kind) return kind=="Folder" end
    function f:GetChildren() visits=visits+1; return self.children end
    world[name]=f
    return f
end
local monsters,npcs=folder('Monsters'),folder('NPCs')
function world:FindFirstChild(name) return self[name] end
function world:Raycast(origin,ray,params)
    rays=rays+1
    if params.FilterDescendantsInstances[2].blocked then return {} end
end
local function actor(parent,x,y,z)
    local m={Parent=parent,attrs={LifeState='Alive',Damageable=true,AttackRadius=7}}
    m.ChildAdded=signal();m.ChildRemoved=signal()
    m.root={Parent=m,Position=v(x,y,z),Size={Magnitude=4},Anchored=false,IsA=function(_,name) return name=='BasePart' end}
    function m.root:GetPropertyChangedSignal(_) return signal() end
    m.bone={Name='neck',TransformedWorldCFrame={Position=v(x,(y or 0)+1,z)},IsA=function(_,name) return name=='Bone' end,IsDescendantOf=function(_,candidate) return candidate==m end}
    function m:IsA(name) return name=='Model' end
    function m:GetAttribute(name) return self.attrs[name] end
    function m:FindFirstChild(name) return name=='RootCollider' and self.root or nil end
    function m:GetDescendants() boneWalks=boneWalks+1; return {self.bone} end
    if parent and parent.children then parent.children[#parent.children+1]=m;parent.ChildAdded:Fire(m) end
    return m
end
local shared={WaitForChild=function(_,name) return name end}
local replicated={WaitForChild=function(_,name) return shared end}
-- GetCombat folder is represented by the same tiny shared proxy.
function shared:WaitForChild(name) if name=='combat' or name=='world' then return self end; return name end
local realRequire=require
local spatial
local node={WaitForChild=function(_,name) if name=="actor" then return node else return name end end}
node.WaitForChild=function(self,name) if name=="actor" then return self else return name end end
node.Parent=node;script={Parent=node}
function require(name)
    if name=='SpatialEnvelopeGrid' then return dofile('src/shared/world/SpatialEnvelopeGrid.luau') end
    if name=='MnpcClientSpatialIndex' then return spatial end
    if name=='AttackConfig'  then return {Range=7,MaxAimDistance=420} end
    if name=='BowRangeGeometry' then return assert(loadfile(arg[2]))() end
    return realRequire(name)
end
game={GetService=function(_,name) if name=='Workspace' then return world else return replicated end end}
RaycastParams={new=function() return {} end}
Enum={RaycastFilterType={Exclude='exclude'}}
spatial=dofile("src/client/actor/MnpcClientSpatialIndex.luau")
local targeting=assert(loadfile(arg[1]))()
local player=actor(world,0)
local a,b,c=actor(monsters,6),actor(monsters,3),actor(npcs,5)
local dead=actor(monsters,1);dead.attrs.LifeState='Dying';dead.attrs.Damageable=false
assert(targeting.Acquire(player,50)==b)
b.attrs.LifeState='Dying'; b.attrs.Damageable=false
assert(targeting.Point(b,b.bone)==nil)
assert(targeting.Acquire(player,50)==a) -- closer NPC is never a candidate
assert(targeting.Point(c,c.bone)==nil)
a.blocked=true
assert(targeting.Acquire(player,50)==nil) -- NPC cannot replace obstructed monster
a.blocked=false
local oldRays,oldBones=rays,boneWalks
assert(targeting.HasAttackTarget(player))
local oldVisits=visits
for i=1,100 do assert(targeting.HasAttackTarget(player)) end
assert(visits==oldVisits and rays==oldRays and boneWalks==oldBones,'positive witness must avoid new scans')
a.attrs.Damageable=false
assert(not targeting.HasAttackTarget(player)) -- NPC alone cannot sustain repeat
assert(targeting.Acquire(player,50)==nil)
assert(targeting.Point(a,a.bone)==nil)
a.attrs.Damageable=true
player.attrs.AttackRadius=2
assert(not targeting.HasAttackTarget(player))
assert(targeting.Acquire(player,50)==a) -- aim radius remains independent of attack radius
player.attrs.EquippedWeaponType='bow';player.attrs.AttackRadius=5
a.root.Position=v(4,4,0)
assert(targeting.HasAttackTarget(player)) -- horizontal bow radius, shared vertical bound
a.root.Position=v(4,6,0)
assert(not targeting.HasAttackTarget(player))
a.root.Position=v(4,0,0)
assert(targeting.HasAttackTarget(player))
a.Parent=npcs;monsters.ChildRemoved:Fire(a);npcs.children[#npcs.children+1]=a;npcs.ChildAdded:Fire(a) -- stale positive witness must be rejected immediately
assert(not targeting.HasAttackTarget(player))
assert(targeting.Point(a,a.bone)==nil)
assert(targeting.Acquire(player,50)==nil)
world.Monsters=nil;monsters.Parent=nil;world.ChildRemoved:Fire(monsters)
assert(not targeting.HasAttackTarget(player))
assert(targeting.Acquire(player,50)==nil)
targeting.ClearAttackWitness()
print('M669 repeat, icon geometry, nearest target, range/witness oracle OK')
