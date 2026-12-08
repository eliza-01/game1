-- Actual Flora index and controller (typed syntax lowered by the Python test).
-- Roblox signals, vectors, CFrames and the already-existing pool are doubles.
table.freeze = table.freeze or function(t) return t end
math.clamp = math.clamp or function(v,a,b) return math.max(a, math.min(v,b)) end
local vec = {}
Vector3 = {new=function(x,y,z) return setmetatable({X=x,Y=y,Z=z},vec) end}
vec.__index=function(v,k)
    if k=='Magnitude' then return math.sqrt(v.X^2+v.Y^2+v.Z^2) end
    if k=='Unit' then return v*(1/v.Magnitude) end
    return vec[k]
end
vec.__add=function(a,b) return Vector3.new(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
vec.__sub=function(a,b) return Vector3.new(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
vec.__mul=function(a,b) return Vector3.new(a.X*b,a.Y*b,a.Z*b) end
Vector3.zero=Vector3.new(0,0,0); Vector3.xAxis=Vector3.new(1,0,0)
local cf={};cf.__index=cf
CFrame={new=function(v) return setmetatable({Position=v,RightVector=Vector3.xAxis,UpVector=Vector3.new(0,1,0),LookVector=Vector3.new(0,0,-1)},cf) end,
    Angles=function() return {} end}
cf.__mul=function(a,b) return a end
function cf:PointToObjectSpace(v) return v-self.Position end
function cf:PointToWorldSpace(v) return v+self.Position end
local function signal()
    local handlers={}
    return {Connect=function(_,fn) handlers[fn]=true;return {Disconnect=function() handlers[fn]=nil end} end,
        Fire=function(_,...) for fn in pairs(handlers) do fn(...) end end,
        Count=function() local n=0; for _ in pairs(handlers) do n=n+1 end;return n end}
end
local function obj(name,class,parent)
    local o={Name=name,ClassName=class,Parent=parent,attrs={},children={},AttributeChanged=signal()}
    function o:IsA(k) return self.ClassName==k or (k=='BasePart' and self.ClassName=='MeshPart') end
    function o:IsDescendantOf(p) local n=self.Parent;while n do if n==p then return true end;n=n.Parent end;return false end
    function o:FindFirstChild(n) return self.children[n] end
    function o:GetAttribute(n) return self.attrs[n] end
    function o:GetDescendants() local out={};for _,child in pairs(self.children) do out[#out+1]=child;for _,c in ipairs(child:GetDescendants())do out[#out+1]=c end end;return out end
    if parent then parent.children[name]=o end
    return o
end
Random={new=function()return {NextNumber=function(_,a,b)if a==nil then return .5 end;return (a+b)/2 end}end}
warn=function(...) error(table.concat({...},' ')) end
local function scenario(tree, master, leaves, wind, bend)
    local world=obj('Workspace','Workspace');world.DescendantAdded=signal();world.DescendantRemoving=signal()
    local function plant(slug,x,y,attr)
        local m=obj(slug,'Model',world);m.attrs[attr or 'Game1DecoAssetSlug']=slug
        local part=obj(slug,'MeshPart',m);part.CFrame=CFrame.new(Vector3.new(x,y,0));part.Size=Vector3.new(4,2,4)
        local carrier=obj('rig_carrier','MeshPart',m);carrier.CFrame=CFrame.new(Vector3.new(40,0,0));carrier.Size=Vector3.new(2,2,2)
        return m,part
    end
    local grass, visual=plant('grass_02',0,1,'LandscapeAssetSlug')
    local treeModel=plant('tree_01',10,1)
    local character=obj('character','Model',world);local root=obj('RootCollider','MeshPart',character)
    root.Position=Vector3.new(-2,1,0);root.Size=Vector3.new(2,2,2)
    local hb=signal();local clock=0;os.clock=function()return clock end
    local shared={WaitForChild=function(self,n)if n=='world' then return self end;return n end}
    local rs={WaitForChild=function()return shared end,FindFirstChild=function()return nil end}
    local services={Workspace=world,Players={LocalPlayer={Character=character}},RunService={Heartbeat=hb,IsStudio=function()return true end},ReplicatedStorage=rs}
    game={GetService=function(_,n)return services[n]end}
    script={Parent={WaitForChild=function(_,n)return n end,Parent={WaitForChild=function(_,n)return n end}}}
    local cfg={enabled=tree,leafAssetSlug='leaf_01',leavesPerBurst=3,spawnRadiusStuds=0,cooldownSeconds=1.5,maxActiveLeaves=8}
    local modules={GameOptionsRegistry={flora=cfg,assetMechanics={grass_02={enabled=master,leafBurstEnabled=leaves,windEnabled=wind,contactEnabled=bend}}},
        LocationAssetRegistry={assets={grass_02={category='grass',status='PUBLISHED'},tree_01={category='tree',status='PUBLISHED'}}},
        LocationRuntimeManifestContract={MarkerName='marker'},MeshPhysicsCore={IsLocationCarrier=function(p)return p.Name=='rig_carrier'end,IsCollider=function()return false end},
        PerformanceProbe={Wrap=function(_,f)return f end}}
    require=function(n)return assert(modules[n],n)end
    local queue={};task={spawn=function(f)f()end,defer=function(f)queue[#queue+1]=f end}
    local function flush()local q=queue;queue={};for _,fn in ipairs(q)do fn()end end
    local acquired, released, started, parts = 0,0,0,{}
    modules.FloraLeafPool={Start=function(slug,cap)assert(slug=='leaf_01' and cap==8);started=started+1;return true end,
        Acquire=function()if acquired-released>=8 then return nil end;acquired=acquired+1;local part={Size=Vector3.new(1,1,1)};parts[#parts+1]=part;return part end,
        Release=function()released=released+1 end}
    local index=dofile(arg[1]);modules.FloraContactIndex=index
    local ctrl=dofile(arg[2]);ctrl.Start();ctrl.Start()
    local grassOn=master and leaves
    if not tree and not grassOn then assert(started==0 and hb.Count()==0);return end
    assert(started==1 and hb.Count()==1)
    assert((index.Find(Vector3.new(0,0,0),.1,true)~=nil)==grassOn,'grass kind')
    assert(index.Find(Vector3.new(0,0,0),.1)==nil,'trees never select grass')
    assert(index.Find(Vector3.new(10,1,0),.1)~=nil,'tree kind')
    assert(index.Find(Vector3.new(10,1,0),.1,true)==nil,'grass never selects trees')
    assert(index.Find(Vector3.new(40,0,0),.1,true)==nil,'carrier excluded')
    local function tick(x,y)root.Position=Vector3.new(x,y,0);clock=clock+.13;hb:Fire(.13);flush()end
    tick(-2,1);tick(-2,1);assert(acquired==0,'stationary/spawn')
    tick(-2,1.3);assert(acquired==0,'pure vertical grass movement')
    tick(-1,1);assert(acquired==(grassOn and 3 or 0),'grass contact regardless of bend/wind')
    if grassOn then assert(parts[1].CFrame.Position.Y<1.6,'leaf starts close to ground') end
    tick(0,1);assert(acquired==(grassOn and 3 or 0),'shared cooldown')
    for _=1,20 do tick(0,1)end
    assert(released==acquired,'return to shared pool')
    local before=acquired;tick(10,1);assert(acquired==before+(tree and 3 or 0),'tree enable independent')
    -- Unload only geometry (model may remain), then restore it.
    world.DescendantRemoving:Fire(visual);grass.children[visual.Name]=nil;visual.Parent=nil;flush()
    assert(index.Find(Vector3.new(0,0,0),.1,true)==nil,'stream out clears grass bounds')
    visual.Parent=grass;grass.children[visual.Name]=visual;world.DescendantAdded:Fire(visual);flush()
    assert((index.Find(Vector3.new(0,0,0),.1,true)~=nil)==grassOn,'stream in restores grass bounds')
end
scenario(true,true,true,false,false)
scenario(true,true,false,true,true)
scenario(false,true,true,false,false)
scenario(false,true,true,true,true)
scenario(false,false,true,true,true)
scenario(false,true,false,true,true)
scenario(true,false,true,true,true)
print('M788 shared index and leaf controller: 7 toggle scenarios PASS')
