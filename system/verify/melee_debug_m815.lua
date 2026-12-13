-- Actual preview and shared aim rules; Roblox rendering/math APIs are doubles.
local function read(path)
 local f=assert(io.open(path));local s=f:read('*a');f:close();return s
end
local V={};V.__index=function(t,k)
 if k=='Magnitude' then return math.sqrt(t.X^2+t.Y^2+t.Z^2) end
 if k=='Unit' then return t/t.Magnitude end
 return V[k]
end
local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
V.__add=function(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
V.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
V.__mul=function(a,b)return v(a.X*b,a.Y*b,a.Z*b)end
V.__div=function(a,b)return a*(1/b)end
function V:Dot(b)return self.X*b.X+self.Y*b.Y+self.Z*b.Z end
function V:Cross(b)return v(self.Y*b.Z-self.Z*b.Y,self.Z*b.X-self.X*b.Z,self.X*b.Y-self.Y*b.X)end
Vector3={new=v,yAxis=v(0,1,0)}
typeof=function(t)return getmetatable(t)==V and 'Vector3' or type(t)end
math.clamp=function(x,a,b)return math.max(a,math.min(x,b))end
table.freeze=function(t)return t end;table.create=function()return {}end
table.clear=function(t)for k in pairs(t)do t[k]=nil end end
local C={};C.__index=C
function C:VectorToWorldSpace(p)return self.RightVector*p.X+self.UpVector*p.Y+self.LookVector*(-p.Z)end
CFrame={lookAt=function(p,target)
 local f=(target-p).Unit;local right=f:Cross(v(0,1,0)).Unit
 return setmetatable({Position=p,LookVector=f,RightVector=right,UpVector=right:Cross(f)},C)
end,fromAxisAngle=function(_,angle)
 return CFrame.lookAt(v(0,0,0),v(-math.sin(angle),0,-math.cos(angle)))
end}
local function folder(t)t.WaitForChild=function(self,k)return assert(self[k],k)end;return t end
local config={Range=7,MaxAimDistance=420,MeleeDefaultArcAngle=108,MeleeVerticalPadding=1.5,HeadshotAimOriginMaxDistance=24}
local function stripTypes(s)
 s=s:gsub(': %(Vector3%?, Vector3%?%)','')
 for _,kind in ipairs({'Vector3','BasePart','Attachment','Beam','Folder','string','number','boolean','any'})do
  s=s:gsub(': '..kind..'%??','')
 end
 return s
end
require=function(t)return t end
script={Parent=folder{AttackConfig=config}}
local geometry=assert(load(stripTypes(read('src/shared/combat/AttackAimGeometry.luau'))))()
local facingSource=stripTypes(read('src/shared/combat/MeleeMovingFacing.luau'))
facingSource=facingSource:gsub('return if flat.Magnitude > 1e%-5 then flat.Unit else nil','if flat.Magnitude > 1e-5 then return flat.Unit end; return nil')
local facing=assert(load(facingSource))()
local aimOrigin,aimDirection=v(-10,3,0),v(1,-.1,.2)
local camera={GetAimRay=function()return aimOrigin,aimDirection end}
local attrs={AttackRadius=7,MeleeArcAngle=108,EquippedWeaponType='axe'}
local root={Position=v(0,2,0),Size=v(2,3,2),CFrame={LookVector=v(0,0,-1)},IsA=function(_,c)return c=='BasePart'end}
local char={GetAttribute=function(_,k)return attrs[k]end,FindFirstChild=function(_,k)assert(k=='RootCollider');return root end}
local player={Character=char}
local run={}
function run:BindToRenderStep(key,priority,fn)assert(priority==202 and not self.fn);self.key=key;self.fn=fn end
function run:UnbindFromRenderStep(key)assert(key==self.key and self.fn);self.fn=nil end
local workspace={}
local services={ReplicatedStorage=folder{Game1Shared=folder{combat=folder{AttackConfig=config,AttackAimGeometry=geometry,MeleeMovingFacing=facing}}},Players={LocalPlayer=player},RunService=run,Workspace=workspace}
game={GetService=function(_,k)return assert(services[k],k)end}
script={Parent={Parent=folder{character=folder{CameraController=camera}}}}
local debugAim=dofile('src/client/dev/MeleeDebugAim.luau')
script={Parent=folder{MeleeDebugAim=debugAim}}
Instance={new=function(kind)return {kind=kind,Destroy=function(self)self.destroyed=true end}end}
Color3={fromRGB=function(...)return {...}end};NumberSequence={new=function(x)return x end};ColorSequence=NumberSequence
Enum={Material={SmoothPlastic='smooth'},RenderPriority={Camera={Value=200}}}
local src=stripTypes(read('src/client/dev/MeleeArcPreview.luau'))
src=src:gsub('local arcAngle = if index == 1 then %-halfAngle else halfAngle','local arcAngle = index == 1 and -halfAngle or halfAngle')
src=src:gsub('self._folder.Parent = if visible then Workspace else nil','self._folder.Parent = visible and Workspace or nil')
local Preview=assert(load(src,'preview'))();local p=Preview.new()
assert(not run.fn and p._folder.Parent==nil)
assert(not p._pivot.CanQuery and not p._pivot.CanCollide and not p._pivot.CanTouch and p._pivot.Anchored)
local function near(a,b)assert(math.abs(a-b)<1e-7,tostring(a)..' ~= '..tostring(b))end
local function checkAim()
 run.fn()
 local expected=facing.Resolve(root.CFrame.LookVector,aimDirection)
 local _,radius,arc,halfHeight=debugAim.Sample(char,root)
 near(p._pivot.CFrame.LookVector:Dot(expected),1)
 near((p._pivot.CFrame.Position-root.Position).Magnitude,0)
 local mid=p._pivot.CFrame:VectorToWorldSpace(p._anchors[33].Position)
 near(mid:Dot(expected),radius)
 local edge=p._pivot.CFrame:VectorToWorldSpace(p._anchors[1].Position)
 near(edge:Dot(expected)/radius,math.cos(math.rad(arc*.5)))
 near(p._anchors[67].Position.Y,-halfHeight)
 near(p._anchors[68].Position.Y,halfHeight)
 assert(#p._anchors==70 and #p._beams==68)
end
p:SetVisible(true);checkAim();local anchor=p._anchors[1];local beam=p._beams[1]
near(p._aimRay.CFrame.LookVector:Dot(aimDirection.Unit),1)
-- Fixed feet, reticle swings through both sides and behind, with pitch.
for _,yaw in ipairs({-179,-90,-54,0,54,90,179})do
 aimDirection=v(math.sin(math.rad(yaw)),.4,-math.cos(math.rad(yaw)))
 aimOrigin=root.Position-aimDirection.Unit*10
 checkAim();assert(p._anchors[1]==anchor and p._beams[1]==beam)
end
root.Position=v(6,5,-4);aimOrigin=root.Position-aimDirection.Unit*10;checkAim();assert(p._anchors[1]==anchor)
-- Weapon changes rebuild once; server clamps extremes.
attrs.AttackRadius=999;attrs.MeleeArcAngle=999;checkAim();assert(p._radius==420 and p._arc==360 and anchor.destroyed)
attrs.AttackRadius=7;attrs.MeleeArcAngle=108;checkAim()
-- M816: the same live attribute changes the visible outline without a re-equip.
for _,angle in ipairs({1,30,75,108,180,270,360})do
 attrs.MeleeArcAngle=angle;checkAim();assert(p._arc==angle and p._radius==7)
end
attrs.MeleeArcAngle=108;checkAim()
-- Missing/invalid camera sample falls back to root and hides guide.
aimOrigin=nil;aimDirection=nil;checkAim();assert(p._aimRay.Transparency==1)
aimOrigin=v(100,0,0);aimDirection=v(1,0,0);run.fn();near(p._pivot.CFrame.LookVector:Dot(root.CFrame.LookVector),1);assert(p._aimRay.Transparency==1)
attrs.EquippedWeaponType='bow';run.fn();assert(#p._anchors==0 and #p._beams==0)
attrs.EquippedWeaponType='axe';aimDirection=v(-1,0,0);aimOrigin=root.Position-aimDirection*10;checkAim()
player.Character=nil;run.fn();assert(#p._anchors==0)
player.Character=char;checkAim();p:SetVisible(false);assert(not run.fn and #p._anchors==0 and p._folder.Parent==nil)
p:SetVisible(true);checkAim();p:Destroy();assert(not run.fn and p._folder.destroyed)
print('M815 actual debug preview: reticle yaw/pitch, offset ray, no rebuild while aiming, clamp, fallback, bow, visibility and teardown PASS')
