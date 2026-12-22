local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = game:GetService("Players").LocalPlayer

local CombatFloatingText = require(script.Parent:WaitForChild("CombatFloatingText"))
local BowAmmo = require(script.Parent:WaitForChild("BowAmmoClient"))
local Ammo = require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("combat"):WaitForChild("WeaponAmmo"))

local LevelUpPresentation = require(script.Parent:WaitForChild("LevelUpPresentation"))
local LevelUpSound = require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("LevelUpSound"))

local CombatFeedbackController = {}
local started = false
local lastLevelUpSerial = 0

function CombatFeedbackController.Start()
    if started then
        return
    end
    started = true

    local remote = ReplicatedStorage:WaitForChild("Game1Remotes"):WaitForChild("CombatFeedback")
    if not remote:IsA("RemoteEvent") then
        return
    end

    LevelUpSound.Warm()
    remote.OnClientEvent:Connect(function(payload: any)
        if type(payload) ~= "table" then return end
        if payload.kind == "level-up" then
            local character, serial, level = player.Character, payload.serial, payload.level
            if not character or payload.target ~= character
                or type(level) ~= "number" or level < 1 or level % 1 ~= 0
                or type(serial) ~= "number" or serial <= lastLevelUpSerial or serial % 1 ~= 0 then return end
            lastLevelUpSerial = serial
            LevelUpPresentation.Show(payload)
            LevelUpSound.Play()
            return
        end
        if payload.kind == Ammo.Empty or payload.kind == Ammo.Unavailable then
            if payload.target == player.Character then BowAmmo.Notice(payload.kind) end
            return
        end
        if payload.kind == "miss" or payload.kind == "far" then
            if typeof(payload.position) == "Vector3" then
                if payload.kind == "far" then
                    CombatFloatingText.ShowFar(payload.target, payload.position)
                else
                    CombatFloatingText.ShowMiss(payload.target, payload.position)
                end
            end
            return
        end
        if payload.kind ~= "damage" then return end
        local position = payload.position
        local damage = tonumber(payload.damage)
        if typeof(position) ~= "Vector3" or not damage or damage < 0 then
            return
        end

        local critical = payload.critical == true
        CombatFloatingText.ShowDamage(
            payload.target,
            position,
            damage,
            tostring(payload.relation or "") == "incoming",
            critical
        )
        if critical then
            CombatFloatingText.ShowCritical(payload.target, position)
        end
        if payload.headshot == true then
            CombatFloatingText.ShowHeadshot(payload.target, position)
        end
    end)
end

return table.freeze(CombatFeedbackController)
