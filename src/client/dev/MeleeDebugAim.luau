-- Read-only preview of the same current reticle sample and sector limits used
-- by the server. Not an acknowledgement of the last server HitEnd packet.
local RS = game:GetService("ReplicatedStorage")
local Combat = RS:WaitForChild("Game1Shared"):WaitForChild("combat")
local Config = require(Combat:WaitForChild("AttackConfig"))
local AttackAimGeometry = require(Combat:WaitForChild("AttackAimGeometry"))
local Facing = require(Combat:WaitForChild("MeleeMovingFacing"))
local CameraController = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CameraController"))

local DebugAim = {}

function DebugAim.Sample(character, root)
    local aimOrigin, aimDirection = CameraController.GetAimRay()
    aimOrigin, aimDirection = AttackAimGeometry.Normalize(root.Position, aimOrigin, aimDirection)
    local facing = Facing.Resolve(root.CFrame.LookVector, aimDirection)
    local reach = math.clamp(tonumber(character:GetAttribute("AttackRadius")) or Config.Range, 1, Config.MaxAimDistance)
    local arc = math.clamp(tonumber(character:GetAttribute("MeleeArcAngle")) or Config.MeleeDefaultArcAngle, 1, 360)
    local halfHeight = math.max(1.5, root.Size.Y * 0.5) + Config.MeleeVerticalPadding
    return facing, reach, arc, halfHeight, aimOrigin, aimDirection
end

return table.freeze(DebugAim)
