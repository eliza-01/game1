local Physics = {IsCollider=function(name) return name:sub(1,4)=='COL_' end}
local Carrier = {IsCarrier=function(part) return part.Name=='rig_carrier' end}
local function instance(class,name,parent)
    local obj={ClassName=class,Name=name,Parent=parent,attrs={},children={},Material='Wood',Color='brown',MaterialVariant='',TextureContent='atlas'}
    if parent then table.insert(parent.children,obj) end
    function obj:IsA(c) return self.ClassName==c end
    function obj:GetAttribute(k) return self.attrs[k] end
    function obj:SetAttribute(k,v) self.attrs[k]=v end
    function obj:FindFirstChildOfClass(c)
        for _,child in ipairs(self.children) do if child.Parent==self and child:IsA(c) then return child end end
    end
    function obj:GetChildren()
        local r={} for _,child in ipairs(self.children) do if child.Parent==self then table.insert(r,child) end end return r
    end
    function obj:GetDescendants()
        local r={} for _,child in ipairs(self:GetChildren()) do table.insert(r,child) for _,n in ipairs(child:GetDescendants()) do table.insert(r,n) end end return r
    end
    function obj:Destroy() self.Parent=nil end
    function obj:Clone() return instance(self.ClassName,self.Name) end
    return obj
end
workspace=instance('Workspace','Workspace')
local function module()
-- MODULE
end
local Extra=module()
local folder=instance('Folder','Extra',workspace)
local old=instance('Model','fence',folder)
old:SetAttribute('Game1DecoAssetSlug','fence')
old:SetAttribute('Game1DecoInstanceId','uuid')
local a=instance('MeshPart','planks',old)
local b=instance('MeshPart','COL_01',old)
a.Material='Ice';a.Color='blue';a.MaterialVariant='frost';a.TextureContent='ice'
local incoming=instance('Model','stage')
local nextPart=instance('MeshPart','planks',incoming)
local collider=instance('MeshPart','COL_01',incoming)
assert(not Extra.Enabled(a),'folder name is not authority')
Extra.CopyToIncoming(old,incoming);assert(nextPart.Material=='Wood')
old:SetAttribute('Game1AppearanceOverride',true)
assert(Extra.Enabled(a) and Extra.Enabled(old))
old.Parent=workspace;assert(Extra.Enabled(a),'moving to another folder retains mode')
Extra.CopyToIncoming(old,incoming)
assert(nextPart.Material=='Ice' and nextPart.Color=='blue' and nextPart.MaterialVariant=='frost' and nextPart.TextureContent=='ice')
assert(collider.Material=='Wood' and b.Material=='Wood')
local added=instance('MeshPart','new',incoming)
nextPart.Color='unchanged'
local ok=pcall(Extra.CopyToIncoming,old,incoming)
assert(not ok and nextPart.Color=='unchanged','validate before mutation')
added:Destroy()
local duplicate=instance('MeshPart','planks',incoming)
assert(not pcall(Extra.CopyToIncoming,old,incoming),'duplicate names fail closed')
duplicate:Destroy()
old:SetAttribute('LandscapeAuthoringTool','Game1LandscapePainter')
assert(not Extra.Enabled(a),'foreign owner excluded')
old:SetAttribute('LandscapeAuthoringTool',nil)
old:SetAttribute('Game1AppearanceOverride',nil)
assert(not Extra.Enabled(a),'restore standard')
