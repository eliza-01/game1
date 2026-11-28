-- Execute production modules verbatim (Lua-compatible subset of Luau).
local root=assert(arg[1])
local Grid=dofile(root..'/src/shared/world/SpatialEnvelopeGrid.luau')
local g=Grid.new(64)
math.randomseed(659)
local points={}
for i=1,1800 do
    local x,z,r=math.random(-4000,4000),math.random(-4000,4000),math.random(1,80)
    points[i]={x=x,z=z,r=r};g:Set(i,x,z,r)
end
for n=1,700 do
    local x,z=math.random(-4000,4000),math.random(-4000,4000)
    local bucket=g:Query(x,z) or {}
    for i,p in pairs(points) do
        if math.abs(x-p.x)<=p.r and math.abs(z-p.z)<=p.r then assert(bucket[i], 'false negative') end
    end
    if n%7==0 then
        local i=math.random(1,1800);local p=points[i]
        if p then g:Remove(i);points[i]=nil end
    end
end
for i in pairs(points) do g:Remove(i) end
assert(g.count==0 and next(g.columns)==nil and next(g.entries)==nil)
g:Set('edge',-64,0,0);assert(g:Query(-64,0).edge);assert(not g:Query(-64.001,0))
g:Set('edge',64,0,0);assert(not g:Query(-64,0));assert(g:Query(64,0).edge)
assert(g:Set('edge',65,0,0)==false)

local function signal()
    local s={listeners={}}
    function s:Connect(fn)
        local connection={}
        self.listeners[connection]=fn
        function connection:Disconnect() s.listeners[self]=nil end
        return connection
    end
    function s:Fire(...)
        local copy={};for k,v in pairs(self.listeners) do copy[k]=v end
        for k,v in pairs(copy) do if self.listeners[k] then v(...) end end
    end
    return s
