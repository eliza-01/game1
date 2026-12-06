-- Executes the production Geometry.Align body after type-syntax adaptation.
-- Engine double: vectors, rigid translation frames, and model-wide scaling.
-- Native CFrame rotation / ScaleTo implementation and RigSwap require Studio.
local V = {}; V.__index = function(t,k)
    if k=='Magnitude' then return math.sqrt(t.X*t.X+t.Y*t.Y+t.Z*t.Z) end
    return V[k]
end
local function vec(x,y,z) return setmetatable({X=x or 0,Y=y or 0,Z=z or 0},V) end
function V.__add(a,b) return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
function V.__sub(a,b) return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
function V.__mul(a,b) return vec(a.X*b,a.Y*b,a.Z*b) end
function V:Dot(b) return self.X*b.X+self.Y*b.Y+self.Z*b.Z end
Vector3={new=vec}
local F={}; F.__index=function(t,k)
    if k=='LookVector' then return vec(0,0,-1) end
    if k=='UpVector' then return vec(0,1,0) end
    if k=='Rotation' then return setmetatable({Position=vec()},F) end
    return F[k]
end
local function frame(x,y,z) return setmetatable({Position=vec(x,y,z)},F) end
function F.__mul(a,b) local p=a.Position+b.Position;return frame(p.X,p.Y,p.Z) end
function F:Inverse() local p=self.Position;return frame(-p.X,-p.Y,-p.Z) end
function F:ToObjectSpace(b) return self:Inverse()*b end
CFrame={new=frame}
local function close(a,b) assert(math.abs(a-b)<0.00001, tostring(a)..' ~= '..tostring(b)) end
local function near(a,b) assert((a-b).Magnitude<0.00001) end
local function part(name,id,size,pos,anchored)
    local p={Name=name,MeshId=id,Size=size,CFrame=pos,PivotOffset=frame(),Anchored=anchored==true}
    function p:IsA(c) return c=='MeshPart' or c=='BasePart' end
    function p:GetAttribute() return nil end
    function p:GetPivot() return self.CFrame*self.PivotOffset end
    return p
end
local function model(scale,parts,primary)
    local m={parts=parts,PrimaryPart=primary,scale=scale,pivot=frame(),calls=0,boneLength=0.25*scale}
    function m:GetDescendants() return self.parts end
    function m:GetScale() return self.scale end
    function m:GetPivot() return self.PrimaryPart and self.PrimaryPart:GetPivot() or self.pivot end
    function m:ScaleTo(value)
        local r=value/self.scale; local p=self:GetPivot().Position
        for _,item in ipairs(self.parts) do
            if item:IsA('BasePart') then
                item.Size=item.Size*r
                local n=p+(item.CFrame.Position-p)*r
                item.CFrame=frame(n.X,n.Y,n.Z)
            elseif item:IsA('Bone') then
                local n=item.CFrame.Position*r
                item.CFrame=frame(n.X,n.Y,n.Z)
            end
        end
        self.boneLength=self.boneLength*r;self.scale=value;self.calls=self.calls+1
    end
    function m:PivotTo(next)
        local t=next*self:GetPivot():Inverse()
        for _,item in ipairs(self.parts) do if item:IsA('BasePart') then item.CFrame=t*item.CFrame end end
        self.pivot=next
    end
    return m
end
local Carrier={IsCarrier=function(p) return p:IsA('MeshPart') and p.Name=='rig_carrier' end}
local Physics={IsCollider=function(n) return n=='col_mesh' end}
local History={Id=function(id) return tostring(id or ''):match('(%d+)$') or '' end}
function History.Provenance(placed,old)
    local t
    for _,a in ipairs(old.parts) do
        for _,b in ipairs(placed.parts) do
            if a:IsA('MeshPart') and b:IsA('MeshPart') and a.MeshId==b.MeshId then
                local candidate=b.CFrame*a.CFrame:Inverse()
                if t then near(t.Position,candidate.Position) end
                t=candidate
            end
        end
    end
    assert(t);return t
end
local Geometry={}
-- MODULE
local oldSize=vec(2.5058388710021973,2.6569223403930664,2.304654598236084)
local newSize=vec(2.1100246906280518,2.125947952270508,2.1084532737731934)
local actualSize=vec(5.295814514160156,5.615112781524658,4.870633602142334)
local rootScale=1.400639533996582
local effective=2.1133898650083656
local tiny=vec(.001,.001,.001)
local function rig(size,scale,carrierScale,visualId,carrierId,offset)
    local c=part('rig_carrier',carrierId,tiny*carrierScale,frame(offset,0,0),true)
    local v=part('torch',visualId,size,frame(offset,1*scale,0),false)
    local bone={CFrame=frame(0,.25*scale,0)}
    function bone:IsA(k) return k=='Bone' or k=='Attachment' end
    return model(scale,{v,c,bone},c),v,c
