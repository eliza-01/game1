-- Server authority for session-owned starter skills.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Shared = RS:WaitForChild("Game1Shared")
local skillsFolder = Shared:FindFirstChild("skills")
local catalogModule = skillsFolder and skillsFolder:FindFirstChild("SkillCatalog")
local Catalog = if catalogModule and catalogModule:IsA("ModuleScript") then require(catalogModule) else nil
if not Catalog then warn("[game1][skills] published skill catalogue missing") end
local Root = require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Config = require(Shared:WaitForChild("character"):WaitForChild("CharacterConfig"))
local Orientation = require(Shared:WaitForChild("world"):WaitForChild("HouseSpawnOrientation"))
local World = script.Parent.Parent:WaitForChild("world")
local Arrival = require(World:WaitForChild("ArrivalPlots"))
local EmptyPlotArrival = require(World:WaitForChild("EmptyPlotArrival"))
local Transfer = require(script.Parent:WaitForChild("CharacterWorldTransfer"))
local Clearance = require(script.Parent:WaitForChild("CharacterDestinationClearance"))
local Cast = require(script.Parent:WaitForChild("SkillCastState"))
local CastMovement = require(script.Parent:WaitForChild("SkillCastMovement"))
local Service = {}
local started = false
local starterIds, definitions = {}, {}
for _, id in ipairs({"town_teleport", "house_teleport"}) do
    for _, spec in ipairs((Catalog and Catalog.skills) or {}) do
        if spec.id == id then
            definitions[id] = spec
            table.insert(starterIds, id)
            break
        end
    end
end
local function lookup(id) return definitions[id] end
local function character(player)
    return if player.Parent == Players and Root.Get(player) then player.Character else nil
end
local function destination(player, actor, mode)
    local frame
    local allowAirborne = false
    if mode == "square" then
        local spawn = Workspace:FindFirstChild("SpawnLocation")
        if not spawn or not spawn:IsA("SpawnLocation") or not spawn.Enabled then return nil,"destination_unavailable" end
        local _,yaw = spawn.CFrame:ToOrientation()
        frame = CFrame.new(spawn.Position + Vector3.new(0,spawn.Size.Y/2+Config.RootAnchorOffset+Config.SpawnClearance,0)) * CFrame.Angles(0,yaw,0)
    elseif mode == "plot" then
        local index = Arrival.OwnedIndex(player)
        local plots = Workspace:FindFirstChild("Plots")
        local folder = index and plots and plots:FindFirstChild(string.format("%02d",index))
        local houses = folder and folder:FindFirstChild("Houses")
        local target
        if houses then
            for _, house in houses:GetChildren() do
                if house:IsA("Model") and house:GetAttribute("Game1PlotIndex") == index and house:GetAttribute("Game1SettlementDecoration") ~= true then
                    for _, node in house:GetDescendants() do
                        if node.Name == "land_spawn_01_socket" and (node:IsA("Bone") or node:IsA("Attachment")) then
                            if target then return nil,"destination_ambiguous" end
                            target=node
                        end
                    end
                end
            end
        end
        if target then
            frame = Orientation.Upright(if target:IsA("Bone") then target.TransformedWorldCFrame else target.WorldCFrame,target:IsA("Bone"),Config.RootAnchorOffset)
            if not frame then return nil,"destination_unavailable" end
            return Clearance.ResolveLand(actor,frame)
        else
            -- A plot with a house but without its required socket must fail closed.
            local hasHouse=false
            if houses then
                for _, house in houses:GetChildren() do
                    if house:IsA("Model") and house:GetAttribute("Game1PlotIndex")==index
                        and house:GetAttribute("Game1SettlementDecoration")~=true then hasHouse=true;break end
                end
            end
            if hasHouse then return nil,"destination_unavailable" end
            local reason
            frame, reason, allowAirborne = EmptyPlotArrival.Resolve(folder)
            if not frame then return nil, reason or "destination_unavailable" end
        end
    end
    if not frame then return nil,"destination_unavailable" end
    if not Clearance.IsClear(actor,frame,allowAirborne) then return nil,"destination_blocked" end
    return frame
end
local function transfer(player, actor, frame)
    local root=Root.Get(player)
    if not root or player.Character~=actor then return false,"character_unavailable" end
    Transfer.Apply(player,actor,root,frame)
    return true
