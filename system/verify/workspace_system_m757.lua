-- Run the real shared folder module using a parent/child identity mock.
local objects = {}
local methods = {}
local mt = {__index = methods}
function methods:GetChildren()
    local out = {}
    for _, child in ipairs(objects) do if child.Parent == self then out[#out+1] = child end end
    return out
end
function methods:FindFirstChild(name)
    for _, child in ipairs(self:GetChildren()) do if child.Name == name then return child end end
end
function methods:IsA(class) return self.ClassName == class end
function methods:GetFullName() return self.Parent and self.Parent:GetFullName()..'.'..self.Name or self.Name end
Instance = {new = function(class)
    local obj = setmetatable({ClassName=class, Name=class}, mt)
    objects[#objects+1] = obj
    return obj
end}
table.freeze = function(t) return t end
local Folders = assert(loadfile('src/shared/world/WorkspaceSystemFolders.luau'))()
local function new(class,name,parent)
    local obj=Instance.new(class); obj.Name=name; obj.Parent=parent; return obj
end
local world=new('Workspace','Workspace')
local names={'Game1Authoring','Game1CharacterTestStands','Game1DecoAssets','Game1LandscapeDecor','Game1RescueRoutes'}
local roots={}
for _,name in ipairs(names) do roots[name]=new('Folder',name,world) end
local model=new('Model','PlacedFence',roots.Game1DecoAssets)
model.PlacementID='stable-id';model.Pivot={1,2,3}
local ref=new('ObjectValue','Link',world);ref.Value=model
assert(Folders.Find(world,'Game1DecoAssets')==roots.Game1DecoAssets)
assert(not pcall(Folders.Ensure,world,'Game1DecoAssets'))
local conflict=new('Folder','system',world)
local duplicate=new('Folder','Game1RescueRoutes',conflict)
assert(not pcall(Folders.Migrate,world))
for _,name in ipairs(names) do assert(roots[name].Parent==world) end
-- Remove conflict, then migrate originals, including folder identity and external reference.
duplicate.Parent=nil
assert(Folders.Migrate(world)==5)
for _,name in ipairs(names) do
    assert(roots[name].Parent==conflict)
    assert(Folders.Find(world,name)==roots[name])
    assert(Folders.Ensure(world,name)==roots[name])
    assert(not world:FindFirstChild(name))
end
assert(model.Parent==roots.Game1DecoAssets and ref.Value==model and model.PlacementID=='stable-id' and model.Pivot[2]==2)
assert(Folders.Migrate(world)==0)
local fresh=new('Workspace','Fresh')
local created=Folders.Ensure(fresh,'Game1DecoAssets')
assert(created.Parent==fresh:FindFirstChild('system') and not fresh:FindFirstChild('Game1DecoAssets'))
local bad=new('Workspace','Bad');new('Model','system',bad);local legacy=new('Folder','Game1Authoring',bad)
assert(not pcall(Folders.Migrate,bad) and legacy.Parent==bad)
print('M757 migration: identities, conflict atomicity, idempotence, new roots PASS')
