local serverPath, clientPath = arg[1], arg[2]
local function read(path)
    local f=assert(io.open(path)); local s=f:read("*a");f:close();return s
end
local server=read(serverPath):gsub(": boolean", ""):gsub("root: Instance", "root")
local client=read(clientPath)
local node={WaitForChild=function(_,name) return name end, IsStudio=function()return true end, TouchEnabled=false}
local strings=debug.getmetatable("")
local prior=strings.__index
strings.__index=function(s,k) if k=="WaitForChild" then return node.WaitForChild end;return prior[k] end
for _,enabled in ipairs({true,false}) do
  local loaded,starts={},{}
  local env=setmetatable({game={GetService=function()return node end},script=node,task={spawn=function(fn)fn()end},warn=function()end,print=function()end}, {__index=_G})
  env.require=function(name)
    loaded[name]=(loaded[name] or 0)+1
    if name=="GameOptions" then return {WorldSocketsEnabled=function()return enabled end} end
    if name=="PublishedDebugAccess" then return {ServerEnabled=function()return true end,ClientAllowed=function()return true end,GameplayTestEnabled=function()return true end} end
    if name=="DebugDockProfile" then return {Resolve=function()return {slots={HS=1,TL=2,CS=3,AG=4}}end} end
    if name=="ProjectInfo" then return {Name="game1",Version="test"} end
    if name=="RuntimeVersion" then return {Version="test"} end
    return {Start=function() starts[name]=(starts[name] or 0)+1 end, StartInventory=function() starts.DevInventoryService=(starts.DevInventoryService or 0)+1 end}
  end
  local catalog=assert(load(server,"server","t",env))()
  for _,entry in ipairs(catalog.Build(node)) do entry.start() end
  for _,name in ipairs({"HouseSocketService","LocationCampfireService","WindmillDoorService","HouseSocketDebugService"}) do assert((starts[name]==1)==enabled,name);assert((loaded[name]==1)==enabled,name.." require") end
  for _,name in ipairs({"EnvironmentAssetService","CharacterService","AttackService","NpcSpawnerService","MonsterSpawnerService","PublishedDebugAccessService"}) do assert(starts[name]==1,name) end
  loaded,starts={},{}
  assert(load(client,"client","t",env))()
  for _,name in ipairs({"HouseSocketPromptController","HouseFireplaceController","HouseSocketDebugController"}) do assert((starts[name]==1)==enabled,name);assert((loaded[name]==1)==enabled,name.." require") end
  for _,name in ipairs({"LocationWorldStreamer","WindmillVisualController","BoneFireController","MovementController","AttackController","TestLoadoutController","LodDebugController"}) do assert(starts[name]==1,name) end
end
strings.__index=prior
print("socket startup ON/OFF, independent services and diagnostics: OK")