end
function Service.Start()
    if started then return end
    started=true
    local folder=RS:WaitForChild("Game1Remotes")
    for _, spec in pairs(definitions) do
        if type(spec.presentation) == "table" and spec.presentation.castProp ~= nil then
            local ok, err = pcall(function()
                local visualConfig = require(skillsFolder:WaitForChild("SkillPresentationConfig"))
                local prop = visualConfig.CastProp(spec.presentation)
                if prop then require(script.Parent:WaitForChild("SkillCastVisualSource")).Publish(RS, prop.weaponSlug) end
            end)
            if not ok then warn("[game1][skills] cast visual source: " .. tostring(err)) end
        end
    end
    local request=Instance.new("RemoteEvent");request.Name="SkillRequest";request.Parent=folder
    local state=Instance.new("RemoteEvent");state.Name="SkillState";state.Parent=folder
    local snapshot=Instance.new("RemoteFunction");snapshot.Name="SkillSnapshot";snapshot.Parent=folder
    local casts=Cast.Create(function() return Workspace:GetServerTimeNow() end,task.delay,lookup,character,destination,transfer,
        function(player,packet) if player.Parent==Players then state:FireClient(player,packet) end end,
        function(actor) return actor:GetAttribute("SkillStunned") == true, tonumber(actor:GetAttribute("SkillStunEpoch")) or 0 end,
        function(player,actor,serial)
            local root = Root.Get(player)
            if not root or player.Character ~= actor or root.Anchored then return nil end
            return CastMovement.Acquire(actor, root, serial)
        end)
    local lifecycle={}
    local function watchCharacter(player, actor)
        local previous=lifecycle[player]
        if previous then for _, connection in ipairs(previous) do connection:Disconnect() end end
        local links={}
        lifecycle[player]=links
        local function check()
            if not Root.Get(player) or player.Character~=actor then casts.InvalidateCharacter(player,actor) end
        end
        table.insert(links,actor:GetAttributeChangedSignal("LifeState"):Connect(check))
        local function checkStun()
            casts.CheckStun(player,actor)
        end
        table.insert(links,actor:GetAttributeChangedSignal("SkillStunned"):Connect(checkStun))
        table.insert(links,actor:GetAttributeChangedSignal("SkillStunEpoch"):Connect(checkStun))
        local function watchHumanoid(humanoid)
            if humanoid:IsA("Humanoid") then
                table.insert(links,humanoid.Died:Connect(function() casts.InvalidateCharacter(player,actor) end))
            end
        end
        local humanoid=actor:FindFirstChildOfClass("Humanoid")
        if humanoid then watchHumanoid(humanoid) end
        table.insert(links,actor.ChildAdded:Connect(watchHumanoid))
    end
    local playerLinks={}
    local function watchPlayer(player)
        if playerLinks[player] then return end
        playerLinks[player]={player.CharacterAdded:Connect(function(actor) watchCharacter(player,actor) end),
            player.CharacterRemoving:Connect(function(actor) casts.InvalidateCharacter(player,actor) end)}
        if player.Character then watchCharacter(player,player.Character) end
    end
    Players.PlayerAdded:Connect(watchPlayer)
    for _, player in Players:GetPlayers() do watchPlayer(player) end
    local budgets={}
    local function allowed(player)
        local now=os.clock();local prior=budgets[player]
        if prior and now-prior<0.15 then return false end
        budgets[player]=now;return true
    end
    request.OnServerEvent:Connect(function(player,id,...)
        if not allowed(player) then
            state:FireClient(player,{status="failed",skillId=if type(id)=="string" and #id<=64 then id else "",
                serial=0,
                serverTime=Workspace:GetServerTimeNow(),reason="busy"})
            return
        end
        local ok,reason=casts.Request(player,id,...)
        if not ok then state:FireClient(player,{status="failed",skillId=if type(id)=="string" and #id<=64 then id else "",
            serial=0,serverTime=Workspace:GetServerTimeNow(),reason=reason}) end
    end)
    snapshot.OnServerInvoke=function(player)
        if not allowed(player) then return {ready=false,error="busy"} end
        local result=casts.Snapshot(player)
        result.ready=Catalog~=nil
        result.skills=table.clone(starterIds)
        return result
    end
    Players.PlayerRemoving:Connect(function(player)
        casts.Remove(player);budgets[player]=nil
        for _, connection in ipairs(lifecycle[player] or {}) do connection:Disconnect() end
        for _, connection in ipairs(playerLinks[player] or {}) do connection:Disconnect() end
        lifecycle[player],playerLinks[player]=nil,nil
    end)
end
return table.freeze(Service)
