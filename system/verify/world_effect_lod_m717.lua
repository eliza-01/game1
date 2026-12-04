-- Exercise the production event owner against a small Instance/signal model.
-- Not a claim about Roblox engine replication or deferred signal timing.
local Paths=dofile('src/client/world/LodPathBindings.luau')
local originalRequire=require
script={Parent={WaitForChild=function(_,name) return name end}}
require=function(name) assert(name=='LodPathBindings'); return Paths end
local Effects = dofile('src/client/world/LocationCompositeEffects.luau')
require=originalRequire
table.freeze = table.freeze or function(x) return x end
local Policy = dofile('src/shared/world/WorldEffectDistancePolicy.luau')
local handle=assert(io.open('src/client/world/WorldEffectDistances.luau','r'))
local code=handle:read('*a');handle:close()
code=code:gsub('local Shared = game:GetService[^\n]*','')
code=code:gsub('local Policy = require[^\n]*','')
code=code:gsub('profile = if data and Policy.Valid%(data.light%) then data.light else Policy.Defaults','profile = data and Policy.Valid(data.light) and data.light or Policy.Defaults')
code=code:gsub('band = if data then data.hysteresis else 10','band = data and data.hysteresis or 10')
local Distances=assert(load(code,'WorldEffectDistances','t',setmetatable({Policy=Policy},{__index=_G})))()
require=function(name) assert(name=='WorldEffectDistances'); return Distances end
local WorldEffects=dofile('src/client/world/WorldEffectLod.luau')
require=originalRequire
local Capture = dofile('src/client/world/LodDiagnostics.luau')
local connections, deferred, pending = 0, false, {}
local function flush()
    while #pending > 0 do
        local batch = pending; pending = {}
        for _, fn in ipairs(batch) do fn() end
    end
