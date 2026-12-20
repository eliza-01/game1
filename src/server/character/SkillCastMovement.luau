--!strict
-- Cast-owned horizontal hold. Gravity, facing and other movement effects keep their owners.
local CastMovement = {}
function CastMovement.Acquire(actor: Model, root: BasePart, serial: number): () -> ()
    local attachment = Instance.new("Attachment")
    attachment.Name = "Game1SkillCastAttachment"
    attachment.Parent = root

    local hold = Instance.new("LinearVelocity")
    hold.Name = "Game1SkillCastHold"
    hold.Attachment0 = attachment
    hold.RelativeTo = Enum.ActuatorRelativeTo.World
    hold.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
    hold.PrimaryTangentAxis = Vector3.xAxis
    hold.SecondaryTangentAxis = Vector3.zAxis
    hold.PlaneVelocity = Vector2.zero
    hold.ForceLimitsEnabled = false
    hold.Parent = root
    local velocity = root.AssemblyLinearVelocity
    root.AssemblyLinearVelocity = Vector3.new(0, velocity.Y, 0)
    actor:SetAttribute("SkillCastMovementSerial", serial)

    return function()
        hold:Destroy()
        attachment:Destroy()
        if actor:GetAttribute("SkillCastMovementSerial") == serial then
            actor:SetAttribute("SkillCastMovementSerial", nil)
        end
    end
end
return table.freeze(CastMovement)
