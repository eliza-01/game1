local root=assert(arg[1]); table.freeze=function(t)return t end
local Vec={};local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},Vec)end
function Vec.__mul(a,b)return v(a.X*b,a.Y*b,a.Z*b)end
Vec.__index=function(a,k)if k=='Magnitude' then return math.sqrt(a.X*a.X+a.Y*a.Y+a.Z*a.Z) elseif k=='Unit' then return a*(1/a.Magnitude) end end
typeof=function(a)return getmetatable(a)==Vec and 'Vector3' or type(a)end
local function frame(x,y,z,angle)
 local c,s=math.cos(angle),math.sin(angle)
 return {Position=v(x,y,z),RightVector=v(c,0,s),UpVector=v(0,1,0),LookVector=v(s,0,-c),PointToObjectSpace=function(_,p)return v(c*(p.X-x)+s*(p.Z-z),p.Y-y,-s*(p.X-x)+c*(p.Z-z))end,VectorToObjectSpace=function(_,p)return v(c*p.X+s*p.Z,p.Y,-s*p.X+c*p.Z)end}
end
local G=dofile(root..'/src/shared/world/SocketVolumeGeometry.luau');local Grid=dofile(root..'/src/shared/world/SpatialEnvelopeGrid.luau')
local f=frame(10,5,0,math.pi/2);local size=v(6,2,.2)
assert(G.Contains(f,size,v(10,5,2.9)));assert(not G.Contains(f,size,v(10.2,5,0)));assert(not G.Contains(f,size,v(10,7,0)))
assert(math.abs(G.RayEntry(f,size,v(0,5,0),v(1,0,0))-9.9)<1e-6)
assert(math.abs(G.RayEntry(f,size,v(20,5,0),v(-1,0,0))-9.9)<1e-6)
assert(G.RayEntry(f,size,v(10,5,0),v(1,0,0))==0)
assert(G.RayEntry(f,size,v(0,5,0),v(-1,0,0))==nil)
assert(G.RayEntry(f,size,v(0,8,0),v(1,0,0))==nil)
assert(G.RayEntry(f,size,v(0,5,0),v(0,0,0))==nil)
local grid=Grid.new(64);math.randomseed(661)
for i=1,1000 do
 local x,y,z=math.random(-1000,1000),math.random(-30,30),math.random(-1000,1000)
 local a=math.random()*math.pi*2;local sx,sy,sz=math.random(1,200),math.random(1,50),math.random(1,200)
 local f,s=frame(x,y,z,a),v(sx,sy,sz);grid:SetBounds(i,G.BoundsXZ(f,s))
 local lx,ly,lz=(math.random()-.5)*sx,(math.random()-.5)*sy,(math.random()-.5)*sz
 local p=v(x+math.cos(a)*lx-math.sin(a)*lz,y+ly,z+math.sin(a)*lx+math.cos(a)*lz)
 assert(G.Contains(f,s,p));assert(grid:Query(p.X,p.Z)[i]);grid:Remove(i)
end
assert(grid.count==0);print('M661 OBB containment, two-sided ray, and 1000 rotated grid samples: OK')
