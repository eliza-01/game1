local Inventory = script.Parent.Parent:WaitForChild("inventory")
local StudioEconomyMode = require(Inventory:WaitForChild("StudioEconomyMode"))
local Profiles = require(script.Parent:WaitForChild("CharacterCreationProfileStore"))

local Profile = {}

function Profile.Prepare(player: Player, character: Model, firstWorldArrival: boolean?, testFrame: CFrame?): (boolean, any?)
    if testFrame then return true end

    if StudioEconomyMode.RosterOwned then
        local record = Profiles.Get(player)
        if not record then return false, "profile_missing" end
        local previous = player.Character
        local returningTest = previous and previous:GetAttribute("Game1GameplayTestOwner") == player.UserId
        if firstWorldArrival or returningTest then
            local items = require(Inventory:WaitForChild("ItemInventoryService"))
            local quests = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("NpcQuestRuntime"))
            local ran, ready, problem, change = pcall(items.PrepareProfile, player, character, returningTest)
            if not ran or not ready then return false, if ran then problem else ready end
            local questRan, questReady, questProblem = pcall(quests.PrepareProfile, player, character)
            if not questRan or not questReady then return false, if questRan then questProblem else questReady end
            return true, {inventory = items, change = change, quests = quests}
        end
        if not previous or previous:GetAttribute("Game1GameplayProfileId") ~= record.id then
            return false, "profile_changed"
        end
        character:SetAttribute("Game1GameplayProfileId", record.id)
    elseif firstWorldArrival and StudioEconomyMode.SessionOwned then
        local ok, service, change, reason = pcall(function()
            local module = Inventory:FindFirstChild("ItemInventoryService")
            if not module then return nil, nil, "inventory_unavailable" end
            local items = require(module)
            local grant, problem = items.PrepareStarter(player, character)
            return items, grant, problem
        end)
        if not ok or reason then
            warn("[game1][starter-items] " .. player.Name .. ": " .. tostring(if ok then reason else service))
        end
        if ok and change then return true, {inventory = service, change = change} end
    end
    return true
end

function Profile.BindStudioOwner(player: Player, character: Model)
    if StudioEconomyMode.Enabled then
        local _, profileId, persistent = Profiles.List(player)
        if persistent then StudioEconomyMode.Bind(character, player.UserId, profileId) end
    end
end

function Profile.Entered(player: Player, character: Model, handoff: any?)
    if not handoff then return end
    if handoff.quests then handoff.quests.ProfileEntered(player, character) end
    if handoff.change then
        local ok, reason = pcall(handoff.inventory.Notify, player, handoff.change, "starter")
        if not ok then warn("[game1][starter-items] notify: " .. tostring(reason)) end
    end
end

return table.freeze(Profile)
