-- A measured strike origin in the direction of the locked target, collapsed to
-- the root-to-root limit used by all existing AI distance checks. No live bones
-- or yaw sampling. Only a pinned model/strike/marker can use a calibrated profile.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Timelines = require(Shared:WaitForChild("combat"):WaitForChild("AttackTimelineData"))

local Origin = {}
local profiles = table.freeze({
    wolf_01 = table.freeze({
        modelAssetId = "102787795073008",
        clipId = "monster__wolf_01__attack__01",
        animationAssetId = "126371842690064",
        hitFraction = 0.47752808988764045,
        -- Forward reach of the muzzle at Hit in root-local studs, from the
        -- saved rest rig and the two authored keyframes flanking the marker.
        forwardAtHit = 9.0,
        -- Allow the target's body depth and a small tolerance, not another full range.
        targetCenterAllowance = 1.75,
        referenceRootReach = 10,
    }),
})

function Origin.Apply(model: Model, resolved: any)
    if resolved.kind ~= "Monster" or resolved.stub
        or model:GetAttribute("MonsterCombatType") ~= "melee" then return end
    local definition = resolved.definition
    local profile = profiles[definition.slug]
    if not profile or tostring(definition.modelAssetId) ~= profile.modelAssetId
        or resolved.template:GetScale() ~= 1 then return end
    local animationProfile = resolved.profile
    local attacks = animationProfile and animationProfile.slots and animationProfile.slots.attack
    local attack = attacks and attacks[1]
    if not attack or #attacks ~= 1 or attack.clipId ~= profile.clipId
        or tostring(attack.assetId) ~= profile.animationAssetId then return end
    local timeline = Timelines[profile.clipId]
    local hit = timeline and timeline.events and timeline.events.Hit
    if not hit or type(hit.normalizedTime) ~= "number"
        or math.abs(hit.normalizedTime - profile.hitFraction) > 0.00001 then return end
    local authored = model:GetAttribute("MonsterAuthoredAttackRadius")
    if type(authored) ~= "number" then return end
    -- Preserve authoring changes in studs relative to the calibrated baseline.
    -- The label remains the authored value; the live radius is precomputed once.
    model:SetAttribute("MonsterAttackRadius",
        authored + (profile.forwardAtHit + profile.targetCenterAllowance - profile.referenceRootReach))
end

return table.freeze(Origin)
