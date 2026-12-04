-- Shared plane tests against the production profile/renderer and engine doubles.
local function close(a,b) assert(math.abs(a-b)<1e-6,tostring(a)..' != '..tostring(b)) end
local function modClose(a,b,period) close(math.min((a-b)%period,(b-a)%period),0) end
local function sampled(b,t,u,v,phaseU,phaseV)
    local x,z=Profile.ToLocal(b,u,v)
    x=x+b.width/2+phaseU-t.tile/2
    z=z+b.length/2+phaseV-t.tile/2
    return t.c*x-t.s*z,t.s*x+t.c*z
end
local p=Profile.Normalize({angle=35})
for _,angle in ipairs({0,35,90,-90,135,180}) do
    local a=pitch(part(5,0,10,14),angle)
    local b=pitch(part(17,0,14,14,0,37),angle)
    local lifted=pitch(part(5,0,10,14,1),angle)
    local other=pitch(part(5,0,10,14),angle+45)
    local adjacent=pitch(part(15,0,10,14),angle)
    local ba,bb=Profile.Bounds(a),Profile.Bounds(b)
    assert(Profile.ValidateParts({a,b,lifted,other,adjacent}))
    assert(Profile.SamePlane(ba,bb))
    assert(not Profile.SamePlane(ba,Profile.Bounds(lifted)))
    assert(not Profile.SamePlane(ba,Profile.Bounds(other)))
    assert(Profile.HasOverlap({a,b}))
    assert(not Profile.HasOverlap({a,adjacent}))
    assert(not Profile.HasOverlap({a,lifted,other}))
    close(ba.axisU:Dot(ba.normal),0);close(ba.axisV:Dot(ba.normal),0)
    close(ba.axisU:Dot(ba.axisV),0)
    close(ba.axisU.Magnitude,1);close(ba.axisV.Magnitude,1)
    local point=ba.center+a.CFrame.RightVector*4.8
    local u,v=Profile.Project(ba,point)
    local x,z=Profile.ToLocal(ba,u,v);close(x,4.8);close(z,0)
    local x2,z2=Profile.ToLocal(bb,Profile.Project(bb,point))
    local reconstructed=bb.center+b.CFrame.RightVector*x2-b.CFrame.LookVector*z2
    close((reconstructed-point).Magnitude,0)
    assert(Profile.Near(a,point,0.01))
    assert(not Profile.Near(a,point+ba.normal*10,9))
    for _,tile in ipairs({p.tileU,p.patternTile}) do
        local ta,tb=Profile.NativeTransform(ba,p,tile),Profile.NativeTransform(bb,p,tile)
        for _,now in ipairs({0,1.3,1000000000}) do
            local au,av=Profile.NativePhase(ta,now,1.1,0.04)
            local bu,bv=Profile.NativePhase(tb,now,1.1,0.04)
            local x,z=sampled(ba,ta,u,v,au,av)
            local y,w=sampled(bb,tb,u,v,bu,bv)
            modClose(x,y,tile);modClose(z,w,tile)
        end
    end
    local renderer=Renderer.new(p)
    for _,part in ipairs({a,b,lifted,other}) do renderer:Add(part,0) end
    renderer.nextSpawn=100
    renderer.ripples[1]={u=u,v=v,plane=ba,start=0,life=4,diameter=5,circle=false,opacity=0.42}
    renderer:Step(1,nil)
    local left,right=renderer.views[a],renderer.views[b]
    local l,r=left.labels[1],right.labels[1]
    assert(l and l.Visible and r and r.Visible)
    assert(not renderer.views[lifted].labels[1] and not renderer.views[other].labels[1])
    local function worldPos(bounds,label)
        local u,v=Profile.ToWorld(bounds,(label.Position.X.Scale-0.5)*bounds.width,(label.Position.Y.Scale-0.5)*bounds.length)
        return bounds.center+bounds.axisU*(u-bounds.u)+bounds.axisV*(v-bounds.v)
    end
    close((worldPos(ba,l)-worldPos(bb,r)).Magnitude,0)
    assert(left.texture.Face=='Top' and right.gui.Face=='Top')
    renderer.rng=Random.new(1);renderer:Spawn(2,{{part=a,view=left}},point)
    assert(renderer.ripples[2] and renderer.ripples[2].plane==left.bounds)
    renderer:Destroy()
end
-- Roll around world Z, not only pitch. +Z remains tangent to this vertical face.
local side=part(2,3,10,10)
side.CFrame.UpVector=v3(-1,0,0);side.CFrame.RightVector=v3(0,1,0)
assert(Profile.ValidatePart(side))
local bs=Profile.Bounds(side)
close(bs.axisV:Dot(v3(0,0,1)),1)
close(bs.axisU:Dot(v3(0,1,0)),1)
print('M753 arbitrary Top plane: PASS')
