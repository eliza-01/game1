--!strict
-- Server-local plot assignments. Profile ownership and spawn position are separate.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local PlotVolume = require(Shared:WaitForChild("world"):WaitForChild("PlotVolumeContract"))
local StarterPlots = require(script.Parent:WaitForChild("StarterPlotRegistry"))
local Settlement = require(script.Parent:WaitForChild("ProceduralSettlement"))
local Keys = require(script.Parent:WaitForChild("HouseKeys"))

local Arrival = {}
local occupied: {[number]: Player} = {}
local assigned: {[Player]: number} = {}
local focuses: {[Player]: BasePart} = {}
local previews: {[Player]: Model} = {}

function Arrival.OwnedIndex(player: Player): number?
    local index = assigned[player]
    if index and occupied[index] == player and player:GetAttribute("Game1OwnedPlotIndex") == index then return index end
    return nil
end

local function plotVolume(index: number): (BasePart?, Instance?)
    local root = Workspace:FindFirstChild("Plots")
    local folder = root and root:FindFirstChild(string.format("%02d", index))
    return PlotVolume.Volume(folder, Workspace), folder
end

local function compatible(index: number, slug: string?, starterOnly: boolean?): boolean
    if starterOnly and not StarterPlots[index] then return false end
    return if slug then Settlement.CanPlace(index, slug) else StarterPlots[index] == true
end

-- Availability can change without invalidating the configured house. This
-- check deliberately ignores owners so an occupied plot never changes the house.
function Arrival.SupportsDebugHouse(slug: string): boolean
    for index = 1, 50 do
        if compatible(index, slug, true) and plotVolume(index) then return true end
    end
    return false
end

local function available(index: number, slug: string?, starterOnly: boolean?): BasePart?
    if occupied[index] or not compatible(index, slug, starterOnly) then return nil end
    local volume, folder = plotVolume(index)
    if not volume or not folder then return nil end
    local houses = folder:FindFirstChild("Houses")
    if houses then
        if not houses:IsA("Folder") then return nil end
        for _, child in houses:GetChildren() do
            if not Settlement.IsDecoration(index, child) then return nil end
        end
    end
    return volume
end

function Arrival.List(slug: string?, starterOnly: boolean?): {number}
    local indices = {}
    for index = 1, 50 do
        if available(index, slug, starterOnly) then table.insert(indices, index) end
    end
    table.sort(indices)
    return indices
end

function Arrival.ClearView(player: Player)
    if previews[player] then previews[player]:Destroy(); previews[player] = nil end
    local volume = focuses[player]
    focuses[player] = nil
    if volume then
        local ok, reason = pcall(player.RemoveReplicationFocus, player, volume)
        if not ok and player.Parent then warn("[game1][arrival] focus cleanup: " .. tostring(reason)) end
    end
end

function Arrival.View(player: Player, index: number, slug: string?, starterOnly: boolean?): BasePart?
    local volume = available(index, slug, starterOnly)
    if not volume then return nil end
    if Workspace.StreamingEnabled and focuses[player] ~= volume then
        Arrival.ClearView(player)
        player:AddReplicationFocus(volume)
        focuses[player] = volume
    end
    if slug then
        if previews[player] then previews[player]:Destroy(); previews[player] = nil end
        local gui = player:FindFirstChildOfClass("PlayerGui")
        local preview = gui and Settlement.Build(index, slug)
        if preview then
            preview.Name = "Game1ArrivalHousePreview"
            previews[player] = preview
            preview.Parent = gui
        end
    end
    return volume
end

function Arrival.Reserve(player: Player, index: number, slug: string?, starterOnly: boolean?): boolean
    if assigned[player] or not available(index, slug, starterOnly) then return false end
    occupied[index] = player
    assigned[player] = index
    return true
end

function Arrival.Confirm(player: Player, slug: string?)
    local index = assigned[player]
    if not index then return end
    Settlement.RemoveDecoration(index)
    if slug then
        local house = Settlement.PlaceOwned(index, slug)
        if house then
            Keys.Grant(player, house, true, true)
        else
            warn("[game1][arrival] could not place owned house " .. slug)
        end
    end
    player:SetAttribute("Game1OwnedPlotIndex", index)
    Arrival.ClearView(player)
end

function Arrival.Release(player: Player)
    Keys.Clear(player)
    local index = assigned[player]
    if index then
        occupied[index] = nil
        assigned[player] = nil
        player:SetAttribute("Game1OwnedPlotIndex", nil)
        Settlement.Fill(index)
    end
    Arrival.ClearView(player)
end

Arrival.Start = Settlement.Start
return table.freeze(Arrival)