end
local Vec={}
local function v(x,y,z) return setmetatable({X=x,Y=y,Z=z},Vec) end
function Vec.__sub(a,b) return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
function Vec:Dot(b) return self.X*b.X+self.Y*b.Y+self.Z*b.Z end
Vec.__index=function(a,k) if k=='Magnitude' then return math.sqrt(a:Dot(a)) end;return Vec[k] end
local function frame(x,y,z) return {Position=v(x,y,z)} end
local function instance(class,name,parent)
    local obj={class=class,Name=name,Parent=parent,attrs={},props={},attributes={},AncestryChanged=signal(),children={}}
    if parent then parent.children[#parent.children+1]=obj end
    function obj:IsA(c) return c==self.class or (c=='Attachment' and self.class=='Bone') or (c=='BasePart' and self.class=='Part') end
    function obj:IsDescendantOf(ancestor)
        local p=self.Parent
        while p do if p==ancestor then return true end;p=p.Parent end
        return false
    end
    function obj:GetAttribute(k) return self.attrs[k] end
    function obj:GetAttributeChangedSignal(k) self.attributes[k]=self.attributes[k] or signal();return self.attributes[k] end
    function obj:GetPropertyChangedSignal(k) self.props[k]=self.props[k] or signal();return self.props[k] end
    return obj
end
local world=instance('Workspace','Workspace')
world.DescendantAdded=signal();world.DescendantRemoving=signal();world.scans=0
function world:GetDescendants()
    self.scans=self.scans+1
    local result={};local function collect(p) for _,c in ipairs(p.children) do if c.Parent==p then result[#result+1]=c;collect(c) end end end
    collect(self);return result
end
local function createSocket(x,name,owner)
    local model=owner or instance('Model','house',world);model.attrs.Game1RealEstateSlug='house'
    local part=instance('Part','carrier',model);part.CFrame=frame(x,0,0)
    local s=instance('Attachment',name or 'door',part);s.CFrame=frame(0,0,0);s.WorldCFrame=frame(x,0,0)
    return s,part,model
end
local function prompt(s,alt)
    local p=instance('ProximityPrompt',alt and 'Game1HouseInteractionAlternate' or 'Game1HouseInteraction',s)
    p.attrs.Game1HouseSocketName='door';return p
end
local s,part,model=createSocket(10);local a,b=prompt(s),prompt(s,true)
local fire=createSocket(12,'fireplace_01_socket',model);fire.attrs.Game1FireplaceFuelState='empty';prompt(fire)
local stray=createSocket(9,'fire_socket') -- not a registered server source
local remote={}
for i=1,1000 do local r=createSocket(1000+i*100);prompt(r);remote[i]=r end
local missing=createSocket(-80);local late=prompt(missing);late.attrs.Game1HouseSocketName=nil
local hingePart=instance('Part','mill',instance('Model','windmill',world));hingePart.CFrame=frame(200,0,0)
local hinge=instance('Bone','windmill_door_socket',hingePart);hinge.CFrame=frame(0,0,0);hinge.Transform=frame(0,0,0);hinge.TransformedWorldCFrame=frame(200,0,0)
local handle=instance('Bone','windmill_door_handle_socket',hinge);handle.CFrame=frame(20,0,0);handle.Transform=frame(0,0,0);handle.TransformedWorldCFrame=frame(220,0,0);prompt(handle)
local door=instance('Model','DoorAssembly',instance('Model','house2',world));door.attrs.Game1DoorPivotMode='rigid_model'
function door:GetPivot() return frame(500,0,0) end
local ds,dp=createSocket(520,'door',door);prompt(ds)
local nodes={}
function nodes:WaitForChild(n) return setmetatable({name=n},{__index=self}) end
local house={MaxDebugRadius=30,Definitions={{interact=true,radius=8}}}
local env=setmetatable({script={Parent={Parent=nodes}},game={GetService=function(_,n) if n=='Workspace' then return world else return nodes end end},table=setmetatable({clear=function(t)for k in pairs(t)do t[k]=nil end end,clone=function(t)local r={};for k,val in pairs(t)do r[k]=val end;return r end,freeze=function(t)return t end},{__index=table})},{__index=_G})
env.require=function(n) if n.name=='SpatialEnvelopeGrid' then return Grid elseif n.name=='HouseSocketContract' then return house elseif n.name=='CampfireSocketContract' then return {Fire={radius=8}} elseif n.name=='GameOptionsRegistry' then return {} elseif n.name=='PerformanceProbe' then return {Wrap=function(_,fn)return fn end} end;error(n.name) end
local registry=assert(loadfile(root..'/src/client/world/SocketSpatialRegistry.luau','t',env))()
local removed=0
registry.Start(function(p) if p.attrs.Game1HouseSocketName then return {interact=true,radius=8} end end,function()removed=removed+1 end)
registry.Start(function()error('duplicate startup')end,function()end)
local function contains(rows,socket) for _,r in ipairs(rows) do if r.socket==socket then return r end end end
local rows=registry.Query(v(0,0,0),'interaction');assert(#rows==2 and contains(rows,s) and contains(rows,fire))
assert(contains(rows,s).prompts[a] and contains(rows,s).prompts[b])
assert(registry.Stats().interactionGroups==1 and registry.Stats().registeredSockets==1004)
assert(#registry.Query(v(0,0,0),'fireplace')==1)
stray.attrs.Game1FireplaceFuelState='empty';stray:GetAttributeChangedSignal('Game1FireplaceFuelState'):Fire()
assert(#registry.Query(v(0,0,0),'fireplace')==2)
stray.attrs.Game1FireplaceFuelState=nil;stray:GetAttributeChangedSignal('Game1FireplaceFuelState'):Fire()
assert(#registry.Query(v(0,0,0),'fireplace')==1)
local before=registry.Stats();for i=1,100 do assert(#registry.Query(v(0,0,0),'interaction')==2) end
local after=registry.Stats();assert(after.reindexes==before.reindexes and after.checkedEnvelopes-before.checkedEnvelopes==200,'distant records must not be checked');assert(world.scans==1)
assert(#registry.Query(v(0,100,0),'interaction')==0,'height must be exact in broadphase')
-- Debug reach at boundary and negative coordinates.
assert(contains(registry.Query(v(-20,0,0),'interaction'),s))
late.attrs.Game1HouseSocketName='door';late:GetAttributeChangedSignal('Game1HouseSocketName'):Fire();assert(contains(registry.Query(v(-80,0,0),'interaction'),missing))
-- Anchored carrier transform invalidation and relocation across buckets.
s.WorldCFrame=frame(-250,0,0);part.CFrame=frame(-250,0,0);part:GetPropertyChangedSignal('CFrame'):Fire()
assert(not contains(registry.Query(v(0,0,0),'interaction'),s));assert(contains(registry.Query(v(-250,0,0),'interaction'),s))
-- Rotating hinge: far edge stays in conservative sweep; live frame changes without reindex.
local h=contains(registry.Query(v(150,0,0),'interaction'),handle);assert(h)
local pre=registry.Stats().reindexes;handle.TransformedWorldCFrame=frame(180,0,0);hinge:GetPropertyChangedSignal('Transform'):Fire()
assert(registry.Frame(contains(registry.Query(v(150,0,0),'interaction'),handle)).Position.X==180)
assert(registry.Stats().reindexes==pre)
local d=contains(registry.Query(v(450,0,0),'interaction'),ds);assert(d)
ds.WorldCFrame=frame(480,0,0)
assert(registry.Frame(contains(registry.Query(v(450,0,0),'interaction'),ds)).Position.X==480)
-- Remove one action, then the parent before the other child removal signal.
world.DescendantRemoving:Fire(a);a.Parent=nil;assert(contains(registry.Query(v(-250,0,0),'interaction'),s).prompts[b]);assert(removed==1)
world.DescendantRemoving:Fire(s);s.Parent=nil;world.DescendantRemoving:Fire(b);b.Parent=nil
assert(not contains(registry.Query(v(-250,0,0),'interaction'),s));assert(removed==2)
assert(next(part:GetPropertyChangedSignal('CFrame').listeners)==nil,'carrier connection leak')
-- Stream-in with the same attachment and replacement prompt.
s.Parent=part;world.DescendantAdded:Fire(s);local replacement=prompt(s);world.DescendantAdded:Fire(replacement)
assert(contains(registry.Query(v(-250,0,0),'interaction'),s).prompts[replacement]);assert(world.scans==1)
assert(#registry.Query(nil,'interaction')==0 and registry.Stats().interactionCandidates==0)
print('M659 grid randomized broadphase; actual registry lifecycle, local cost, late attributes, 3D boundary, moving hinge, stream-out/in: OK')
