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
math.noise=function() return 0.1 end
local vmt={}
local function vec(x,y,z) return setmetatable({x=x,y=y,z=z},vmt) end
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
Color3={fromRGB=function(r,g,b) return setmetatable({r=r,g=g,b=b},colorMT) end}
function typeof(v) if getmetatable(v)==vmt then return 'Vector3' elseif getmetatable(v)==colorMT then return 'Color3' else return type(v) end end
Enum={PartType={Ball=1},Material={Neon=1}}
local Node={}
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
function Node:FindFirstChildOfClass(class) for c in pairs(self.children) do if c.ClassName==class then return c end end end
function Node:GetDescendants() local list={}; for c in pairs(self.children) do list[#list+1]=c; for _,d in ipairs(c:GetDescendants()) do list[#list+1]=d end end; return list end
function Node:Destroy() self.Parent=nil; self.props.destroyed=true end
function Node:WaitForChild(name) return name end
Instance={new=function(c) return node(c,c) end}
local workspace=node('Workspace','Workspace')
local heartbeat=signal()
local root=node('Part','RootCollider'); root.Position=Vector3.zero
local character=node('Model','Character'); root.Parent=character
local tagged={}
local services={Workspace=workspace,RunService={Heartbeat=heartbeat},Players={LocalPlayer={Character=character}},CollectionService={GetTagged=function() return tagged end}}
game={GetService=function(_,k) return assert(services[k],k) end}
local parent={WaitForChild=function(_,name) return name end}; parent.Parent=parent
script={Parent=parent}; parent.WaitForChild=function(_,name) if name=='dev' then return parent else return name end end
local queue={}; task={defer=function(fn) queue[#queue+1]=fn end}
require=function(name)
    if name=='PerformanceProbe' then return {Wrap=function(_,f) return f end} end
    if name=='WorldEffectDistances' then return {InRange=function(_,d) return d<70 end} end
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
-- Orbs: source attributes and appearance writes are absent from movement.
local orb=node('Attachment','Orb',bone); orb.WorldPosition=Vector3.zero; orb:SetAttribute('Enabled',true); tagged={orb}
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
print('M720 controller lifecycle/cache: PASS')
