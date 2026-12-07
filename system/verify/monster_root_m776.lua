-- Execute the actual CharacterTemplate module with minimal instance doubles.
local function instance(class, name, props, children)
    local data = props or {}; data.ClassName=class; data.Name=name; data.attrs={}; data.children=children or {}
    local methods = {}
    function methods:IsA(want)
        return class==want or (want=='BasePart' and (class=='Part' or class=='MeshPart'))
            or (want=='Attachment' and class=='Bone') or (want=='JointInstance' and class=='Motor6D')
    end
    function methods:GetDescendants()
        local result={}
        local function collect(parent)
            for _,child in ipairs(parent.children) do result[#result+1]=child; collect(child) end
        end
        collect(self); return result
    end
    function methods:FindFirstChild(n, recursive)
        local search=recursive and self:GetDescendants() or self.children
        for _,child in ipairs(search) do if child.Name==n then return child end end
    end
    function methods:FindFirstChildWhichIsA(kind, recursive)
        local search=recursive and self:GetDescendants() or self.children
        for _,child in ipairs(search) do if child:IsA(kind) then return child end end
    end
    function methods:SetAttribute(key,val) data.attrs[key]=val end
    function methods:GetAttribute(key) return data.attrs[key] end
    function methods:GetBoundingBox() return {Position={X=1,Y=5,Z=2}}, {Y=8} end
    local object=setmetatable({}, {__index=function(_,k) return methods[k] or data[k] end,
        __newindex=function(_,k,v) data[k]=v; if k=='Size' and data.onResize then data.onResize() end end})
    for _,child in ipairs(data.children) do child.Parent=object end
    return object
end
Vector3={new=function(x,y,z) return string.format('%g,%g,%g',x,y,z) end}
CFrame={new=function(x,y,z) return string.format('%g,%g,%g',x,y,z) end}
Instance={new=function(class) return instance(class,class) end}
local template=dofile(arg[1])
local function rigWithRoot(class)
    local bone=instance('Bone','spine',{CFrame='bone frame',Transform='bone pose'})
    local root=instance(class or 'Part','RootPart',{Size='2,2,1',CFrame='authored root',PivotOffset='root pivot',CanCollide=true,CanTouch=true,CanQuery=true,Massless=false,CastShadow=true,Transparency=1,Anchored=false},{bone})
    local a=instance('MeshPart','body',{Size='body size',CFrame='body frame',PivotOffset='body pivot'})
    local b=instance('MeshPart','leaves',{Size='leaves size',CFrame='leaves frame',PivotOffset='leaves pivot'})
    local motor=instance('Motor6D','joint',{C0='joint0',C1='joint1',Part0=root,Part1=a,Transform='joint pose'})
    a.children[1]=motor;motor.Parent=a
    return instance('Model','ImportedRig',{}, {root,a,b}),root,bone,a,b,motor
end
local rig,root,bone,a,b,motor=rigWithRoot()
local wrapper=instance('Model','wrapper')
for i=1,2 do
    template.NormalizeMonsterRoot(rig)
    assert(root.Size=='0.35,0.03,0.35' and root.Massless and root.Transparency==1)
    assert(not root.CanCollide and not root.CanTouch and not root.CanQuery and not root.CastShadow and not root.Anchored)
    assert(root.CFrame=='authored root' and root.PivotOffset=='root pivot')
    assert(bone.Parent==root and bone.CFrame=='bone frame' and bone.Transform=='bone pose')
    assert(a.Size=='body size' and a.CFrame=='body frame' and b.Size=='leaves size')
    assert(motor.Parent==a and motor.Part0==root and motor.Part1==a and motor.C0=='joint0' and motor.C1=='joint1' and motor.Transform=='joint pose')
end
assert(template.EnsureCanonicalRoot(wrapper,rig)==root and wrapper.PrimaryPart==root and rig.PrimaryPart==root)
assert(wrapper:GetAttribute('Game1CharacterRootSource')=='asset')
-- NPC/player still use the old authored branch; normalization is monster-only.
local other,otherRoot=rigWithRoot(); assert(template.EnsureCanonicalRoot(wrapper,other)==otherRoot)
assert(otherRoot.Size=='2,2,1' and otherRoot.CanCollide)
-- Rootless single mesh follows existing generated helper contract.
local mesh=instance('MeshPart','body',{}, {instance('Bone','spine')})
local generatedRig=instance('Model','ImportedRig',{}, {mesh})
template.NormalizeMonsterRoot(generatedRig)
local generated=template.EnsureCanonicalRoot(wrapper,generatedRig)
assert(generated.Size=='0.35,0.03,0.35' and generated.CFrame=='1,1,2')
assert(generated.Massless and generated:GetAttribute('Game1GeneratedCharacterRoot'))
assert(wrapper:GetAttribute('Game1CharacterRootSource')=='generated')
-- Reject visual root geometry, duplicate root and staging side effects.
local visual,visualRoot=rigWithRoot('MeshPart')
assert(not pcall(template.NormalizeMonsterRoot,visual) and visualRoot.Size=='2,2,1')
local duplicate,duplicateRoot=rigWithRoot(); duplicate.children[4]=instance('Part','RootPart')
assert(not pcall(template.NormalizeMonsterRoot,duplicate) and duplicateRoot.Size=='2,2,1')
local mutated,mutatedRoot,mutatedBone=rigWithRoot(); mutatedRoot.onResize=function() mutatedBone.CFrame='changed' end
assert(not pcall(template.NormalizeMonsterRoot,mutated))
local parented=rigWithRoot(); parented.Parent=wrapper; assert(not pcall(template.NormalizeMonsterRoot,parented))
print('M776 root doubles PASS')
