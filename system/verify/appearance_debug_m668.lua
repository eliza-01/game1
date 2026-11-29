-- Actual production session/layer/identity, engine-free Roblox doubles.
-- Run with Lua 5.3 or texlua. Only Luau compound assignments are translated.
local function signal()
    local handlers={}
    local s={}
    function s:Connect(fn) handlers[fn]=true;return {Disconnect=function() handlers[fn]=nil end} end
    function s:Fire(...) local a={};for fn in pairs(handlers) do a[#a+1]=fn end;for _,fn in ipairs(a) do if handlers[fn] then fn(...) end end end
    function s:Count() local n=0;for _ in pairs(handlers) do n=n+1 end;return n end
    return s
end
local queue={}
local function flush() while #queue>0 do table.remove(queue,1)() end end
local world
local methods={}
local mt={}
function mt.__index(o,k) return methods[k] or o._props[k] end
local function descendants(o,out) for _,child in ipairs(o._children) do out[#out+1]=child;descendants(child,out) end end
function methods:GetDescendants() local out={};descendants(self,out);return out end
function methods:IsDescendantOf(parent) local p=self.Parent;while p do if p==parent then return true end;p=p.Parent end;return false end
function methods:IsA(class) return self.ClassName==class or (class=='BasePart' and (self.ClassName=='MeshPart' or self.ClassName=='Part' or self.ClassName=='Terrain')) or (class=='Decal' and self.ClassName=='Texture') end
function methods:GetAttribute(name) return self._attrs[name] end
function methods:GetFullName() return self.Parent and (self.Parent:GetFullName()..'.'..self.Name) or self.Name end
function methods:GetPropertyChangedSignal(property) self._signals[property]=self._signals[property] or signal();return self._signals[property] end
function methods:FindFirstChildOfClass(class) for _,child in ipairs(self._children) do if child.ClassName==class then return child end end end
local function remove(list,value) for i,v in ipairs(list) do if v==value then table.remove(list,i);return end end end
function mt.__newindex(o,k,v)
    local old=o._props[k];if old==v then return end
    if k=='Parent' then
        local nodes={o};descendants(o,nodes)
        local before=world and o:IsDescendantOf(world)
        local after=world and v and (v==world or v:IsDescendantOf(world))
        if before and not after then for _,n in ipairs(nodes) do world.DescendantRemoving:Fire(n) end end
        if old then remove(old._children,o) end
        o._props[k]=v
        if v then v._children[#v._children+1]=o;v.ChildAdded:Fire(o) end
        if after and not before then for _,n in ipairs(nodes) do world.DescendantAdded:Fire(n) end end
        for _,n in ipairs(nodes) do n.AncestryChanged:Fire(n,n.Parent) end
    else
        o._props[k]=v
    end
    if o._signals[k] then o._signals[k]:Fire() end
end
local function make(name,class,parent,attrs)
    local obj=setmetatable({_props={Name=name,ClassName=class,Color='brown',Material='Wood',MaterialVariant='grain',TextureContent='atlas',TextureId='legacyAtlas',VertexColor='red',Transparency=0,LocalTransparencyModifier=0,CurrentPhysicalProperties='woodPhysics',ChildAdded=signal(),Destroying=signal(),AncestryChanged=signal(),DescendantAdded=signal(),DescendantRemoving=signal()},_attrs=attrs or {},_children={},_signals={}},mt)
    if parent then obj.Parent=parent end
    return obj
end
function methods:Destroy() self.Destroying:Fire();for _,c in ipairs(self:GetDescendants()) do c.Destroying:Fire() end;self.Parent=nil;self.Destroyed=true end
function methods:Clone() local copy=make(self.Name,self.ClassName,nil,self._attrs);for k,v in pairs(self._props) do if type(v)~='table' and k~='Parent' then copy[k]=v end end;return copy end
world=make('Workspace','Workspace')
local env=setmetatable({Color3={new=function() return 'white' end},Vector3={new=function() return 'whiteVector' end},Enum={Material={Plastic='Plastic'}},Content={none='none'},task={defer=function(fn)queue[#queue+1]=fn end},game={GetService=function(_,n)assert(n=='Workspace');return world end},script={Parent={WaitForChild=function(_,n)return n end}},warn=function(msg) error(msg) end},{__index=_G})
table.freeze=table.freeze or function(t)return t end
table.clear=table.clear or function(t)for k in pairs(t)do t[k]=nil end end
local modules={}
local function loadModule(name)
    local f=assert(io.open('src/client/dev/'..name..'.luau'));local src=f:read('*a');f:close()
    src=src:gsub('([%w_.]+)%s*%+=%s*(%d+)','%1=%1+%2')
    modules[name]=assert(load(src,name,'t',env))()
    return modules[name]
end
env.require=function(name)return assert(modules[name],name)end
local Identity=loadModule('AppearanceDebugIdentity')
local Layer=loadModule('AppearanceDebugOverrides')
local Session=loadModule('AppearanceDebugSession')
local function mesh(name,parent) return make(name,'MeshPart',parent) end
local a=make('same','Model',world,{Game1DecoAssetSlug='tree',Game1DecoInstanceId='1'})
local b=make('same','Model',world,{Game1DecoAssetSlug='tree',Game1DecoInstanceId='2'})
local x=mesh('trunk',a);local y=mesh('trunk',b)
local sa=make('original','SurfaceAppearance',x)
local decal=make('image','Decal',x)
local hidden=make('collider','Part',a);hidden.Transparency=1
local legacy=make('mesh','SpecialMesh',y)
local folder=make('Visuals','Folder',world)
local lod=mesh('visual',nil);Identity.Mark(lod,'Location / tree',Identity.LocationKey('1'),'same');lod.Parent=folder
local session=Session.new();assert(world.DescendantAdded:Count()==0)
session:Start();flush()
assert(x.Color=='white' and x.Material=='Plastic' and x.MaterialVariant=='' and x.TextureContent=='none' and x.CustomPhysicalProperties=='woodPhysics')
assert(sa.Parent==nil and Layer.Surface(x)==sa and decal.LocalTransparencyModifier==1 and legacy.TextureId=='' and legacy.VertexColor=='whiteVector')
assert(hidden.Color=='brown' and hidden.Material=='Wood');hidden.Transparency=0;flush();assert(hidden.Color=='white')
assert(Layer.Get(x,'Material')=='Wood' and Layer.Get(x,'TextureContent')=='atlas')
-- External changes and source-aware writers survive restoration.
x.Color='newColor';assert(x.Color=='white' and Layer.Get(x,'Color')=='newColor')
Layer.Set(x,'Material','Slate');assert(x.Material=='Plastic' and Layer.Get(x,'Material')=='Slate')
local face=x:Clone();Layer.RestoreClone(x,face);assert(face.Color=='newColor' and face.Material=='Slate' and face.TextureContent=='atlas' and face:FindFirstChildOfClass('SurfaceAppearance'))
local rows,count=session:Rows();assert(#rows==1 and #rows[1].models==2 and count==6)
session:RestoreModel(Identity.LocationKey('1'));flush()
assert(x.Color=='newColor' and x.Material=='Slate' and x.CustomPhysicalProperties==nil and x.TextureContent=='atlas' and sa.Parent==x and lod.Color=='brown' and hidden.Color=='brown' and decal.LocalTransparencyModifier==0)
assert(y.Color=='white')
local future=mesh('new LOD',nil);Identity.Mark(future,'Location / tree',Identity.LocationKey('1'),'same');future.Parent=folder;flush();assert(future.Color=='brown')
-- Stream-in for another placement remains white until group restored.
local c=make('third','Model',world,{Game1DecoAssetSlug='tree',Game1DecoInstanceId='3'});local z=mesh('leaf',c);flush();assert(z.Color=='white')
local replacementSurface=make('new','SurfaceAppearance',y);flush();assert(replacementSurface.Parent==nil)
z.Parent=nil;flush();assert(z.Color=='brown' and not session.records[z]);z.Parent=c;flush();assert(z.Color=='white')
session:RestoreGroup('Location / tree');flush();assert(y.Color=='brown' and replacementSurface.Parent==y and legacy.TextureId=='legacyAtlas' and z.Color=='brown')
local late=mesh('late',b);flush();assert(late.Color=='brown')
-- A different group is still suppressed. Destroying a mesh releases its detached atlas.
local other=mesh('other',world);local atlas=make('atlas','SurfaceAppearance',other);flush();assert(other.Color=='white' and atlas.Parent==nil)
other:Destroy();flush();assert(atlas.Destroyed and not session.records[other])
session:Stop();flush();assert(world.DescendantAdded:Count()==0 and world.DescendantRemoving:Count()==0 and next(session.records)==nil and next(session.waiting)==nil)
local untouched=mesh('after',world);flush();assert(untouched.Color=='brown')
session:Start();flush();assert(x.Color=='white' and y.Color=='white' and untouched.Color=='white');session:Stop();flush();assert(x.Color=='newColor' and sa.Parent==x and y.Color=='brown' and untouched.Color=='brown' and session.errors==0)
print('M668 actual appearance session: white, exact source restore, group/model, LOD, live writes, stream, destruction, OFF cleanup PASS')
