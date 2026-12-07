local P=dofile(arg[1])
local function near(a,b,t) assert(math.abs(a-b)<(t or 1e-6),tostring(a)..' vs '..tostring(b)) end
near(P.SurfaceHeight(0,5,0,0,1,0,8,-9),5)
near(P.SurfaceHeight(0,5,0,.1,math.sqrt(.99),0,3,0),5-.3/math.sqrt(.99))
assert(not P.SurfaceHeight(0,5,0,0,-1,0,0,0))
assert(not P.SurfaceHeight(0,5,0,1,0,0,0,0))
local lo,hi=P.EntryBand(3,-4,9,nil,2.2);assert(lo<0 and hi>=9)
lo,hi=P.EntryBand(-5,-6,nil,0,2.2);assert(hi>=0 and lo< -5)
assert(P.IsShallow(5,3.2,2.2));assert(not P.IsShallow(5,2,2.2));assert(not P.IsShallow(5,nil,2.2))
near(P.TargetY(5,2.5,2.2,0,2,0),5.3)
for _,dt in ipairs({1/60,1/30,.1}) do
  local y,v,target,g=7,-100,5,196.2
  for _=1,math.ceil(5/dt) do
    local clamped,force=P.Vertical(y,v,target,g,dt)
    v=clamped+(force-g)*dt;y=y+v*dt
    assert(y>=target-.26,('overshoot dt=%s y=%s'):format(dt,y))
  end
  near(y,target,.04)
end
print('surface swimming geometry / force PASS')
