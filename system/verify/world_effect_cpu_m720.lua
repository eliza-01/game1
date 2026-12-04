-- Exercise actual client controllers with deterministic Instance/signal doubles.
-- CFrame math is covered by M365; here count reads, writes and connections.
local deferred, callbacks = false, {}
local function flush()
    while #callbacks>0 do
        local batch=callbacks; callbacks={}
        for _, fn in ipairs(batch) do fn() end
    end
end
local function signal()
    local s={listeners={}}
    function s:Connect(fn)
        local c={active=true}; self.listeners[c]=fn
        function c:Disconnect() self.active=false; s.listeners[self]=nil end
        return c
    end
    function s:Fire(...)
        local copy={}; for c,fn in pairs(self.listeners) do copy[c]=fn end
        local args={...}
        for c,fn in pairs(copy) do
            local call=function() if c.active then fn(table.unpack(args)) end end
            if deferred then callbacks[#callbacks+1]=call else call() end
        end
    end
    return s
end
local function count(t) local n=0; for _ in pairs(t) do n=n+1 end; return n end
local function eq(a,b) assert(a==b,tostring(a)..' ~= '..tostring(b)) end
local function clear(t) for k in pairs(t) do t[k]=nil end end
table.clear=clear; table.freeze=function(x) return x end
math.clamp=function(x,a,b) return math.max(a,math.min(b,x)) end
math.round=function(x) return math.floor(x+0.5) end
math.noise=function() return 0.1 end
local vmt={}
local function vec(x,y,z) return setmetatable({x=x,y=y,z=z,X=x,Y=y,Z=z},vmt) end
vmt.__add=function(a,b) return vec(a.x+b.x,a.y+b.y,a.z+b.z) end
vmt.__sub=function(a,b) local v=vec(a.x-b.x,a.y-b.y,a.z-b.z); v.Magnitude=math.sqrt(v.x^2+v.y^2+v.z^2); return v end
vmt.__mul=function(a,b) return vec(a.x*b,a.y*b,a.z*b) end
vmt.__eq=function(a,b) return a.x==b.x and a.y==b.y and a.z==b.z end
Vector3={new=vec,zero=vec(0,0,0),yAxis=vec(0,1,0)}
local fmt={}
local function frame(r,v) return setmetatable({r=r,Position=v or Vector3.zero,RightVector=vec(1,0,0)},fmt) end
fmt.__index=function(f,k) if k=='Rotation' then return frame(f.r) end; if k=='Inverse' then return function(self) return frame(-self.r) end end end
fmt.__mul=function(a,b) return frame(a.r+b.r,a.Position+b.Position) end
fmt.__eq=function(a,b) return a.r==b.r and a.Position==b.Position end
CFrame={new=function(v) return frame(0,v) end}
local colorMT={__eq=function(a,b) return a.r==b.r and a.g==b.g and a.b==b.b end}
Color3={fromRGB=function(r,g,b) return setmetatable({r=r,g=g,b=b,R=r/255,G=g/255,B=b/255},colorMT) end}
function typeof(v) if getmetatable(v)==vmt then return 'Vector3' elseif getmetatable(v)==colorMT then return 'Color3' else return type(v) end end
Enum={PartType={Ball=1},Material={Neon=1}}
local Node={}
local onAncestry
local mt={__index=function(o,k)
    if k=='TransformedWorldCFrame' then o.reads=o.reads+1; return o.props.pose end
    return Node[k] or o.props[k]
end,__newindex=function(o,k,v)
    if k=='reads' or k=='attrReads' then rawset(o,k,v); return end
    local old=o.props[k]; o.props[k]=v
    o.writes[k]=(o.writes[k] or 0)+1
    if old~=v and o.signals[k] then o.signals[k]:Fire() end
    if k=='Parent' and old~=v then
        if old then old.children[o]=nil; old.ChildRemoved:Fire(o) end
        if v then v.children[o]=true; v.ChildAdded:Fire(o) end
        o.AncestryChanged:Fire(o,v)
        if onAncestry then onAncestry(o,old,v) end
    end
end}
local function node(class,name,parent)
    local o=setmetatable({props={ClassName=class,Name=name,Enabled=true,Anchored=true,CFrame=frame(0),pose=frame(0)},reads=0,attrReads=0,writes={},attrs={},signals={},attrSignals={},children={},ChildAdded=signal(),ChildRemoved=signal(),AncestryChanged=signal(),AttributeChanged=signal(),DescendantAdded=signal(),DescendantRemoving=signal()},mt)
    if parent then o.Parent=parent end; return o
end
function Node:IsA(c) return self.ClassName==c or c=='BasePart' and self.ClassName=='Part' or c=='Attachment' and self.ClassName=='Bone' end
function Node:IsDescendantOf(root) local p=self.Parent; while p do if p==root then return true end; p=p.Parent end; return false end
function Node:GetPropertyChangedSignal(k) if not self.signals[k] then self.signals[k]=signal() end; return self.signals[k] end
function Node:GetAttribute(k) self.attrReads=self.attrReads+1; return self.attrs[k] end
function Node:SetAttribute(k,v) self.attrs[k]=v; if self.attrSignals[k] then self.attrSignals[k]:Fire() end; self.AttributeChanged:Fire(k) end
function Node:GetAttributeChangedSignal(k) if not self.attrSignals[k] then self.attrSignals[k]=signal() end; return self.attrSignals[k] end
function Node:FindFirstChild(name) for c in pairs(self.children) do if c.Name==name then return c end end end
function Node:FindFirstChildWhichIsA(class,recursive) for _,c in ipairs(recursive and self:GetDescendants() or self:GetChildren()) do if c:IsA(class) then return c end end end
function Node:FindFirstChildOfClass(class) for c in pairs(self.children) do if c.ClassName==class then return c end end end
function Node:GetChildren() local list={}; for c in pairs(self.children) do list[#list+1]=c end; return list end
function Node:GetDescendants() local list={}; for c in pairs(self.children) do list[#list+1]=c; for _,d in ipairs(c:GetDescendants()) do list[#list+1]=d end end; return list end
function Node:Destroy() self.Parent=nil; self.props.destroyed=true end
function Node:WaitForChild(name) return name end
Instance={new=function(c) return node(c,c) end}
local workspace=node('Workspace','Workspace')
local heartbeat=signal()
local root=node('Part','RootCollider'); root.Position=Vector3.zero
local character=node('Model','Character'); root.Parent=character
local tags, added, removed, tagReads = {}, signal(), signal(), 0
local collection={}
function collection:GetInstanceAddedSignal() return added end
function collection:GetInstanceRemovedSignal() return removed end
function collection:HasTag(item,tag) return tags[item]==tag end
function collection:AddTag(item,tag)
    assert(not item.props.destroyed)
    if tags[item]==tag then return end
    tags[item]=tag
    if item.Parent then added:Fire(item) end
end
function collection:RemoveTag(item,tag)
    if tags[item]~=tag then return end
    tags[item]=nil
    if item.Parent then removed:Fire(item) end
end
function collection:GetTagged(tag)
    tagReads=tagReads+1
    local result={}
    for item,name in pairs(tags) do if name==tag and item.Parent then result[#result+1]=item end end
    return result
end
onAncestry=function(item,old,parent)
    if tags[item] then
        if old and not parent then removed:Fire(item)
        elseif parent and not old then added:Fire(item) end
    end
end
local services={Workspace=workspace,RunService={Heartbeat=heartbeat},Players={LocalPlayer={Character=character}},CollectionService=collection,ReplicatedStorage={WaitForChild=function(self) return self end}}
game={GetService=function(_,k) return assert(services[k],k) end}
local parent={WaitForChild=function(_,name) return name end}; parent.Parent=parent
script={Parent=parent}; parent.WaitForChild=function(_,name) if name=='dev' then return parent else return name end end
local queue={}; task={defer=function(fn) queue[#queue+1]=fn end}
require=function(name)
    if name=='PerformanceProbe' then return {Wrap=function(_,f) return f end} end
    if name=='WorldEffectDistances' then return {InRange=function(_,d) return d<70 end,SearchRadius=function() return 70 end} end
    if name=='WorldEffectAnchorIndex' then return dofile('src/client/world/WorldEffectAnchorIndex.luau') end
    if name==services.ReplicatedStorage then return dofile('src/shared/world/SpatialEnvelopeGrid.luau') end
    if name=='AppearanceDebugOverrides' then return {Set=function(p,k,v) p[k]=v end,Get=function(p,k) return p[k] end} end
    error(name)
end
local function flame(model,enabled)
    local carrier=node('Part','carrier',model)
    local bone=node('Bone','fire_socket',carrier)
    local anchor=node('Attachment','Game1FireDirectionBlock',bone)
    local p=node('ParticleEmitter','Fire',anchor); p:SetAttribute('Game1BlockFire',true); p.Enabled=enabled
    return p,bone,carrier,anchor
end
local model=node('Model','MapRig',workspace)
local fire,bone,carrier,anchor=flame(model,true)
local off,offbone,offcarrier=flame(model,false)
dofile(arg[1]).Start()
eq(bone.reads,1); eq(offbone.reads,0); eq(count(heartbeat.listeners),0)
for i=1,100 do heartbeat:Fire(1/30) end
eq(bone.reads,1)
bone.props.pose=frame(2); carrier.CFrame=frame(2); carrier.CFrame=frame(3)
eq(count(heartbeat.listeners),1); heartbeat:Fire(1/30)
eq(bone.reads,2); eq(anchor.CFrame.r,-2); eq(count(heartbeat.listeners),0)
-- Repeated invalidations coalesce; hidden sources do not retain pose listeners.
eq(count(offcarrier:GetPropertyChangedSignal('CFrame').listeners),0)
fire.Enabled=false; bone.props.pose=frame(5); carrier.CFrame=frame(5)
eq(count(heartbeat.listeners),0); eq(bone.reads,2)
anchor:SetAttribute('Game1FireOffset',vec(0,1,0)); fire.Enabled=true
eq(bone.reads,3); eq(anchor.CFrame.r,-5); eq(anchor.CFrame.Position.y,1)
anchor:SetAttribute('Game1FireOffset',vec(0,2,0)); heartbeat:Fire(1/30); eq(anchor.CFrame.Position.y,2)
carrier.Anchored=false; heartbeat:Fire(1/30); local reads=bone.reads
bone.props.pose=frame(7); heartbeat:Fire(1/30); eq(bone.reads,reads+1); eq(anchor.CFrame.r,-7)
carrier.Anchored=true; heartbeat:Fire(1/30); eq(count(heartbeat.listeners),0)
local animator=node('AnimationController','Animated',model); eq(count(heartbeat.listeners),1)
animator.Parent=nil; heartbeat:Fire(1/30); eq(count(heartbeat.listeners),0)
workspace.DescendantRemoving:Fire(fire); fire.Parent=nil
eq(count(fire:GetPropertyChangedSignal('Enabled').listeners),0); eq(count(carrier:GetPropertyChangedSignal('CFrame').listeners),0)
fire.Parent=anchor; workspace.DescendantAdded:Fire(fire); eq(count(fire:GetPropertyChangedSignal('Enabled').listeners),1)
fire.Enabled=false; eq(count(heartbeat.listeners),0)
-- Explicit scripted bone rotation while active, independent of carrier CFrame.
fire.Enabled=true; bone.props.pose=frame(9); bone.Transform=frame(9)
heartbeat:Fire(1/30); eq(anchor.CFrame.r,-9); eq(count(heartbeat.listeners),0)
-- Deferred false/true and an intermediate motion signal must still align.
deferred=true; fire.Enabled=false; bone.props.pose=frame(11); carrier.CFrame=frame(11)
fire.Enabled=true; flush(); heartbeat:Fire(1/30); flush()
eq(anchor.CFrame.r,-11); eq(count(heartbeat.listeners),0)
fire.Enabled=false; flush(); deferred=false
local smoke=node('ParticleEmitter','Smoke',anchor); workspace.DescendantAdded:Fire(smoke)
eq(count(smoke:GetPropertyChangedSignal('Enabled').listeners),0)
local legacy=node('Fire','Legacy',bone); legacy.Heat=-5; workspace.DescendantAdded:Fire(legacy)
eq(legacy.Heat,5); eq(legacy.Parent.Name,'Game1FireDirection'); eq(count(heartbeat.listeners),0)
legacy.Enabled=false; workspace.DescendantRemoving:Fire(legacy); legacy.Parent=nil
-- M752: canonical Block Fire directly on a BasePart uses the existing
-- dirty/moving loop, while ordinary native Part Fire remains untouched.
local ground=node('Part','FirePlatform',workspace)
ground.CFrame=frame(3)
local partAnchor=node('Attachment','Game1FireDirectionBlock',ground)
local partFire=node('ParticleEmitter','Game1BlockFire',partAnchor)
partFire:SetAttribute('Game1BlockFire',true)
workspace.DescendantAdded:Fire(partFire)
eq(partAnchor.CFrame.r,-3); eq(count(heartbeat.listeners),0)
ground.CFrame=frame(7); eq(count(heartbeat.listeners),1)
heartbeat:Fire(1/30); eq(partAnchor.CFrame.r,-7); eq(count(heartbeat.listeners),0)
partFire.Enabled=false; ground.CFrame=frame(8)
eq(count(heartbeat.listeners),0); eq(count(ground:GetPropertyChangedSignal('CFrame').listeners),0)
partFire.Enabled=true; eq(partAnchor.CFrame.r,-8)
ground.Anchored=false; eq(count(heartbeat.listeners),1)
ground.CFrame=frame(9); heartbeat:Fire(1/30); eq(partAnchor.CFrame.r,-9)
ground.Anchored=true; heartbeat:Fire(1/30); eq(count(heartbeat.listeners),0)
partFire.Enabled=false; workspace.DescendantRemoving:Fire(partFire); partFire.Parent=nil
local nativePartFire=node('Fire','NativePartFire',ground); nativePartFire.Heat=-5
workspace.DescendantAdded:Fire(nativePartFire)
eq(nativePartFire.Parent,ground); eq(nativePartFire.Heat,-5)
eq(count(nativePartFire:GetPropertyChangedSignal('Enabled').listeners),0)
-- Orbs: source attributes and appearance writes are absent from movement.
local orb=node('Attachment','Orb',bone); orb.WorldPosition=Vector3.zero; orb:SetAttribute('Enabled',true); collection:AddTag(orb,'Game1LightOrb')
dofile(arg[2]).Start(); heartbeat:Fire(1/30)
local folder=assert(workspace:FindFirstChild('Game1LocalBoneOrbs')); local part=assert(folder:FindFirstChild('BoneOrb'))
-- M722: missing legacy flag is OFF; appearance and movement still work.
eq(part:FindFirstChildOfClass('PointLight'),nil)
local posWithoutLight=part.writes.Position
for i=1,10 do heartbeat:Fire(1/30) end
eq(part.writes.Position,posWithoutLight+10)
orb:SetAttribute('Brightness',2.5); eq(part:FindFirstChildOfClass('PointLight'),nil)
orb:SetAttribute('LightEnabled',false); eq(part:FindFirstChildOfClass('PointLight'),nil)
orb:SetAttribute('LightEnabled',true)
local light=assert(part:FindFirstChildOfClass('PointLight')); eq(light.Brightness,2.5)
local r=orb.attrReads; local w=light.writes.Brightness; local size=part.writes.Size; local pos=part.writes.Position
for i=1,10 do heartbeat:Fire(1/30) end
eq(orb.attrReads,r); eq(light.writes.Brightness,w); eq(part.writes.Size,size); eq(part.writes.Position,pos+10)
orb:SetAttribute('Brightness',3); eq(light.Brightness,3); eq(light.writes.Brightness,w+1); eq(part.writes.Size,size)
orb:SetAttribute('LightEnabled',false); eq(light.Parent,nil); eq(part:FindFirstChildOfClass('PointLight'),nil)
eq(part.Parent,folder); orb:SetAttribute('Brightness',4); eq(part:FindFirstChildOfClass('PointLight'),nil)
orb:SetAttribute('LightEnabled',true); local restored=assert(part:FindFirstChildOfClass('PointLight')); assert(restored~=light); eq(restored.Brightness,4)
orb:SetAttribute('LightEnabled',nil); eq(restored.Parent,nil); eq(part:FindFirstChildOfClass('PointLight'),nil)
orb:SetAttribute('Enabled',false); eq(part.Parent,nil); eq(count(orb.AttributeChanged.listeners),0)
orb:SetAttribute('Enabled',true); heartbeat:Fire(1.3); eq(count(orb.AttributeChanged.listeners),1)
part=assert(folder:FindFirstChild('BoneOrb')); eq(part:FindFirstChildOfClass('PointLight'),nil)
orb:SetAttribute('LightEnabled',true); assert(part:FindFirstChildOfClass('PointLight'))
orb.WorldPosition=vec(200,0,0); heartbeat:Fire(1.3); eq(count(orb.AttributeChanged.listeners),0); eq(part.Parent,nil)
orb.WorldPosition=Vector3.zero; heartbeat:Fire(1.3)
part=assert(folder:FindFirstChild('BoneOrb')); assert(part:FindFirstChildOfClass('PointLight'))
orb:SetAttribute('LightEnabled',false); eq(part:FindFirstChildOfClass('PointLight'),nil)
eq(tagReads,1) -- inventory is initial only, not a rescan
print('M720 controller lifecycle/cache: PASS')
if arg[3] then
    local Orb=dofile(arg[3])(collection)
    orb:Destroy(); heartbeat:Fire(1.3); eq(part.Parent,nil)
    local a=Orb.create(bone); a.WorldPosition=Vector3.zero
    eq(a.Parent,bone); eq(a.Archivable,true); eq(a:GetAttribute('Enabled'),true); eq(a:GetAttribute('LightEnabled'),false)
    assert(Orb.registered(a)); eq(Orb.create(bone),a)
    heartbeat:Fire(1.3); part=assert(folder:FindFirstChild('BoneOrb')); eq(part:FindFirstChildOfClass('PointLight'),nil)
    a:SetAttribute('Enabled',false); eq(part.Parent,nil)
    eq(Orb.create(bone),a); heartbeat:Fire(1.3); part=assert(folder:FindFirstChild('BoneOrb'))
    -- Explicit create repairs stripped metadata and tags, without a second marker.
    collection:RemoveTag(a,'Game1LightOrb'); for k in pairs(a.attrs) do a:SetAttribute(k,nil) end
    eq(Orb.create(bone),a); assert(Orb.registered(a)); eq(a:GetAttribute('Enabled'),true)
    eq(a:GetAttribute('Radius'),0.22); eq(a:GetAttribute('LightEnabled'),false)
    a:SetAttribute('Radius',0.61); a:SetAttribute('Color',Color3.fromRGB(20,40,60)); a:SetAttribute('LightEnabled',true)
    local profile=Orb.capture(a); eq(profile.radius,0.61); eq(profile.color[1],20); eq(profile.lightEnabled,true)
    a:Destroy(); eq(Orb.find(bone),nil)
    local b=Orb.apply(bone,profile); b.WorldPosition=Vector3.zero; assert(b~=a); eq(b.Parent,bone)
    eq(b:GetAttribute('Radius'),0.61); eq(b:GetAttribute('Color'),Color3.fromRGB(20,40,60)); eq(b:GetAttribute('LightEnabled'),true)
    heartbeat:Fire(1.3); part=assert(folder:FindFirstChild('BoneOrb')); assert(part:FindFirstChildOfClass('PointLight'))
    -- A partial old preset resets omitted fields and light opt-in, not inherited values.
    eq(Orb.apply(bone,{radius=0.4}),b); eq(b:GetAttribute('Enabled'),true); eq(b:GetAttribute('LightEnabled'),false)
    eq(b:GetAttribute('Radius'),0.4); eq(b:GetAttribute('Color'),Color3.fromRGB(255,224,145)); eq(part:FindFirstChildOfClass('PointLight'),nil)
    -- Duplicate markers cannot produce double orbs; explicit authoring deduplicates.
    local duplicate=node('Attachment','Game1OrbEffect',bone); duplicate.WorldPosition=Vector3.zero; duplicate:SetAttribute('Enabled',true); collection:AddTag(duplicate,'Game1LightOrb')
    heartbeat:Fire(1.3); eq(#folder:GetChildren(),1)
    b=Orb.create(bone); b.WorldPosition=Vector3.zero; eq(#collection:GetTagged('Game1LightOrb'),1)
    heartbeat:Fire(1.3); part=assert(folder:FindFirstChild('BoneOrb')); eq(#folder:GetChildren(),1)
    part:Destroy(); heartbeat:Fire(1.3); assert(folder:FindFirstChild('BoneOrb')~=part)
    part=assert(folder:FindFirstChild('BoneOrb')); Orb.remove(bone); eq(Orb.find(bone),nil); heartbeat:Fire(1.3); eq(part.Parent,nil)
    local c=Orb.create(bone); c.WorldPosition=Vector3.zero; heartbeat:Fire(1.3); part=assert(folder:FindFirstChild('BoneOrb'))
    local disabled=Orb.capture(c); disabled.enabled=false; Orb.apply(bone,disabled); eq(part.Parent,nil)
    Orb.create(bone); heartbeat:Fire(1.3); part=assert(folder:FindFirstChild('BoneOrb'))
    c.WorldPosition=vec(200,0,0); heartbeat:Fire(1.3); eq(part.Parent,nil)
    c.WorldPosition=Vector3.zero; heartbeat:Fire(1.3); part=assert(folder:FindFirstChild('BoneOrb')); eq(part:FindFirstChildOfClass('PointLight'),nil)
    -- Applying a saved profile to another Bone creates independent metadata.
    local secondBone=node('Bone','secondSocket',carrier)
    local second=Orb.apply(secondBone,profile); second.WorldPosition=Vector3.zero
    eq(second.Parent,secondBone); eq(second:GetAttribute('Radius'),0.61); eq(second:GetAttribute('LightEnabled'),true)
    heartbeat:Fire(1.3); eq(#folder:GetChildren(),2)
    Orb.remove(secondBone); heartbeat:Fire(1.3); eq(#folder:GetChildren(),1)
    local other=node('Attachment','Unrelated',bone); Orb.remove(bone); eq(other.Parent,bone)
    print('M723 authoring / runtime lifecycle: PASS')
    if arg[4] then dofile('system/verify/firefly_editor_m723.lua')(dofile(arg[4]),Orb,collection,workspace,bone,node) end
end