end
local function signal()
    local s = {listeners={}}
    function s:Connect(fn)
        local c = {active=true}
        self.listeners[c] = fn; connections = connections+1
        function c:Disconnect()
            if not self.active then return end
            self.active=false; s.listeners[self]=nil; connections=connections-1
        end
        return c
    end
    function s:Fire(...)
        local args = {...}
        local copy = {}; for c, fn in pairs(self.listeners) do copy[c]=fn end
        for c, fn in pairs(copy) do
            local call = function() if c.active then fn(table.unpack(args)) end end
            if deferred then pending[#pending+1]=call else call() end
        end
    end
    return s
end
local Node = {}
local mt = {__index=function(o,k) if k=='Enabled' then return o.enabled end return Node[k] end,
    __newindex=function(o,k,v)
        if k=='Enabled' then
            if o.enabled~=v then o.enabled=v; o.enabledChanged:Fire() end
        else rawset(o,k,v) end
    end}
local function node(class,name,enabled)
    return setmetatable({class=class,Name=name,enabled=enabled,children={},
        ChildAdded=signal(),ChildRemoved=signal(),DescendantAdded=signal(),DescendantRemoving=signal(),enabledChanged=signal(),attrs={},attributeSignals={}},mt)
end
function Node:IsA(class) return self.class==class or (class=='Light' and (self.class=='PointLight' or self.class=='SpotLight' or self.class=='SurfaceLight')) or (class=='BasePart' and self.class=='Part') end
function Node:FindFirstAncestor(name) local p=self.Parent; while p do if p.Name==name then return p end; p=p.Parent end end
function Node:Clear() self.cleared=(self.cleared or 0)+1 end
local vmt={}
local function vector(x,y,z) return setmetatable({X=x,Y=y or 0,Z=z or 0},vmt) end
vmt.__sub=function(a,b) return {Magnitude=math.sqrt((a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2)} end
vmt.__mul=function(a,b) return vector(a.X*b,a.Y*b,a.Z*b) end
Vector3={new=vector,FromNormalId=function(face) return face end}
math.clamp=math.clamp or function(v,lo,hi) return math.max(lo,math.min(hi,v)) end
local function frameAt(x,y,z)
    return {PointToObjectSpace=function(_,v) return vector(v.X-x,v.Y-y,v.Z-z) end,
        PointToWorldSpace=function(_,v) return vector(v.X+x,v.Y+y,v.Z+z) end}
end
function Node:IsDescendantOf(parent)
    local p=self.Parent
    while p do if p==parent then return true end; p=p.Parent end
    return false
end
function Node:FindFirstChild(name)
    for _, child in ipairs(self.children) do if child.Name==name then return child end end
end
function Node:GetDescendants()
    local result={}
    for _, child in ipairs(self.children) do
        result[#result+1]=child
        for _, sub in ipairs(child:GetDescendants()) do result[#result+1]=sub end
    end
    return result
end
function Node:GetAttribute(key) return self.attrs[key] end
function Node:GetAttributeChangedSignal(key)
    if not self.attributeSignals[key] then self.attributeSignals[key]=signal() end
    return self.attributeSignals[key]
end
function Node:SetAttribute(key,value)
    if self.attrs[key]==value then return end
    self.attrs[key]=value
    if self.attributeSignals[key] then self.attributeSignals[key]:Fire() end
end
function Node:GetPropertyChangedSignal(property) assert(property=='Enabled'); return self.enabledChanged end
local function subtree(child)
    local list={child}; for _, sub in ipairs(child:GetDescendants()) do list[#list+1]=sub end; return list
end
local function add(parent, child)
    assert(not child.Parent); child.Parent=parent; parent.children[#parent.children+1]=child
    parent.ChildAdded:Fire(child)
    local p=parent; local list=subtree(child)
    while p do for _, obj in ipairs(list) do p.DescendantAdded:Fire(obj) end; p=p.Parent end
    return child
end
local function remove(child)
    local parent=assert(child.Parent); local p=parent; local list=subtree(child)
    while p do for _, obj in ipairs(list) do p.DescendantRemoving:Fire(obj) end; p=p.Parent end
    for i,v in ipairs(parent.children) do if v==child then table.remove(parent.children,i); break end end
    child.Parent=nil; parent.ChildRemoved:Fire(child)
end

assert(Policy.Valid(Policy.Defaults))
assert(not Policy.Valid({light=80,fire=100,sway=70,firefly=-1}))
assert(not Policy.Valid({light=80,fire=100,sway=70,firefly=70,extra=1}))
assert(not Policy.InRange(0,0,10,nil))
assert(Policy.InRange(89,80,10,true) and not Policy.InRange(91,80,10,true))
assert(not Policy.InRange(71,80,10,false) and Policy.InRange(70,80,10,false))
local function scenario(useDeferred)
    deferred=useDeferred
    local workspace=node('Workspace','Workspace')
    local root=add(workspace,node('Model','Lantern1'))
    local part=add(root,node('Part','proxy')); part.Position=vector(0)
    local light=add(part,node('PointLight','light',true))
    local spot=add(part,node('SpotLight','spot',true))
    local bone=add(part,node('Bone','socket')); bone.TransformedWorldCFrame={Position=vector(0)}
    local boneSurface=add(bone,node('SurfaceLight','boneSurface',true))
    local off=add(part,node('SpotLight','off',false))
    local separate=add(workspace,node('Part','standalone')); separate.Position=vector(0)
    separate.Size=vector(2,2,2); separate.CFrame=frameAt(0,0,0)
    local surface=add(separate,node('SurfaceLight','surface',true)); surface.Face=vector(0,-1,0)
    local fire=add(part,node('ParticleEmitter','block',true)); fire:SetAttribute('Game1BlockFire',true)
    fire:SetAttribute('Game1GameplayFireEnabled',true)
    local oldFire=add(part,node('Fire','legacy',true))
    local smoke=add(part,node('Smoke','smoke',true))
    local pool=add(workspace,node('Folder','_Game1LocalHitEffects'))
    local flash=add(pool,node('SpotLight','transient',true))
    local actor=add(workspace,node('Model','Monster')); actor:SetAttribute('Game1MnpcKind','Monster')
    local actorLight=add(actor,node('PointLight','actorlight',true))
    local world=WorldEffects.new(workspace)
    local record={modelPath={'Lantern1'},actual='FULL',part=part}
    local composite=Effects.new(workspace,{record},nil,nil,world); flush()
    world:Observe(vector(0)); flush(); assert(light.Enabled and spot.Enabled and boneSurface.Enabled and fire.Enabled and smoke.Enabled and surface.Enabled and not off.Enabled)
    world:Observe(vector(95)); flush(); assert(not light.Enabled and not spot.Enabled and not boneSurface.Enabled and not surface.Enabled and fire.Enabled and oldFire.Enabled and smoke.Enabled)
    world:Observe(vector(120)); flush(); assert(not fire.Enabled and not oldFire.Enabled and fire.cleared==1)
    -- Authoritative gameplay changes while already locally masked must win on return.
    fire:SetAttribute('Game1GameplayFireEnabled',false); fire.Enabled=false; flush()
    world:Observe(vector(0)); flush(); assert(light.Enabled and not fire.Enabled and oldFire.Enabled and not off.Enabled)
    record.actual='UNLOADED'; record.part=nil; composite:ActualChanged(record); flush()
    assert(not light.Enabled and not spot.Enabled and not boneSurface.Enabled and not oldFire.Enabled and not smoke.Enabled and surface.Enabled)
    fire:SetAttribute('Game1GameplayFireEnabled',true); fire.Enabled=true; flush(); assert(not fire.Enabled)
    record.actual='FULL'; record.part=part; composite:ActualChanged(record); flush(); assert(light.Enabled and spot.Enabled and boneSurface.Enabled and fire.Enabled and oldFire.Enabled and smoke.Enabled)
    world:Observe(vector(150)); flush(); assert(not surface.Enabled and flash.Enabled and actorLight.Enabled)
    local newLight=add(separate,node('PointLight','late',true)); flush(); assert(not newLight.Enabled)
    world:Observe(vector(0)); flush(); assert(newLight.Enabled and surface.Enabled)
    Distances.Configure({light={light=0,fire=100,sway=70,firefly=70},hysteresis=10}); world:Observe(vector(0)); flush(); assert(not light.Enabled and not surface.Enabled and fire.Enabled)
    Distances.Configure(nil)
    -- Long surface face should be visible at its edge, even 150 studs from center.
    separate.Size=vector(300,2,2); world:Observe(vector(149,-1,0)); flush(); assert(surface.Enabled and not newLight.Enabled)
    world:Observe(vector(250,-1,0)); flush(); assert(not surface.Enabled)
    world:Observe(vector(149,-1,0)); flush(); assert(surface.Enabled)
    -- Each Extra effect range is independent and still respects authored,
    -- gameplay and composite gates, including the default off profile.
    newLight:SetAttribute('Game1ExtraRangeHide',900)
    oldFire:SetAttribute('Game1ExtraRangeHide',600)
    world:Observe(vector(500));flush();assert(newLight.Enabled and oldFire.Enabled and not light.Enabled and not fire.Enabled)
    world:Observe(vector(700));flush();assert(newLight.Enabled and not oldFire.Enabled)
    Distances.Configure({light={light=0,fire=100,sway=70,firefly=70},hysteresis=10})
    world:Observe(vector(0));flush();assert(not newLight.Enabled)
    Distances.Configure(nil)
    world:Observe(vector(920));flush();assert(not newLight.Enabled)
    newLight:SetAttribute('Game1ExtraRangeHide',nil);oldFire:SetAttribute('Game1ExtraRangeHide',nil)
    world:Observe(vector(150));flush();assert(not newLight.Enabled and not oldFire.Enabled)
    -- Gameplay-owned directional light remains off after returning to its socket.
    spot:SetAttribute('Game1GameplayFireEnabled',false); spot.Enabled=false; flush()
    world:Observe(vector(0)); flush(); assert(not spot.Enabled and boneSurface.Enabled)
    spot:SetAttribute('Game1GameplayFireEnabled',true); spot.Enabled=true; flush(); assert(spot.Enabled)
    composite:Destroy(); world:Destroy(); flush()
    assert(light.Enabled and surface.Enabled and fire.Enabled and newLight.Enabled and not off.Enabled and smoke.Enabled)
    assert(connections==0,connections)
end
scenario(false); scenario(true)
print('M717 effect distance / geometry / gameplay ownership: OK')
