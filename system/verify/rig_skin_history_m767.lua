-- Execute the production hierarchy verifier on minimal Roblox Instance mocks.
local Inventory, Carrier, BoneEffects = {}, {}, {}
local vector = {}
vector.__sub=function(a,b) return {Magnitude=math.abs(a.x-b.x)} end
local function frame(x)
    local v=setmetatable({x=x},vector)
    local axis={Dot=function() return 1 end}
    return {Position=v,LookVector=axis,UpVector=axis,ToObjectSpace=function(a,b) return frame(b.Position.x-a.Position.x) end}
end
local CFrame={identity=frame(0)}
local function obj(class,name,parent,id)
    local o={ClassName=class,Name=name,Parent=parent,MeshId=id,CFrame=frame(0),children={}}
    if parent then table.insert(parent.children,o) end
    function o:IsA(c) return c==self.ClassName or (c=='BasePart' and (self.ClassName=='MeshPart' or self.ClassName=='Part')) end
    function o:GetChildren() return self.children end
    function o:GetDescendants()
        local out={}
        local function visit(root) for _,v in ipairs(root.children) do table.insert(out,v);visit(v) end end
        visit(self);return out
    end
    function o:FindFirstChild(n) for _,v in ipairs(self.children) do if v.Name==n then return v end end end
    function o:FindFirstAncestorOfClass(c)
        local p=self.Parent
        while p do if p:IsA(c) then return p end;p=p.Parent end
    end
    function o:FindFirstChildWhichIsA(c,recursive)
        for _,v in ipairs(recursive and self:GetDescendants() or self.children) do if v:IsA(c) then return v end end
    end
    return o
end
function Inventory.Id(s) return tostring(s or ''):match('(%d+)$') or '' end
function Carrier.IsCarrier(o) return o:IsA('MeshPart') and o.Name=='rig_carrier' end
function BoneEffects.IsPortable() return false end
-- MODULE
local function rig(weldName)
    local root=obj('Model','Torch')
    local carrier=obj('MeshPart','rig_carrier',root,'100')
    local mesh=obj('MeshPart','torch',root,'200')
    local bone=obj('Bone','fire_bone',carrier)
    local weld
    if weldName then
        weld=obj('Weld',weldName,mesh);weld.Part0=carrier;weld.Part1=mesh;weld.C0=frame(0);weld.C1=frame(0)
    end
    return root,carrier,mesh,weld,bone
end
local function check(old,placed,historical,ok,description)
    local passed,msg=pcall(Inventory.VerifyChildren,old,placed:GetChildren(),historical)
    assert(passed==ok,description..': '..tostring(msg))
end
local old,carrier,mesh,weld=rig('LocationSkinWeld')
local placed,pc,pm=rig()
check(old,placed,true,true,'reported missing generated Weld')
assert(#mesh:GetChildren()==1 and #pm:GetChildren()==0,'comparison must not mutate either graph')
check(old,placed,nil,false,'strict current/legacy path')
local with=rig('LocationSkinWeld');check(old,with,true,true,'present canonical Weld')
local custom=rig('CustomWeld');check(old,custom,true,false,'unexpected custom Weld cannot replace missing scaffold')
local authored=rig('AuthoredWeld');check(authored,placed,true,false,'missing authored Weld')
local _,_,_,wrong=rig('LocationSkinWeld');local wrongRoot=wrong.Parent.Parent;wrong.Part0=wrong.Part1;check(wrongRoot,placed,true,false,'invalid expected endpoint')
local wrongFrame,_,_,wf=rig('LocationSkinWeld');wf.C0=frame(5);check(wrongFrame,placed,true,false,'noncanonical expected frame')
local childWeld,_,_,cw=rig('LocationSkinWeld');obj('Script','foreign',cw);check(childWeld,placed,true,false,'non-leaf expected Weld')
local missingBone,mc=rig();mc.children={};check(old,missingBone,true,false,'missing Bone')
local extra,_,em=rig();obj('Script','foreign',em);check(old,extra,true,false,'extra script')
local extraPart=rig();obj('MeshPart','foreign',extraPart,'300');check(old,extraPart,true,false,'extra geometry')
local duplicateOld,_,dm=rig('LocationSkinWeld');obj('MeshPart','duplicate',duplicateOld,'200');local duplicate=rig();obj('MeshPart','duplicate',duplicate,'200');check(duplicateOld,duplicate,true,false,'ambiguous MeshId')
local mixedOld,moc=rig('LocationSkinWeld');local second=obj('MeshPart','second',mixedOld,'300');local sw=obj('Weld','LocationSkinWeld',second);sw.Part0=moc;sw.Part1=second;sw.C0=frame(0);sw.C1=frame(0)
local mixed,mpc=rig();local secondPlaced=obj('MeshPart','second',mixed,'300');local spw=obj('Weld','LocationSkinWeld',secondPlaced);spw.Part0=mpc;spw.Part1=secondPlaced;spw.C0=frame(0);spw.C1=frame(0)
check(mixedOld,mixed,true,true,'mixed existing and missing generated Welds')
print('M767 verifier: 13 scenarios passed')
