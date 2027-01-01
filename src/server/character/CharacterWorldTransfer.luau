--!strict
-- Common completion of a destination already validated by its caller.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local WorldWarp = require(Shared:WaitForChild("character"):WaitForChild("CharacterWorldWarp"))
local PlayerSpatialIndex = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("PlayerSpatialIndex"))
local CameraSync = require(script.Parent:WaitForChild("CharacterCameraSync"))
local Transfer = {}
function Transfer.Apply(player: Player, character: Model, root: BasePart, targetFrame: CFrame, reason: string?)
    character:PivotTo(targetFrame)
    WorldWarp.Mark(character)
    PlayerSpatialIndex.Invalidate()
    local controller = character:FindFirstChildOfClass("ControllerManager")
    if controller then
        controller.MovingDirection = Vector3.zero
        controller.FacingDirection = targetFrame.LookVector
    end
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    CameraSync.Align(player, character, targetFrame, reason)
end
return table.freeze(Transfer)
