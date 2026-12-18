--!strict
-- Shared server-side XP projection for persistent and transient progression.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Balance = require(Shared:WaitForChild("balance"):WaitForChild("Balance"))
local Stats = require(script.Parent:WaitForChild("CharacterStatsService"))
local Feedback = require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("CombatFeedbackService"))
local Healing = require(script.Parent:WaitForChild("CharacterHealing"))
local Rewards = require(script.Parent.Parent:WaitForChild("inventory"):WaitForChild("RewardReceipts"))
local View = {}
function View.Publish(character: Model, xp: number, gold: number, earned: boolean?, goldFromItems: boolean?)
    local previousGold = tonumber(character:GetAttribute("Gold"))
    local previousLevel = tonumber(character:GetAttribute("Level")) or 1
    local previousHP = tonumber(character:GetAttribute("MaxHP")) or 0
    local previousATK = tonumber(character:GetAttribute("Damage")) or 0
    local level = Balance.LevelForXP(xp)
    character:SetAttribute("XP", xp)
    character:SetAttribute("Gold", gold)
    character:SetAttribute("XPIntoLevel", xp - Balance.Threshold(level))
    character:SetAttribute("XPNext", Balance.Level(level).xpNext)
    if character:GetAttribute("Level") ~= level then Stats.SetProgressionLevel(character, level) end
    if earned == true and goldFromItems ~= true and previousGold ~= nil and gold > previousGold then
        Rewards.Gold(character, gold - previousGold)
    end
    if earned == true and level > previousLevel then
        -- Restore to the resolved maximum (gear and buffs included), only on earned level-up.
        Healing.Restore(character, tonumber(character:GetAttribute("MaxHP")) or 0)
        Feedback.PublishLevelUp(character, level,
            (tonumber(character:GetAttribute("MaxHP")) or 0) - previousHP,
            (tonumber(character:GetAttribute("Damage")) or 0) - previousATK)
    end
end
return table.freeze(View)
