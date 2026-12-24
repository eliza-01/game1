-- One bounded, local burst for a confirmed upgrade receipt. No per-frame work.
local Debris=game:GetService("Debris")
local Celebration={}
local COLORS={
    Color3.fromRGB(255,215,100),Color3.fromRGB(255,105,150),Color3.fromRGB(104,218,255),
    Color3.fromRGB(149,255,140),Color3.fromRGB(191,133,255),Color3.fromRGB(255,155,78),
}
local function emitter(parent)
    local fx=Instance.new("ParticleEmitter")
    fx.Rate=0;fx.LockedToPart=false;fx.EmissionDirection=Enum.NormalId.Top
    fx.Parent=parent
    return fx
end
function Celebration.Show(character,success,presentation)
    local root=character and character:FindFirstChild("RootCollider")
    if not root or not root:IsA("BasePart") then return end
    local attachment=Instance.new("Attachment")
    attachment.Name="WeaponUpgradeBurst"
    attachment.Position=Vector3.new(0,if success then presentation.fireworkHeight or 6 else 4,0)
    attachment.Parent=root
    if success then
        local total=presentation.fireworkParticles
        local seconds=presentation.fireworkSeconds
        local count=#COLORS
        for i,color in ipairs(COLORS)do
            local amount=math.floor(total/count)+(if i<=total%count then 1 else 0)
            if amount==0 then continue end
            local fx=emitter(attachment)
            fx.Name="UpgradeStar"..i
            fx.Texture="rbxasset://textures/particles/sparkles_main.dds"
            fx.Color=ColorSequence.new(color,color:Lerp(Color3.new(1,1,1),.2))
            fx.LightEmission=.85;fx.Lifetime=NumberRange.new(seconds*.70,seconds)
            fx.SpreadAngle=Vector2.new(100,100)
            fx.Speed=NumberRange.new(5,9);fx.Acceleration=Vector3.new(0,-4.5,0)
            fx.Size=NumberSequence.new({NumberSequenceKeypoint.new(0,.35),NumberSequenceKeypoint.new(.3,.55),NumberSequenceKeypoint.new(1,0)})
            fx.Transparency=NumberSequence.new({NumberSequenceKeypoint.new(0,0),NumberSequenceKeypoint.new(.75,.15),NumberSequenceKeypoint.new(1,1)})
            fx:Emit(amount)
        end
        Debris:AddItem(attachment,seconds+.1)
    else
        local fx=emitter(attachment)
        fx.SpreadAngle=Vector2.new(180,180)
        fx.Texture="rbxasset://textures/particles/smoke_main.dds"
        fx.Color=ColorSequence.new(Color3.fromRGB(125,125,125),Color3.fromRGB(70,70,70))
        fx.Lifetime=NumberRange.new(presentation.smokeSeconds);fx.Speed=NumberRange.new(1.5,3)
        fx.Acceleration=Vector3.new(0,.6,0)
        fx.Size=NumberSequence.new({NumberSequenceKeypoint.new(0,.65),NumberSequenceKeypoint.new(.4,2.1),NumberSequenceKeypoint.new(1,3)})
        fx.Transparency=NumberSequence.new({NumberSequenceKeypoint.new(0,.15),NumberSequenceKeypoint.new(.6,.5),NumberSequenceKeypoint.new(1,1)})
        fx:Emit(presentation.smokeParticles)
        Debris:AddItem(attachment,presentation.smokeSeconds+.1)
    end
end
return table.freeze(Celebration)
