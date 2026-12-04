-- Engine doubles for shared water math, texture caching, group projection and
-- Studio authoring persistence. No claim about native Roblox rasterization.
math.clamp=function(x,a,b) return math.max(a,math.min(b,x)) end
math.round=function(x) return math.floor(x+0.5) end
math.atan2=math.atan
function table.clear(t) for k in pairs(t) do t[k]=nil end end
local vec={}
vec.__index=function(self,key)
    if key=='Magnitude' then return math.sqrt(self:Dot(self)) end
    if key=='Unit' then return self*(1/self.Magnitude) end
    return vec[key]
end
function vec:Dot(v) return self.X*v.X+self.Y*v.Y+self.Z*v.Z end
function vec.__unm(v) return setmetatable({X=-v.X,Y=-v.Y,Z=-v.Z},vec) end
local function v3(x,y,z) return setmetatable({X=x,Y=y,Z=z},vec) end
function vec.__add(a,b) return v3(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
function vec.__sub(a,b) return v3(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
function vec.__mul(a,b) return v3(a.X*b,a.Y*b,a.Z*b) end
function vec:Cross(b) return v3(self.Y*b.Z-self.Z*b.Y,self.Z*b.X-self.X*b.Z,self.X*b.Y-self.Y*b.X) end
Vector3={new=v3,yAxis=v3(0,1,0)}
Vector2={new=function(x,y) return {X=x,Y=y} end,zero={X=0,Y=0}}
UDim2={new=function(a,b,c,d) return {X={Scale=a,Offset=b},Y={Scale=c,Offset=d}} end,fromScale=function(x,y) return {X={Scale=x,Offset=0},Y={Scale=y,Offset=0}} end,fromOffset=function(x,y) return {X={Scale=0,Offset=x},Y={Scale=0,Offset=y}} end}
local color={}
color.__index=color
function color:Lerp(b,t) return setmetatable({R=self.R+(b.R-self.R)*t,G=self.G+(b.G-self.G)*t,B=self.B+(b.B-self.B)*t},color) end
Color3={fromRGB=function(r,g,b) return setmetatable({R=r/255,G=g/255,B=b/255},color) end}
local rng={}
rng.__index=rng
function rng:NextNumber(a,b) self.seed=(self.seed*16807)%2147483647;return (a or 0)+((b or 1)-(a or 0))*self.seed/2147483647 end
function rng:NextInteger(a,b) return math.floor(self:NextNumber(a,b+1)) end
Random={new=function(seed) return setmetatable({seed=seed or 734},rng) end}
workspace={}
local function part(x,z,w,l,y,yaw)
    local a=math.rad(yaw or 0)
    local c,s=math.cos(a),math.sin(a)
    local cf={Position=v3(x,y or 0,z),RightVector=v3(c,0,-s),LookVector=v3(-s,0,-c),UpVector=Vector3.yAxis}
    function cf:PointToObjectSpace(point)
        local delta=point-self.Position
        return v3(delta:Dot(self.RightVector),delta:Dot(self.UpVector),delta:Dot(-self.LookVector))
    end
    local p={Name='Water',CFrame=cf,Size=v3(w,0.2,l),Parent=workspace,Shape='Block',attrs={},tags={},children={},MaterialVariant='OldVariant',
        Color=Color3.fromRGB(100,100,100),Material={Name='Plastic'},Transparency=0.3,Reflectance=0.1,CastShadow=true,Anchored=false,CanCollide=true,CanTouch=true,CanQuery=true}
    function p:IsA(c) return c=='Part' end
    function p:IsDescendantOf(o) return o==workspace and self.Parent~=nil end
    function p:GetAttribute(k) return self.attrs[k] end
    function p:SetAttribute(k,val) self.attrs[k]=val end
    function p:GetChildren()
        local out={};for _,child in ipairs(self.children) do if child.Parent==self then out[#out+1]=child end end;return out
    end
    return p
end
-- Rotate the entire rectangle around world X (including its existing yaw).
local function pitch(p,degrees,origin)
    local a=math.rad(degrees)
    local c,s=math.cos(a),math.sin(a)
    local function rotate(v) return v3(v.X,c*v.Y-s*v.Z,s*v.Y+c*v.Z) end
    local cf=p.CFrame
    origin=origin or v3(0,0,0)
    cf.Position=origin+rotate(cf.Position-origin)
    cf.RightVector=rotate(cf.RightVector)
    cf.UpVector=rotate(cf.UpVector)
    cf.LookVector=rotate(cf.LookVector)
    return p
end
Enum={PartType={Block='Block'},NormalId={Top='Top'},SurfaceGuiSizingMode={FixedSize='FixedSize',PixelsPerStud='PixelsPerStud'},ZIndexBehavior={Sibling='Sibling'},ScaleType={Tile='Tile'},Material={SmoothPlastic={Name='SmoothPlastic'},Plastic={Name='Plastic'}}}
Instance={new=function(class)
    local o={ClassName=class,ImageRectOffset=Vector2.zero,Visible=true}
    function o:Destroy() self.Parent=nil;self.destroyed=true end
    return o
end}
Content={fromObject=function(o) return o end}
local images={}
local asset={}
function asset:CreateEditableImage(opts)
    local o={size=opts.Size}
    function o:WritePixelsBuffer(_,size,pixels) assert(size.X*size.Y*4==pixels.n);assert(pixels.writes==pixels.n);self.pixels=pixels end
    function o:Destroy() self.destroyed=true end
    images[#images+1]=o
    return o
end
buffer={create=function(n) return {n=n,writes=0,sample={},nonzeroAlpha=0} end,writeu8=function(b,i,v)
    assert(i>=0 and i<b.n and v>=0 and v<=255);b.writes=b.writes+1
    if i>= (80*256+40)*4 and i<(80*256+40)*4+4 then b.sample[i%4]=v end
    if i%4==3 and v>0 then b.nonzeroAlpha=b.nonzeroAlpha+1 end
end}
task={wait=function() end}
local collection={members={}}
function collection:HasTag(p,k) return p.tags[k]==true end
function collection:AddTag(p,k) p.tags[k]=true;self.members[p]=true end
function collection:RemoveTag(p,k) p.tags[k]=nil;self.members[p]=nil end
function collection:GetTagged(k) local list={};for p in pairs(self.members) do if p.tags[k] then list[#list+1]=p end end;return list end
local selection={items={}}
function selection:Get() return self.items end
local history={count=0}
function history:SetWaypoint() self.count=self.count+1 end
local http={}
function http:JSONEncode(p) return p.version..':'..p.angle..':'..p.circleChance end
local services={AssetService=asset,CollectionService=collection,Selection=selection,ChangeHistoryService=history,HttpService=http,RunService={}}
game={GetService=function(_,name) return services[name] end}
local Profile=(function()
-- PROFILE
end)()
local Textures=(function()
-- TEXTURES
end)()
local Renderer=(function()
-- RENDERER
end)()
local function close(a,b) assert(math.abs(a-b)<1e-6,tostring(a)..' != '..tostring(b)) end
local p=Profile.Normalize()
assert(p.version==2 and p.circleChance>0 and p.circleChance<1)
local invalid=Profile.Normalize({angle=1/0,maxRipples=999,deepColor='bad',frequency=-1})
assert(invalid.angle==0 and invalid.maxRipples==16 and invalid.deepColor==p.deepColor and invalid.frequency==10)
for _,angle in ipairs({0,35,90,-120,180}) do
    p.angle=angle
    local u,v=Profile.Direction(p)
    for _,theta in ipairs({0,0.3,0.8,1.3,2.4}) do
        local r=0.36
        local a=Profile.RippleAlpha(r*(u*math.cos(theta)+v*math.sin(theta)),r*(v*math.cos(theta)-u*math.sin(theta)),p,false)
        local b=Profile.RippleAlpha(r*(u*math.cos(theta)-v*math.sin(theta)),r*(v*math.cos(theta)+u*math.sin(theta)),p,false)
        close(a,b)
    end
    assert(Profile.RippleAlpha(0.36*u,0.36*v,p,false)>0.9)
    assert(Profile.RippleAlpha(-0.36*u,-0.36*v,p,false)<0.001)
    close(Profile.RippleAlpha(0.36,0,p,true),Profile.RippleAlpha(0,-0.36,p,true))
end
p=Profile.Normalize({angle=90})
local a,b=part(5,0,10,14),part(17,0,14,14)
local rotated=part(17,0,14,14,0,37)
assert(Profile.ValidateParts({a,b}))
assert(Profile.ValidateParts({a,rotated}))
assert(Profile.HasOverlap({a,rotated}))
assert(not Profile.HasOverlap({a,b}))
assert(not Profile.HasOverlap({a,part(40,0,10,14,0,65)}))
local elevated=part(5,0,10,14,1)
assert(Profile.ValidateParts({a,elevated}))
assert(not Profile.HasOverlap({a,elevated}))
assert(Profile.SamePlane(Profile.Bounds(a),Profile.Bounds(b)))
assert(not Profile.SamePlane(Profile.Bounds(a),Profile.Bounds(elevated)))
local ba,bb=Profile.Bounds(a),Profile.Bounds(rotated)
local function modClose(a,b,period) close(math.min((a-b)%period,(b-a)%period),0) end
-- Independent reference sampling model: Texture rotates local UV clockwise
-- around tile centre after pre-rotation offset. Native rasterization NOT_RUN.
local function sampled(b,transform,offsetU,offsetV,u,v)
    local lx,lz=Profile.ToLocal(b,u,v)
    local tile=transform.tile
    local x=lx+b.width/2+offsetU-tile/2
    local z=lz+b.length/2+offsetV-tile/2
    local r=math.rad(transform.rotation)
    return math.cos(r)*x-math.sin(r)*z+tile/2,math.sin(r)*x+math.cos(r)*z+tile/2
end
for _,angle in ipairs({0,35,90,-120,180}) do
    local q=Profile.Normalize({angle=angle,tileU=48,tileV=72})
    for _,tile in ipairs({q.tileU,q.patternTile}) do
        for _,time in ipairs({0,0.5,29.3,1000000000}) do
            local ta,tb=Profile.NativeTransform(ba,q,tile),Profile.NativeTransform(bb,q,tile)
            local au,av=Profile.NativePhase(ta,time,1.1,0.04)
            local bu,bv=Profile.NativePhase(tb,time,1.1,0.04)
            local x,z=sampled(ba,ta,au,av,12.4,2.1)
            local y,w=sampled(bb,tb,bu,bv,12.4,2.1)
            modClose(x,y,tile);modClose(z,w,tile)
        end
    end
end
local x,z=Profile.ToLocal(bb,12.4,2.1)
local u,v=Profile.ToWorld(bb,x,z);close(u,12.4);close(v,2.1)
close(bb.rotation,37)
local oldHttp={JSONDecode=function() return {version=1,angle=10} end}
local migrated=assert(Profile.Decode(oldHttp,'old',rotated));close(migrated.angle,47);assert(migrated.version==2)
local newHttp={JSONDecode=function() return {version=2,angle=10} end}
close(assert(Profile.Decode(newHttp,'new',rotated)).angle,10)
-- Real procedural generation and ref-counted cache, not a second algorithm.
local lease1,lease2=Textures.Acquire(p),Textures.Acquire(p)
assert(#images==3 and lease1.base==lease2.base and lease1.pattern==lease2.pattern and lease1.ripple==lease2.ripple)
assert(images[1].size.X==256 and images[2].size.X==256 and images[2].size.Y==256 and images[3].size.Y==128)
assert(images[1].pixels.nonzeroAlpha==256*256 and images[2].pixels.nonzeroAlpha>0)
-- Verify the interior pixel against the original Preview 03 formula.
local rr=Random.new(41027);local u,v=40/256*2*math.pi,80/256*2*math.pi
local h,slope=0,0
for i=1,18 do
    local kx,ky=rr:NextInteger(-3,3),rr:NextInteger(5,18)
    local phase=u*kx+v*ky+rr:NextNumber(0,2*math.pi)
    local amp=rr:NextNumber(0.35,1)
    h=h+math.sin(phase)*amp;slope=slope+math.cos(phase)*amp
end
local broad=math.sin(v*1.3+u*0.7)*0.5+math.cos(v*2.1-u*0.4)*0.5
local shade=math.clamp(0.48+h*0.06*0.55+broad*0.10,0,1)
local q=math.clamp((slope*0.12+broad*0.2-0.45)/0.5,0,1)
local color=Color3.fromRGB(24,55,66):Lerp(Color3.fromRGB(44,88,98),shade):Lerp(Color3.fromRGB(78,122,128),q*q*(3-2*q)*0.22)
assert(images[1].pixels.sample[0]==math.floor(color.R*255))
assert(images[1].pixels.sample[1]==math.floor(color.G*255))
assert(images[1].pixels.sample[2]==math.floor(color.B*255))
lease1.release();assert(not images[1].destroyed and not images[2].destroyed and not images[3].destroyed)
-- Actual renderer shares one ripple across unequal adjacent Parts.
local renderer=Renderer.new(p)
assert(#images==3)
renderer:Add(a,0);renderer:Add(rotated,0)
renderer.nextSpawn=100
renderer:Add(elevated,0)
renderer.ripples[1]={u=9.8,v=0,plane=Profile.Bounds(a),start=0,life=4,diameter=5,circle=false,opacity=0.42}
renderer:Step(1,nil)
local left,right=renderer.views[a],renderer.views[rotated]
local l,r=left.labels[1],right.labels[1]
assert(l.Visible and r.Visible and left.gui.Enabled and right.gui.Enabled)
assert(not renderer.views[elevated].labels[1])
assert(not left.texture.Archivable and not left.gui.Archivable)
local function worldPos(bounds,label,view)
    return Profile.ToWorld(bounds,(label.Position.X.Scale-0.5)*bounds.width,(label.Position.Y.Scale-0.5)*bounds.length)
end
local lu,lv=worldPos(ba,l,left)
local ru,rv=worldPos(bb,r,right)
close(lu,ru);close(lv,rv)
close(l.Size.X.Scale*ba.width,r.Size.X.Scale*bb.width)
close(l.ImageTransparency,r.ImageTransparency)
close(l.Rotation,0);close(r.Rotation,37)
assert(l.ImageRectOffset.X==0 and r.ImageRectOffset.X==0)
local x=lu
renderer:Step(1.5,nil)
assert(worldPos(ba,l,left)>x)
-- Full-face native textures (not finite ImageLabels) and common phase.
for _,pair in ipairs({{left.texture,right.texture,left.baseTransform,right.baseTransform,p.tileU},
    {left.pattern,right.pattern,left.patternTransform,right.patternTransform,p.patternTile}}) do
    local ltex,rtex,lt,rt,tile=table.unpack(pair)
    assert(ltex.ClassName=='Texture' and rtex.ClassName=='Texture')
    assert(ltex.Parent==a and rtex.Parent==rotated)
    assert(ltex.Face=='Top' and rtex.Face=='Top')
    close(ltex.StudsPerTileU,tile);close(rtex.StudsPerTileV,tile)
    close(ltex.Rotation,p.angle-ba.rotation);close(rtex.Rotation,p.angle-bb.rotation)
    local x,z=sampled(ba,lt,ltex.OffsetStudsU,ltex.OffsetStudsV,12.4,2.1)
    local y,w=sampled(bb,rt,rtex.OffsetStudsU,rtex.OffsetStudsV,12.4,2.1)
    modClose(x,y,tile);modClose(z,w,tile)
end
assert(left.texture.ZIndex<left.pattern.ZIndex and left.texture.Transparency==0 and left.pattern.Transparency==0.18)
renderer.ripples[1].circle=true
renderer:Step(1.7,nil);assert(l.ImageRectOffset.X==128 and r.ImageRectOffset.X==128)
renderer:Step(5,nil);assert(not l.Visible and not r.Visible)
renderer:Step(6,v3(10000,0,10000));assert(renderer.sleeping and not l.Visible and not r.Visible)
renderer:Remove(a);assert(left.texture.destroyed and left.pattern.destroyed and left.gui.destroyed)
renderer:Destroy();lease2.release();assert(images[1].destroyed and images[2].destroyed and images[3].destroyed)
local flat=Renderer.new(Profile.Normalize({maxRipples=0,patternStrength=0}));flat:Add(b,0)
assert(not flat.views[b].gui and not flat.views[b].pattern and flat.views[b].texture and next(flat.views[b].labels)==nil)
flat:Destroy()
-- When one member is far, all native layers still use one active group phase.
local distant=part(800,0,100,100,0,65)
local group=Renderer.new(Profile.Normalize({maxRipples=0,patternStrength=0}))
group:Add(a,0);group:Add(distant,0);group:Step(1,v3(5,0,0))
assert(group.views[a].near and not group.views[distant].near)
local far=group.views[distant];local old=far.texture.OffsetStudsV
group:Step(2,v3(5,0,0));assert(far.texture.OffsetStudsV~=old)
local freeze=far.texture.OffsetStudsV;group:Step(3,v3(10000,0,10000));assert(group.sleeping and far.texture.OffsetStudsV==freeze)
group:Destroy()
-- Authoring apply/remove and automatic group expansion from production functions.
-- AUTHORING
-- M741 incremental create / add / independent group / remove / restore.
selection.items={a};local selected=assert(selectedParts());assert(#selected==1)
apply(selected,p,'river','River')
assert(a.attrs[Profile.GroupAttribute]=='river' and a.attrs[Profile.NameAttribute]=='River')
assert(a.Anchored and not a.CanCollide and not a.CanQuery and not a.CastShadow and a.MaterialVariant=='')
selection.items={rotated};local expanded=assert(selectedParts(savedGroups().river.parts));assert(#expanded==2)
apply(expanded,p,'river','River',savedGroups().river.parts)
assert(rotated.attrs[Profile.DataAttribute]==a.attrs[Profile.DataAttribute])
selection.items={a};assert(#assert(selectedParts())==1)
selection.items={b};local second=assert(selectedParts());apply(second,p,'pond','Pond')
local groups=savedGroups();assert(#groups.river.parts==2 and #groups.pond.parts==1)
assert(groups.river.name=='River' and groups.pond.name=='Pond')
selection.items={b};assert(#assert(selectedParts(groups.river.parts))==3)
apply({a},p,'river','River',groups.river.parts)
assert(rotated.attrs[Profile.GroupAttribute]==nil and rotated.CanCollide and not collection:HasTag(rotated,Profile.Tag))
assert(#savedGroups().river.parts==1 and #savedGroups().pond.parts==1)
remove(savedGroups().river.parts);assert(a.attrs[Profile.GroupAttribute]==nil and not collection:HasTag(a,Profile.Tag))
assert(a.CanCollide and a.CanQuery and a.CastShadow and not a.Anchored and a.Transparency==0.3 and a.Material==Enum.Material.Plastic and a.MaterialVariant=='OldVariant')
assert(savedGroups().pond and b.attrs[Profile.NameAttribute]=='Pond')
-- M740 compatibility: old group has no display name; no migration required.
b:SetAttribute(Profile.NameAttribute,nil);assert(savedGroups().pond.name==b.Name)
assert(history.count==10)
print('M742 engine doubles: rotated world phases, symmetric arcs and circles, incremental authoring, cache and group lifecycle OK')
