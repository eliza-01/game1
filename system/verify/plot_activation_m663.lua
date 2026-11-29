-- Exercise real ownership, shared plot group lifecycle, and server validation
-- using Instance/event doubles (not a Roblox engine simulation).
local root=assert(arg[1]); table.freeze=function(t)return t end
function table.clear(t) for k in pairs(t) do t[k]=nil end end
local function signal()
    local s={listeners={}}
    function s:Connect(fn)
        local c={active=true};self.listeners[c]=fn
        function c:Disconnect() self.active=false;s.listeners[self]=nil end
        return c
    end
    function s:Fire(...)
        local snapshot={};for c,fn in pairs(self.listeners) do snapshot[c]=fn end
        for c,fn in pairs(snapshot) do if c.active then fn(...) end end
    end
    return s
end
local function instance(name,class,parent)
    local n={Name=name,class=class,children={},signals={},ChildAdded=signal(),ChildRemoved=signal(),AncestryChanged=signal()}
    function n:IsA(c) return self.class==c or (self.class=='Part' and c=='BasePart') or (self.class=='Bone' and c=='Attachment') end
    function n:FindFirstChild(name) for _,child in ipairs(self.children) do if child.Name==name then return child end end end
    function n:GetChildren() return self.children end
    function n:GetPropertyChangedSignal(k) if not self.signals[k] then self.signals[k]=signal() end;return self.signals[k] end
    function n:Change(k,val) self[k]=val;self:GetPropertyChangedSignal(k):Fire() end
    function n:Reparent(p)
        local old=self.Parent
        if old then for i,c in ipairs(old.children) do if c==self then table.remove(old.children,i);break end end end
        self.Parent=p
        if old then old.ChildRemoved:Fire(self) end
        if p then p.children[#p.children+1]=self;p.ChildAdded:Fire(self) end
        local function propagate(x) x.AncestryChanged:Fire();for _,c in ipairs(x.children) do propagate(c) end end
        propagate(self)
    end
    n:Reparent(parent);return n
end
local Workspace=instance('Workspace','Workspace')
local plots=instance('Plots','Folder',Workspace)
local a=instance('01','Folder',plots);local b=instance('02','Folder',plots)
local ha=instance('Houses','Folder',a);local hb=instance('Houses','Folder',b)
local va=instance('plot_01_volume','Part',a);local vb=instance('plot_2_volume','Part',b)
local h1=instance('house','Model',ha);local h2=instance('house','Model',hb)
local plant=instance('plant','Model',a);local outside=instance('outside','Model',Workspace)
local Plot=dofile(root..'/src/shared/world/PlotVolumeContract.luau')
assert(Plot.FolderIndex(a,Workspace)==1 and Plot.FolderIndex(b,Workspace)==2)
assert(Plot.OwnerFolder(h1,Workspace,'real_estate')==a and Plot.OwnerFolder(h2,Workspace,'real_estate')==b)
assert(Plot.OwnerFolder(plant,Workspace,'location_assets')==a)
assert(Plot.OwnerFolder(outside,Workspace,'location_assets')==nil)
assert(Plot.OwnerFolder(plant,Workspace,'real_estate')==nil)
assert(Plot.Volume(a,Workspace)==va and Plot.Volume(b,Workspace)==vb)
local dup=instance('plot_1_volume','Part',a);assert(Plot.Volume(a,Workspace)==nil);dup:Reparent(nil)
local wrong=instance('plot_01_volume','Folder',a);assert(Plot.Volume(a,Workspace)==nil);wrong:Reparent(nil)
assert(Plot.Volume(a,Workspace)==va)
local vec={};local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},vec)end
function vec.__mul(a,b)return v(a.X*b,a.Y*b,a.Z*b)end
vec.__index=function(q,k) if k=='Magnitude' then return math.sqrt(q.X*q.X+q.Y*q.Y+q.Z*q.Z) elseif k=='Unit' then return q*(1/q.Magnitude) end end
typeof=function(q)return getmetatable(q)==vec and 'Vector3' or type(q) end
local function frame(x,y,z)
    return {Position=v(x,y,z),RightVector=v(1,0,0),UpVector=v(0,1,0),LookVector=v(0,0,-1),
        PointToObjectSpace=function(_,q)return v(q.X-x,q.Y-y,q.Z-z)end,
        VectorToObjectSpace=function(_,q)return q end}
end
va.CFrame,va.Size=frame(0,0,0),v(40,20,40)
vb.CFrame,vb.Size=frame(100,0,0),v(40,20,40)
local Geometry=dofile(root..'/src/shared/world/SocketVolumeGeometry.luau')
local Grid=dofile(root..'/src/shared/world/SpatialEnvelopeGrid.luau')
local grid=Grid.new(64)
local data={real_estate={house={groups={},sockets={door={anchor='door',group=Plot.Group,use={},aim={}}}}},location_assets={}}
local Frames={Identity=function(owner)return 'real_estate',owner.Name end,Owner=function(i)return i end,
    Anchors=function(owner)return {door=owner.door}end,Stable=function()return false end,
    World=function(owner,anchor,volume)return owner.useFrame,owner.useSize end}
