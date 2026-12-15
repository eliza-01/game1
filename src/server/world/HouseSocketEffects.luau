--!strict
-- Runtime-only chimney smoke. Chest assets use HouseChestService.
local Effects = {}

function Effects.StartSmoke(socket: Attachment): ParticleEmitter
    local emitter = Instance.new("ParticleEmitter")
    emitter.Name = "Game1ChimneySmoke"
    emitter.Rate = 12
    emitter.Acceleration = Vector3.new(0, 5, 0)
    emitter.Lifetime = NumberRange.new(2.7, 4.3)
    emitter.Speed = NumberRange.new(2, 4.5)
    emitter.SpreadAngle = Vector2.new(17, 17)
    emitter.Rotation = NumberRange.new(0, 360)
    emitter.RotSpeed = NumberRange.new(-15, 15)
    emitter.Size = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.7),
        NumberSequenceKeypoint.new(0.5, 1.9),
        NumberSequenceKeypoint.new(1, 3.1),
    })
    emitter.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.55),
        NumberSequenceKeypoint.new(0.65, 0.72),
        NumberSequenceKeypoint.new(1, 1),
    })
    emitter.Color = ColorSequence.new(Color3.fromRGB(128, 131, 135), Color3.fromRGB(186, 187, 190))
    emitter.LightEmission = 0
    emitter.Enabled = true
    emitter.Parent = socket
    return emitter
end

return table.freeze(Effects)
