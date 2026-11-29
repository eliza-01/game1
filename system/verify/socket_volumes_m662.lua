-- Actual pure geometry and grid, full 3D rotation oracle, no Roblox engine.
local root=assert(arg[1]);table.freeze=function(t)return t end
local Vec={};local function v(x,y,z)return setmetatable({X=x,Y=y,Z=z},Vec)end
function Vec.__add(a,b)return v(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
function Vec.__sub(a,b)return v(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
function Vec.__mul(a,b)return v(a.X*b,a.Y*b,a.Z*b)end
local function dot(a,b)return a.X*b.X+a.Y*b.Y+a.Z*b.Z end
Vec.__index=function(a,k)if k=='Magnitude' then return math.sqrt(dot(a,a)) elseif k=='Unit' then return a*(1/a.Magnitude) end end
typeof=function(a)return getmetatable(a)==Vec and 'Vector3' or type(a)end
local G=dofile(root..'/src/shared/world/SocketVolumeGeometry.luau')
local Grid=dofile(root..'/src/shared/world/SpatialEnvelopeGrid.luau')
local function frame(p,ax,ay,az)
 local function rot(q)
  local c,s=math.cos(ax),math.sin(ax);q=v(q.X,c*q.Y-s*q.Z,s*q.Y+c*q.Z)
  c,s=math.cos(ay),math.sin(ay);q=v(c*q.X+s*q.Z,q.Y,-s*q.X+c*q.Z)
  c,s=math.cos(az),math.sin(az);return v(c*q.X-s*q.Y,s*q.X+c*q.Y,q.Z)
 end
 local x,y,z=rot(v(1,0,0)),rot(v(0,1,0)),rot(v(0,0,1))
 local function localVector(q)return v(dot(x,q),dot(y,q),dot(z,q))end
 return {Position=p,RightVector=x,UpVector=y,LookVector=z*(-1),
  PointToObjectSpace=function(_,q)return localVector(q-p)end,
  VectorToObjectSpace=function(_,q)return localVector(q)end,
  point=function(q)return p+x*q.X+y*q.Y+z*q.Z end,vector=rot}
end
local grid=Grid.new(64);math.randomseed(662)
local function inside(f,s,q)return f.point(v(q.X*s.X/2,q.Y*s.Y/2,q.Z*s.Z/2))end
for i=1,1600 do
 local p=v(math.random(-600,600),math.random(-100,100),math.random(-600,600))
 local f=frame(p,math.random()*6.3,math.random()*6.3,math.random()*6.3)
 local s=v(math.random(1,200),math.random(1,100),math.random(1,200))
 grid:SetBounds(i,G.BoundsXZ(f,s))
 for j=1,4 do
  local q=inside(f,s,v(math.random()*1.99-.995,math.random()*1.99-.995,math.random()*1.99-.995))
  assert(G.Contains(f,s,q));assert(grid:Query(q.X,q.Z)[i])
 end
 local a=f.point(v(s.X/2+5,0,0));local b=f.point(v(-s.X/2-5,0,0))
 assert(math.abs(G.RayEntry(f,s,a,f.vector(v(-1,0,0)))-5)<1e-7)
 assert(math.abs(G.RayEntry(f,s,b,f.vector(v(1,0,0)))-5)<1e-7)
 assert(G.RayEntry(f,s,a,f.vector(v(1,0,0)))==nil)
 assert(G.RayEntry(f,s,f.point(v(s.X, s.Y,0)),f.vector(v(-1,0,0)))==nil)
 grid:Remove(i)
end
-- Same XZ, different floors and overlapping plot/house: no nearest-only or sphere.
local a=frame(v(5,0,5),0,0,0);local b=frame(v(5,12,5),0,0,0)
local size=v(8,4,8)
grid:SetBounds('lower',G.BoundsXZ(a,size));grid:SetBounds('upper',G.BoundsXZ(b,size))
grid:SetBounds('plot',-10,-10,30,30)
local bucket=grid:Query(5,5);assert(bucket.lower and bucket.upper and bucket.plot)
assert(G.Contains(a,size,v(5,1,5)) and not G.Contains(b,size,v(5,1,5)))
assert(not G.Contains(a,size,v(10,1,5)))
assert(not G.Contains(a,size,v(5,6,5)))
grid:SetBounds('lower',130,130,140,140);assert(not grid:Query(5,5).lower and grid:Query(135,135).lower)
for _,key in ipairs({'lower','upper','plot'}) do grid:Remove(key) end
assert(grid.count==0 and next(grid.columns)==nil)
print('M662 1600 full 3D boxes, 6400 interior samples, two-sided rays, overlapping floors and moving bounds: OK')