local modules={PlotVolumeContract=Plot,SocketVolumeRegistry=data,SocketVolumeGeometry=Geometry,SocketVolumeFrames=Frames}
local fake={WaitForChild=function(_,name)return name end}
local oldRequire=require
require=function(key)return assert(modules[key],key)end
script={Parent=fake};game={GetService=function(_,key)if key=='Workspace' then return Workspace end;return {WaitForChild=function()return {WaitForChild=function()return fake end}end}end}
local Bindings=dofile(root..'/src/shared/world/SocketVolumeBindings.luau')
local Groups=dofile(root..'/src/client/world/PlotActivationGroups.luau')
require=oldRequire
local dirty,changed={},{};local removals=0
local groups=Groups.new(Workspace,function(g)dirty[g]=true end,function(g)dirty[g]=nil;grid:Remove(g);removals=removals+1 end,function(owner)changed[owner]=true end)
local function flush()
    for g in pairs(dirty) do
        dirty[g]=nil;local f,s=groups:Frame(g)
        if f then grid:SetBounds(g,Geometry.BoundsXZ(f,s)) else grid:Remove(g) end
    end
end
local ga=groups:Acquire(a,h1);assert(groups:Acquire(a,plant)==ga)
local gb=groups:Acquire(b,h2);assert(gb~=ga);flush();assert(grid.count==2)
assert(grid:Query(0,0)[ga] and not grid:Query(0,0)[gb]);assert(grid:Query(100,0)[gb])
local aFrame=ga.anchor.CFrame
h1.useFrame,h1.useSize=frame(5,0,0),v(4,4,4);h1.door=instance('door','Bone',h1)
h2.useFrame,h2.useSize=frame(105,0,0),v(4,4,4);h2.door=instance('door','Bone',h2)
assert(Bindings.Allows(h1,'door',v(5,0,0),v(5,0,-5),v(0,0,1)))
assert(Bindings.Allows(h2,'door',v(105,0,0),v(105,0,-5),v(0,0,1)))
-- A house can be moved well outside its plot; USE and AIM alone are insufficient.
h1.useFrame=frame(50,0,0);h1.scale=2
assert(not Bindings.Allows(h1,'door',v(50,0,0),v(50,0,-5),v(0,0,1)))
assert(ga.anchor.CFrame==aFrame and ga.anchor.Size==va.Size and next(dirty)==nil)
-- Reparent updates ownership, without changing either plot frame.
h1:Reparent(hb);groups:Release(ga,h1);assert(groups:Acquire(b,h1)==gb);flush()
assert(grid.count==2 and ga.owners[plant] and not ga.owners[h1])
h1.useFrame=frame(105,0,0);assert(Bindings.Allows(h1,'door',v(105,0,0),v(105,0,-5),v(0,0,1)))
-- Missing streamed marker disables the group; replacement recovers exact geometry.
vb:Reparent(nil);flush();assert(grid.count==1 and not gb.anchor)
assert(not Bindings.Allows(h1,'door',v(105,0,0),v(105,0,-5),v(0,0,1)))
local replacement=instance('plot_02_volume','Part',b);replacement.CFrame,replacement.Size=frame(100,0,0),v(40,20,40);flush()
assert(grid.count==2 and gb.anchor==replacement)
assert(Bindings.Allows(h1,'door',v(105,0,0),v(105,0,-5),v(0,0,1)))
replacement:Change('Size',v(2,20,2));flush();assert(not Bindings.Allows(h1,'door',v(105,0,0),v(105,0,-5),v(0,0,1)))
replacement:Change('CFrame',frame(250,0,0));flush();assert(grid:Query(250,0)[gb] and not (grid:Query(100,0) or {})[gb])
local conflicting=instance('plot_2_volume','Part',b);flush();assert(not gb.anchor and grid.count==1);conflicting:Reparent(nil);flush();assert(gb.anchor==replacement)
b:Change('Name','bad');flush();assert(changed[h1] and changed[h2] and not gb.anchor)
b:Change('Name','02');flush();assert(gb.anchor==replacement)
assert(Bindings.PlotFolder(h1)==b)
h1:Reparent(Workspace);assert(Bindings.PlotFolder(h1)==nil)
assert(not Bindings.Allows(h1,'door',v(105,0,0),v(105,0,-5),v(0,0,1)))
groups:Release(gb,h1);assert(grid.count==2);groups:Release(gb,h2);groups:Release(ga,plant)
assert(grid.count==0 and next(groups.byFolder)==nil and next(dirty)==nil and removals==2)
replacement:Change('Size',v(90,90,90));assert(next(dirty)==nil)
print('M663 actual plot ownership / shared groups / server geometry / stream / relocation / cleanup: OK')
