--!strict
-- Resolve an empty plot only after the caller validates current ownership and no house.
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local World = Shared:WaitForChild("world")
local PlotVolume = require(World:WaitForChild("PlotVolumeContract"))
local Orientation = require(World:WaitForChild("HouseSpawnOrientation"))
local Config = require(Shared:WaitForChild("character"):WaitForChild("CharacterConfig"))

local Arrival = {}
local EDGE_EPSILON = 0.02

local function contains(volume: BasePart, point: Vector3): boolean
    local offset = volume.CFrame:PointToObjectSpace(point)
    local half = volume.Size / 2
    return math.abs(offset.X) <= half.X + EDGE_EPSILON
        and math.abs(offset.Y) <= half.Y + EDGE_EPSILON
        and math.abs(offset.Z) <= half.Z + EDGE_EPSILON
end

function Arrival.Resolve(folder: Instance?): (CFrame?, string?, boolean?)
    local volume = PlotVolume.Volume(folder, Workspace)
    if not volume or not folder then return nil, "destination_unavailable" end
    local marker: BasePart? = nil
    for _, child in folder:GetChildren() do
        if child.Name == "plot_spawn_01" then
            if marker then return nil, "destination_ambiguous" end
            if not child:IsA("BasePart") then return nil, "destination_unavailable" end
            marker = child
        end
    end
    if marker then
        if not contains(volume, marker.Position) then return nil, "destination_blocked" end
        return Orientation.Upright(marker.CFrame, false, Config.RootAnchorOffset)
    end

    -- Fall naturally from the authored volume center. No floor probe or Y offset.
    return Orientation.Upright(volume.CFrame, false, 0), nil, true
end

return table.freeze(Arrival)
