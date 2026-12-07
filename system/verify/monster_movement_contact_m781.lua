-- Execute the production swept contact module under small Roblox datatype doubles.
local V = {}
local mt = {}
function V.new(x,y,z) return setmetatable({X=x or 0,Y=y or 0,Z=z or 0},mt) end
function V:Dot(b) return self.X*b.X+self.Y*b.Y+self.Z*b.Z end
mt.__index=function(a,k)
    if k=='Magnitude' then return math.sqrt(a:Dot(a)) end
    if k=='Unit' then return a*(1/a.Magnitude) end
    return V[k]
end
mt.__add=function(a,b) return V.new(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
mt.__sub=function(a,b) return V.new(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
mt.__mul=function(a,b) return V.new(a.X*b,a.Y*b,a.Z*b) end
V.xAxis,V.yAxis,V.zAxis=V.new(1,0,0),V.new(0,1,0),V.new(0,0,1)
Vector3=V
local function frame(p,yaw)
    local c,s=math.cos(yaw or 0),math.sin(yaw or 0)
    return {Position=p,RightVector=V.new(c,0,-s),UpVector=V.yAxis,LookVector=V.new(-s,0,-c)}
end
CFrame={new=function(p) return frame(p) end}
Enum={RaycastFilterType={Include='Include'}}
OverlapParams={new=function() return {} end}
table.freeze=function(t) return t end
local folder={IsA=function(_,c) return c=='Folder' end}
local currentFolder=folder
local candidates={}
local queries=0
local workspace={}
function workspace:FindFirstChild(n) assert(n=='Monsters');return currentFolder end
function workspace:GetPartBoundsInBox(cf,size,p)
    queries=queries+1
    assert(p.CollisionGroup=='Default' and p.RespectCanCollide and p.MaxParts==0)
    assert(p.FilterDescendantsInstances[1]==currentFolder and p.FilterType=='Include')
    assert(size.X>=2 and size.Y>=2 and size.Z>=1)
    return candidates
end
game={GetService=function(_,n) assert(n=='Workspace');return workspace end}
local C=assert(loadfile(arg[1]))()
local function part(x,y,z,yaw)
    local p=V.new(x,y,z)
    return {Position=p,CFrame=frame(p,yaw),Size=V.new(2,2,1),Name='HumanoidRootPart',CanCollide=true,AssemblyLinearVelocity=V.new(0,0,0)}
end
local function monster(x,y,z,yaw)
    local p=part(x,y,z,yaw)
    p.Parent={Parent=currentFolder,PrimaryPart=p,GetAttribute=function(_,n) assert(n=='Game1MnpcKind');return 'Monster' end}
    return p
end
local function approx(a,b) assert(math.abs(a-b)<0.00001, tostring(a)..' ~= '..tostring(b)) end
local player=part(0,0,0)
local m=monster(3,0,0)
-- Exact swept box contact, including a large frame step (tunnelling).
approx(C.TravelFraction(player,m,V.new(4,0,0)),(3-2-0.035)/4)
approx(C.TravelFraction(player,m,V.new(-4,0,0)),1)
approx(C.TravelFraction(player,m,V.new(0,0,4)),1)
local sideways=monster(0,0,3)
approx(C.TravelFraction(player,sideways,V.new(0,0,4)),(3-1-0.035)/4)
local rotated=monster(3,0,0,math.pi/2)
approx(C.TravelFraction(player,rotated,V.new(4,0,0)),(3-1.5-0.035)/4)
-- Player can jump over the shell, not hit it while vertically clear.
approx(C.TravelFraction(player,monster(3,-3,0),V.new(4,0,0)),1)
assert(C.TravelFraction(player,monster(3,-3,0),V.new(4,-4,0))<1)
-- Initial overlap never traps retreat/tangent, but blocks movement deeper.
local overlap=monster(1.9,0,0.2)
approx(C.TravelFraction(player,overlap,V.new(-1,0,0)),1)
approx(C.TravelFraction(player,overlap,V.new(0,0,1)),1)
approx(C.TravelFraction(player,overlap,V.new(1,0,0)),0)
-- One query handles requested travel AND residual momentum. Never write the monster.
local manager={MovingDirection=V.new(1,0,0),BaseMoveSpeed=4}
player.AssemblyLinearVelocity=V.new(4,0.2,0)
candidates={m}
local oldPosition,oldVelocity=m.Position,m.AssemblyLinearVelocity
C.Limit(player,manager,1)
approx(manager.MovingDirection.X,(3-2-0.035)/4)
approx(player.AssemblyLinearVelocity.X,3-2-0.035)
approx(player.AssemblyLinearVelocity.Y,0.2)
assert(m.Position==oldPosition and m.AssemblyLinearVelocity==oldVelocity and queries==1)
-- No intent, but momentum still must be clipped.
manager.MovingDirection=V.new(0,0,0)
player.AssemblyLinearVelocity=V.new(4,0,0)
C.Limit(player,manager,1)
approx(player.AssemblyLinearVelocity.X,3-2-0.035)
assert(queries==2)
-- No work when stationary. Corpses and non-shell parts are ignored.
player.AssemblyLinearVelocity=V.new(0,0,0)
C.Limit(player,manager,1);assert(queries==2)
manager.MovingDirection=V.new(1,0,0)
m.CanCollide=false
local proxy=monster(2.5,0,0);proxy.Name='RootCollider'
candidates={m,proxy}
C.Limit(player,manager,1);approx(manager.MovingDirection.X,1);assert(queries==3)
-- Recreated folder uses fresh include filter. Multiple obstacles pick nearest.
currentFolder={IsA=folder.IsA}
candidates={monster(4,0,0),monster(2.5,0,0)}
C.Limit(player,manager,1);approx(manager.MovingDirection.X,(2.5-2-0.035)/4);assert(queries==4)
print('M781 swept contact PASS')