end
local function setup()
    local prev,pv,pc=rig(oldSize,1,1,'113342380027415','140575051248662',0)
    local placed,t,tc=rig(actualSize,rootScale,rootScale,'113342380027415','140575051248662',20)
    local stage,s,sc=rig(newSize,1,1,'111627791861747','76941615940894',0)
    return prev,placed,stage,t,tc,s,sc
end
local function mustReject(prev,placed,stage)
    local before=placed.parts[1].Size
    assert(not pcall(Geometry.Align,stage,prev,placed))
    near(before,placed.parts[1].Size);assert(placed.calls==0)
end
-- Exact operator numbers and new authored proportions.
local prev,placed,stage,t,tc,s,sc=setup()
local rootPivot=placed:GetPivot().Position
assert(Geometry.Align(stage,prev,placed)==s)
close(stage.scale,effective);near(s.Size,newSize*effective)
near(sc.Size,tiny*effective);near(s.CFrame.Position,t.CFrame.Position)
close(stage.boneLength,.25*effective);close(stage.parts[3].CFrame.Position.Y,.25*effective)
assert(sc.Anchored and not s.Anchored)
assert(placed.calls==0);near(placed:GetPivot().Position,rootPivot)
close(placed.scale,rootScale);near(t.Size,actualSize)
-- Repeat with same publication after swap: no compounding.
local current=rig(newSize,1,1,'111627791861747','76941615940894',0)
local committed=model(rootScale,stage.parts,sc)
local repeatStage,rs,rc=rig(newSize,1,1,'111627791861747','76941615940894',0)
Geometry.Align(repeatStage,current,committed)
near(rs.Size,s.Size);near(rc.Size,sc.Size);close(repeatStage.scale,effective)
-- Second different FBX: recover effective scale despite retained Model:GetScale.
local laterSize=vec(1.7,2.8,2.2)
local later,ls,lc=rig(laterSize,1,1,'333','444',0)
Geometry.Align(later,current,committed)
near(ls.Size,laterSize*effective);near(lc.Size,tiny*effective);close(later.scale,effective)
-- Ordinary model scale uses existing full-rig provenance, not special path.
prev,placed,stage,t,tc,s,sc=setup()
t.Size=oldSize*rootScale
local anchor=Geometry.Align(stage,prev,placed)
assert(anchor==sc);close(stage.scale,rootScale);near(s.Size,newSize*rootScale)
-- Reject unknown carrier scale, anisotropic carrier, nonuniform visual,
-- foreign MeshId, and additional visible MeshPart.
for _,kind in ipairs({'carrier','anisotropicCarrier','visual','id','extra'}) do
    prev,placed,stage,t,tc,s,sc=setup()
    if kind=='carrier' then tc.Size=tiny*3.5
    elseif kind=='anisotropicCarrier' then tc.Size=vec(.0014,.002,.0014)
    elseif kind=='visual' then t.Size=vec(t.Size.X*1.1,t.Size.Y,t.Size.Z)
    elseif kind=='id' then tc.MeshId='987654'
    else table.insert(stage.parts,part('extra','77',vec(1,1,1),frame())) end
    mustReject(prev,placed,stage)
end
-- Existing static size-preserving policy (including nonuniform resize).
local a=part('stone','1',vec(2,2,2),frame())
local b=part('stone','1',vec(4,6,8),frame(10,11,12))
local c=part('stone','2',vec(3,3,3),frame())
local p1,p2,p3=model(1,{a},a),model(1,{b},b),model(1,{c},c)
assert(Geometry.Align(p3,p1,p2)==c);near(c.Size,b.Size);near(c.CFrame.Position,b.CFrame.Position)
-- Existing multipart refusal on independently changed visual sizes.
prev,placed,stage,t,tc,s,sc=setup()
local pa=part('second','88',vec(1,1,1),frame())
local pb=part('second','88',vec(2,2,2),frame())
local pc=part('second','99',vec(1,1,1),frame())
table.insert(prev.parts,pa);table.insert(placed.parts,pb);table.insert(stage.parts,pc)
mustReject(prev,placed,stage)
print('11 scenarios passed')
