-- Real rig policy with minimal instance/CFrame doubles; no Animator emulation.
table.freeze = function(x) return x end
local frame = setmetatable({}, {__mul=function(a,b) return b end})
function frame:Inverse() return self end
CFrame = {identity=frame}
local created = 0
local function node(class,name,children)
    local n = {Name=name, class=class, children=children or {}, CFrame=frame, attributes={}}
    function n:IsA(c) return self.class == c end
    function n:GetChildren() return self.children end
    function n:GetDescendants() return self.children end
    function n:SetAttribute(k,v) self.attributes[k]=v end
    return n
end
Instance = {new=function(c) created=created+1; return node(c,'') end}
local rig = assert(loadfile(arg[1]))()
local function sample(rootName)
    local bone = node('Bone',rootName)
    local mesh = node('MeshPart','body',{bone});bone.Parent=mesh
    return node('Model','ImportedRig',{mesh}),mesh,bone
end
for _,definition in ipairs({{slug='wooden_guardian',modelAssetId='134697766203090'}, {slug='future',modelAssetId='123'}, {slug='gremlin',modelAssetId='999'}, {slug='future',modelAssetId='87741870449847'}}) do
    local visual,mesh,bone=sample('Bip01')
    assert(rig.Prepare(visual,definition)==0)
    assert(bone.Parent==mesh and bone.CFrame==frame and created==0)
end
local visual,mesh,bone=sample('spine')
assert(rig.Prepare(visual,{slug='gremlin',modelAssetId='87741870449847'})==1)
assert(bone.Parent.Name=='RootBone' and bone.Parent.Parent==mesh and bone.CFrame==frame and created==1)
assert(not pcall(rig.Prepare,visual,nil))
print('M746 authored hierarchy / pinned legacy PASS')
