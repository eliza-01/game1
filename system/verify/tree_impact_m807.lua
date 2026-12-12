-- Exercise the actual client visual module using scalar frames and fake streaming.
table.freeze=function(t)return t end
math.clamp=function(x,a,b)return math.max(a,math.min(x,b))end
local V={};V.__index=function(t,k)if k=='Magnitude' then return math.sqrt(t.X^2+t.Y^2+t.Z^2) end end
local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},V)end
V.__sub=function(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
Vector3={new=v}
local F={};F.__index=F
local function frame(x,z)return setmetatable({x=x or 0,z=z or 0},F)end
F.__mul=function(a,b)return frame(a.x+b.x,a.z+b.z)end
function F:VectorToObjectSpace(axis)return axis end
CFrame={fromAxisAngle=function(axis,angle)return frame(axis.X*angle,axis.Z*angle)end}
local Profile=dofile('src/shared/gathering/GatheringProfile.luau')
Profile.ImpactDegrees,Profile.ImpactDurationMs=180,450
local function folder(t)t.WaitForChild=function(self,k)return assert(self[k],k)end;return t end
game={GetService=function()return folder{Game1Shared=folder{gathering=folder{GatheringProfile=Profile}}}end}
require=function(t)return t end
workspace={}
local function instance(class,name,parent)
 local t={Class=class,Name=name,Parent=parent,children={}}
 if parent and parent.children then parent.children[name]=t end
 function t:IsA(c)return self.Class==c end
 function t:FindFirstChild(k)return self.children[k]end
 function t:IsDescendantOf(owner)local p=self.Parent while p do if p==owner then return true end p=p.Parent end return false end
 return t
end
local function tree()
 local model=instance('Model','Tree',workspace)
 function model:GetAttribute(k)return self[k]end
 function model:GetPivot()return {Position=v(0,0,0)}end
 instance('MeshPart',Profile.AssetSlug,model)
 local parent=instance('MeshPart','rig_carrier',model)
 local bones={}
 for i,name in ipairs({'Bone','Bone.001','Bone.002'}) do
   local bone=instance('Bone',name,parent);bone.Transform=frame(0.01*i,0);bone.WorldCFrame=frame();bones[i]=bone;parent=bone
 end
 return model,bones
end
local vis=dofile('src/client/world/TreeImpactVisual.luau')
local duration=Profile.ImpactDurationMs/1000
local function step(now,near)vis.Step(now,v(0,0,0),function()return near~=false end)end
local model,bones=tree();local base={} for i,b in ipairs(bones) do base[i]=b.Transform end
assert(not vis.HasActive());vis.Impact(model,v(1,0,0),0);assert(vis.HasActive())
step(duration*0.2)
assert(bones[1].Transform.z<0 and bones[2].Transform.z<bones[1].Transform.z and bones[3].Transform.z<bones[2].Transform.z)
local before=bones[3].Transform.z
vis.Impact(model,v(0,0,1),duration*0.2);step(duration*0.2)
assert(math.abs(bones[3].Transform.z-before)<1e-8,'retrigger discontinuity')
step(duration*0.4);assert(bones[3].Transform.x>base[3].x)
step(duration*1.3);assert(not vis.HasActive());for i,b in ipairs(bones)do assert(b.Transform==base[i])end
vis.Impact(model,v(1,0,0),2);step(2.1,false);assert(not vis.HasActive())
vis.Impact(model,v(1,0,0),3);model.Game1GatheringDepleted=true;step(3.1);assert(not vis.HasActive())
model.Game1GatheringDepleted=false;vis.Impact(model,v(1,0,0),4);model.Parent=nil;step(4.1);assert(not vis.HasActive())
-- Incomplete rig (native streaming) cannot animate or acquire a slot.
local incomplete,ib=tree();ib[2].children['Bone.002']=nil;vis.Impact(incomplete,v(1,0,0),5);assert(not vis.HasActive())
-- Hard 24 active trees; a 25th stays at its authored transforms. Restored at end.
local rows={}
for i=1,25 do local m,b=tree();rows[i]=b;vis.Impact(m,v(1,0,0),6)end
step(6+duration*0.2)
for i=1,24 do assert(rows[i][3].Transform.z<0)end
assert(rows[25][3].Transform.z==0)
step(6+duration*1.1);assert(not vis.HasActive())
for i=1,25 do assert(rows[i][3].Transform.z==0)end
print('M807 actual three-bone reaction, direction, rapid-hit continuity, cap, depletion, stream-out and rest PASS')
