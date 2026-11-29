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

print('M659 shared grid randomized broadphase: OK')
