local mod = dofile(arg[1] .. '/system/studio-plugin/modules/StudioSpawnSelection.luau')
local function instance(class, attrs)
    return {IsA=function(_, c) return c == class end, GetAttribute=function(_, k) return attrs[k] end}
end
local id='spawn-123456789abc'
local data={spawnId=id,placeId=42,mapKey='main'}
local attrs={SpawnId=id, Game1MonsterSpawnMarker=true, EntityKind='monster', SpawnState='registered', PlaceId=42,MapKey='main',SpawnRadius=16}
local marker=instance('Model',attrs)
local other=instance('Model',{SpawnId='spawn-987654321abc'})
local preview=instance('Model',{PreviewForSpawnId=id})
local folder=instance('Folder',{})
local children={other,preview,marker}
folder.GetChildren=function() return children end
assert(mod.find(folder,data)==marker)
assert(not pcall(mod.find,nil,data))
children={other,preview}; assert(not pcall(mod.find,folder,data))
children={marker,marker}; assert(not pcall(mod.find,folder,data))
children={marker}
for _, entry in ipairs({{'Game1MonsterSpawnMarker',false},{'EntityKind','npc'},{'SpawnState','preview'},{'PlaceId',43},{'MapKey','other'}}) do
    local previous=attrs[entry[1]]; attrs[entry[1]]=entry[2]
    assert(not pcall(mod.find,folder,data)); attrs[entry[1]]=previous
end
local mt={}
mt.__add=function(a,b) return setmetatable({x=a.x+b.x,y=a.y+b.y,z=a.z+b.z},mt) end
mt.__mul=function(a,n) return setmetatable({x=a.x*n,y=a.y*n,z=a.z*n},mt) end
Vector3={new=function(x,y,z) return setmetatable({x=x,y=y,z=z},mt) end}
CFrame={lookAt=function(pos,target) return {pos=pos,target=target} end,new=function(pos) return {pos=pos} end}
marker.PrimaryPart=instance('BasePart',{});marker.PrimaryPart.Position=Vector3.new(10,20,30)
local selected=nil
local selection={Set=function(_,items) selected=items end}
local camera={}
mod.focus(marker,selection,camera,true)
assert(selected[1]==marker and #selected==1)
assert(camera.CFrame.pos.x==46 and camera.CFrame.pos.y==48 and camera.CFrame.pos.z==66)
assert(camera.CFrame.target==marker.PrimaryPart.Position and camera.Focus.pos==marker.PrimaryPart.Position)
assert(not pcall(mod.focus,marker,selection,nil,true))
marker.PrimaryPart=nil;assert(not pcall(mod.focus,marker,selection,camera,true))
assert(mod.find(folder,data)==marker and #children==1)
print('M727 Studio selection mock: OK')
