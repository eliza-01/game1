local D = dofile(arg[1] .. '/system/studio-plugin/modules/StudioSpawnDeletion.luau')
local function model(id, preview, kind, place, map)
    local attrs = { SpawnId = preview and '' or id, PreviewForSpawnId = preview and id or nil,
        Game1MonsterSpawnMarker = kind == 'monster', EntityKind = kind, PlaceId = place, MapKey = map }
    return {GetAttribute = function(self, key) return attrs[key] end,
        IsA = function(self, name) return name == 'Model' end,
        Destroy = function(self) self.destroyed = true; self.Parent = nil end}
end
local id = 'spawn-123456789abc'
local registered, preview, other = model(id,false,'monster',42,'main'), model(id,true,'monster',42,'main'), model('spawn-987654321abc',false,'monster',42,'main')
local children = {registered, preview, other}
local folder = {IsA = function(self, name) return name == 'Folder' end, GetChildren = function() return children end}
for _, child in ipairs(children) do child.Parent = folder end
local data = {spawnId=id,placeId=42,mapKey='main'}
local staged = D.stage(folder,data)
assert(staged.markerCount == 1 and #staged.entries == 2)
assert(registered.Parent == nil and preview.Parent == nil and other.Parent == folder)
D.finish(staged,false)
assert(registered.Parent == folder and preview.Parent == folder and not registered.destroyed)
local wrong = model(id,false,'npc',42,'main'); wrong.Parent=folder; children[4]=wrong
assert(not pcall(D.stage,folder,data)); assert(registered.Parent == folder and wrong.Parent == folder)
children[4]=nil
assert(not pcall(D.stage,folder,{spawnId=id,placeId=43,mapKey='main'})); assert(registered.Parent == folder)
assert(not pcall(D.stage,folder,{spawnId='spawn-missing',placeId=42,mapKey='main'}))
staged=D.stage(folder,data); D.finish(staged,true)
assert(registered.destroyed and preview.destroyed and not other.destroyed and other.Parent == folder)
print('M726 marker stage/rollback/commit OK')
