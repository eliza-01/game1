--!strict
-- Both heat sources use authored server volume/lease contracts.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local World = Shared:WaitForChild("world")
local Volumes = require(World:WaitForChild("SocketVolumeBindings"))
local Geometry = require(World:WaitForChild("SocketVolumeGeometry"))
local Plot = require(World:WaitForChild("PlotVolumeContract"))
local SpatialRoot = require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Arrival = require(script.Parent:WaitForChild("ArrivalPlots"))
local Access = {}

function Access.Check(player: Player, model: Model, socket: Attachment, kind: string): string?
    local key = if kind == "campfire" then "fire_socket" else "fireplace_01_socket"
    if not model:IsDescendantOf(Workspace) or not socket:IsDescendantOf(model) or socket.Name ~= key then
        return "invalid_source"
    end
    local root = SpatialRoot.Get(player)
    if player.Parent ~= Players or not root then return "out_of_range" end
    local row = Volumes.Resolve(model, key)
    if not row or row.anchor ~= socket then return "invalid_source" end
    local activation, size = Volumes.Activation(row)
    if not activation or not Geometry.Contains(activation, size, root.Position) or not Volumes.Use(row, root.Position) then
        return "out_of_range"
    end

    local plot = Volumes.PlotFolder(model)
    if plot then
        local index = Plot.FolderIndex(plot, Workspace)
        if not index or Arrival.OwnedIndex(player) ~= index
            or (kind == "house" and model:GetAttribute("Game1PlotIndex") ~= index) then return "not_owner" end
    elseif kind == "house" then
        -- A reusable template, unleased studio preview, or loose house is not an owned hearth.
        return "not_owner"
    end
    return nil
end

return table.freeze(Access)
