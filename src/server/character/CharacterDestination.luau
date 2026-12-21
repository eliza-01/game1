-- Canonical world destinations for live teleport and revival.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Config = require(Shared:WaitForChild("character"):WaitForChild("CharacterConfig"))
local Orientation = require(Shared:WaitForChild("world"):WaitForChild("HouseSpawnOrientation"))
local World = script.Parent.Parent:WaitForChild("world")
local Arrival = require(World:WaitForChild("ArrivalPlots"))
local EmptyPlotArrival = require(World:WaitForChild("EmptyPlotArrival"))
local Clearance = require(script.Parent:WaitForChild("CharacterDestinationClearance"))
local Destination = {}
local LAND_SOCKET = "land_spawn_01_socket"

local function ownedPlot(player)
    local index = Arrival.OwnedIndex(player)
    local plots = Workspace:FindFirstChild("Plots")
    return index and plots and plots:FindFirstChild(string.format("%02d", index)), index
end

local function landFrame(folder, index)
    local houses = folder and folder:FindFirstChild("Houses")
    local target, hasHouse = nil, false
    if houses then
        for _, house in houses:GetChildren() do
            if house:IsA("Model") and house:GetAttribute("Game1PlotIndex") == index
                and house:GetAttribute("Game1SettlementDecoration") ~= true then
                hasHouse = true
                for _, node in house:GetDescendants() do
                    if node.Name == LAND_SOCKET and (node:IsA("Bone") or node:IsA("Attachment")) then
                        if target then return nil, "destination_ambiguous", true end
                        target = node
                    end
                end
            end
        end
    end
    if not target then return nil, "destination_unavailable", hasHouse end
    local isBone = target:IsA("Bone")
    local frame = Orientation.Upright(
        if isBone then target.TransformedWorldCFrame else target.WorldCFrame, isBone, Config.RootAnchorOffset
    )
    return frame, if frame then nil else "destination_unavailable", true
end

-- Ownership/socket availability is replicated separately from transient
-- clearance; a blocked landing must be checked again when the player chooses it.
function Destination.HasHome(player): boolean
    return landFrame(ownedPlot(player)) ~= nil
end

function Destination.WatchHome(player, update)
    local active, pending = true, false
    local links = {}
    local function clear()
        for _, link in ipairs(links) do link:Disconnect() end
        table.clear(links)
    end
    local function changed(instance)
        if pending or (not instance:IsA("Model") and instance.Name ~= "Houses" and instance.Name ~= LAND_SOCKET) then return end
        pending = true
        task.defer(function()
            pending = false
            if active then update(Destination.HasHome(player)) end
        end)
    end
    local function bind()
        clear()
        local folder = ownedPlot(player)
        if folder then
            table.insert(links, folder.DescendantAdded:Connect(changed))
            table.insert(links, folder.DescendantRemoving:Connect(changed))
            table.insert(links, folder.AncestryChanged:Connect(function()
                update(Destination.HasHome(player))
            end))
        end
        update(Destination.HasHome(player))
    end
    local lease = player:GetAttributeChangedSignal("Game1OwnedPlotIndex"):Connect(bind)
    bind()
    return function()
        active = false
        lease:Disconnect()
        clear()
    end
end

function Destination.Resolve(player, actor, mode): (CFrame?, string?)
    local frame
    local allowAirborne = false
    if mode == "square" then
        local spawn = Workspace:FindFirstChild("SpawnLocation")
        if not spawn or not spawn:IsA("SpawnLocation") or not spawn.Enabled then return nil, "destination_unavailable" end
        local _, yaw = spawn.CFrame:ToOrientation()
        frame = CFrame.new(spawn.Position + Vector3.new(0, spawn.Size.Y / 2 + Config.RootAnchorOffset + Config.SpawnClearance, 0))
            * CFrame.Angles(0, yaw, 0)
    elseif mode == "plot" or mode == "home" then
        local folder, index = ownedPlot(player)
        local land, problem, hasHouse = landFrame(folder, index)
        if land then return Clearance.ResolveLand(actor, land) end
        -- A house with a malformed socket never falls back to empty-plot arrival.
        -- Death respawn never uses the empty-plot fallback.
        if hasHouse or mode == "home" then return nil, problem end
        frame, problem, allowAirborne = EmptyPlotArrival.Resolve(folder)
        if not frame then return nil, problem or "destination_unavailable" end
    end
    if not frame then return nil, "destination_unavailable" end
    if not Clearance.IsClear(actor, frame, allowAirborne) then return nil, "destination_blocked" end
    return frame
end

return table.freeze(Destination)
