-- Actual modules under minimal deterministic Roblox doubles (no native GPU).
table.freeze=table.freeze or function(t)return t end
local vec={}
vec.__index=function(v,k) if k=='Magnitude' then return math.sqrt(v.X*v.X+v.Y*v.Y+v.Z*v.Z) end return vec[k] end
Vector3={new=function(x,y,z)return setmetatable({X=x,Y=y,Z=z},vec)end}
vec.__sub=function(a,b)return Vector3.new(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
local cf={};cf.__index=cf
local function frame(x,y,z,yaw,angle,axis)
    return setmetatable({Position=Vector3.new(x or 0,y or 0,z or 0),yaw=yaw or 0,angle=angle or 0,axis=axis},cf)
end
cf.__mul=function(a,b)return frame(a.Position.X+b.Position.X,a.Position.Y+b.Position.Y,a.Position.Z+b.Position.Z,a.yaw+b.yaw,b.angle,b.axis)end
function cf:VectorToObjectSpace(v)
    local c,s=math.cos(self.yaw),math.sin(self.yaw)
    return Vector3.new(c*v.X-s*v.Z,v.Y,s*v.X+c*v.Z)
end
CFrame={fromAxisAngle=function(axis,angle)return frame(0,0,0,0,angle,axis)end}
local function signal()
    local listeners={};return {Connect=function(_,fn)local token={fn=fn};listeners[token]=true;return {Disconnect=function()listeners[token]=nil end}end,
    Fire=function(_,...)local list={};for t in pairs(listeners)do list[#list+1]=t end;for _,t in ipairs(list)do if listeners[t]then t.fn(...)end end end}
end
local function obj(name,class,parent)
    local o={Name=name,ClassName=class,Parent=parent,children={},attrs={},attrSignals={},DescendantAdded=signal(),DescendantRemoving=signal(),AncestryChanged=signal()}
    function o:IsA(k)return self.ClassName==k or (k=='BasePart' and self.ClassName=='MeshPart')end
    function o:FindFirstChild(n)return self.children[n]end
    function o:GetAttribute(n)return self.attrs[n]end
    function o:GetAttributeChangedSignal(n)self.attrSignals[n]=self.attrSignals[n]or signal();return self.attrSignals[n]end
    function o:IsDescendantOf(p)local node=self.Parent;while node do if node==p then return true end;node=node.Parent end;return false end
    if parent then parent.children[name]=o end;return o
end
local world=obj('Workspace','Workspace');local models={};local time=0
world.CurrentCamera={CFrame=frame(0,0,0)}
function world:GetServerTimeNow()return time end
function world:GetDescendants()return models end
local function island(x,partial)
    local m=obj('grass_02__'..x,'Model',world);m.attrs.Game1DecoAssetSlug='grass_02';m.pivot=frame(x,0,0)
    function m:GetPivot()return self.pivot end
    local carrier=obj('rig_carrier','MeshPart',m);local root=obj('root','Bone',carrier);root.Transform=frame()
    local visual=obj('grass_02','MeshPart',m);visual.LocalTransparencyModifier=0
    for i=1,(partial and 11 or 12)do local b=obj(string.format('grass_bend_%02d',i),'Bone',root);b.Transform=frame();b.WorldCFrame=frame(x,0,0,math.pi/2)end
    models[#models+1]=m;return m,root
end
local Pose=dofile('src/client/world/GrassBendPose.luau')
local settings={enabled=true,windEnabled=true,contactEnabled=true,windDegrees=8,windPeriod=2.5,windDirection=0,windWavelength=18,
    contactRadius=3.5,contactDegrees=35,recoverySeconds=.45,nearDistance=35,farDistance=80,maxBones=24}
local a,ar=island(1);local b,br=island(6);local c,cr=island(10);local d,dr=island(2,true)
assert(Pose.Bind(d)==nil,'partial rig must not bind')
local state=assert(Pose.Bind(a));local base=state.bones[1].base;local rootBase=ar.Transform
settings.windEnabled=false
Pose.Update(state,settings,1,.2,Vector3.new(0,0,0),1,0,true)
local t=state.bones[1].bone.Transform
assert(t.angle>0 and math.abs(t.axis.X-1)<1e-8,'world axis must be converted to authored frame')
assert(ar.Transform==rootBase,'root must not move')
local oldAngle=t.angle
Pose.Update(state,settings,1.5,.45,nil,1,0,true)
assert(state.bones[1].bone.Transform.angle<oldAngle,'release must decay')
Pose.Reset(state);assert(state.bones[1].bone.Transform==base)
local wx=Pose.Wind(0,0,0,1,0,8,2.5,18);local wx2=Pose.Wind(0,4.5,0,1,0,8,2.5,18)
assert(wx~=wx2,'spatial phase')
assert(Pose.Contact(1,0,8,3.5,35,1,0)==0,'vertical cutoff')
settings.windEnabled=true;settings.contactEnabled=false
local character=obj('character','Model',world);local foot=obj('RootCollider','MeshPart',character);foot.Position=Vector3.new(0,1,0);foot.Size=Vector3.new(2,2,2)
local heartbeat=signal();local input={TouchEnabled=false,KeyboardEnabled=true};local quality='High'
local tracked={};local Index={new=function()return {Track=function(_,m)tracked[m]=true end,Remove=function(_,m)tracked[m]=nil end,Query=function()return tracked end}end}
local fake={Workspace=world,Players={LocalPlayer={Character=character}},RunService={Heartbeat=heartbeat},UserInputService=input}
local container={WaitForChild=function(_,n)return n end};local shared={WaitForChild=function(_,n)return n end}
fake.ReplicatedStorage={WaitForChild=function()return shared end}
local parent={WaitForChild=function(_,n)return n end,Parent={WaitForChild=function(_,n)if n=='localization'then return container end;return n end}}
script={Parent=parent};game={GetService=function(_,n)return fake[n]end}
local modules={GameOptionsRegistry={assetMechanics={grass_02=settings}},GraphicsState={Vfx=function()return quality end},PerformanceProbe={Wrap=function(_,f)return f end},WorldEffectAnchorIndex=Index,GrassBendPose=Pose}
require=function(n)return assert(modules[n],n)end
local queue={};task={defer=function(fn,...)queue[#queue+1]={fn=fn,args={...}}end}
local function flush()local q=queue;queue={};for _,x in ipairs(q)do x.fn(table.unpack(x.args))end end
local ctrl=dofile('src/client/world/GrassController.luau');ctrl.Start();ctrl.Start()
local function tick(dt)time=time+dt;heartbeat:Fire(dt);flush()end
local function moving(root)return root.children.grass_bend_01.Transform.angle~=0 end
tick(.1);assert(moving(ar) and moving(br) and not moving(cr),'nearest whole-island budget')
quality='Low';tick(.3);assert(moving(ar) and not moving(br),'low budget restores dropped island')
quality='High';world.CurrentCamera.CFrame=frame(1000,0,0);tick(.3);assert(not moving(ar),'distance exit restores pose')
world.CurrentCamera.CFrame=frame(0,0,0);tick(.3);assert(moving(ar))
-- A partial streamed-in rig is promoted only after its last bone arrives.
local last=obj('grass_bend_12','Bone',dr);last.Transform=frame();last.WorldCFrame=frame(2,0,0)
d.DescendantAdded:Fire(last);flush();tick(.3);assert(moving(dr) and not moving(br))
-- Stream out: remove state and restore; same model can be discovered again.
world.DescendantRemoving:Fire(a);a.Parent=nil;tick(.3);assert(not moving(ar) and moving(br))
a.Parent=world;world.DescendantAdded:Fire(a);flush();tick(.3);assert(moving(ar) and not moving(br))
-- A disappearing bone stops the whole rig until complete.
d.DescendantRemoving:Fire(last);dr.children.grass_bend_12=nil;last.Parent=nil;flush();tick(.3);assert(not moving(dr) and moving(br))
world.CurrentCamera=nil;tick(.3);assert(not moving(ar) and not moving(br))
print('M787 actual pose + client admission, streaming and reset PASS')
