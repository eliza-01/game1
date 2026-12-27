local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local PublishedDebugAccess = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local CharacterShared = Shared:WaitForChild("character")
local CombatShared = Shared:WaitForChild("combat")
local AttackConfig = require(CombatShared:WaitForChild("AttackConfig"))
local CharacterRegistry = require(CharacterShared:WaitForChild("CharacterRegistry"))

local CharacterService = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CharacterService"))
local WeaponEquipService = require(script.Parent.Parent:WaitForChild("weapon"):WaitForChild("WeaponEquipService"))

local BowAmmo = require(script.Parent:WaitForChild("BowTestAmmo"))
local Inventory = script.Parent.Parent:WaitForChild("inventory")
local Economy = require(Inventory:WaitForChild("StudioEconomyMode"))
local Session = require(Inventory:WaitForChild("OwnedInventorySession"))
local TestLoadoutService = {}
local started = false

local function ensureRemoteFolder(): Folder
    local folder = ReplicatedStorage:FindFirstChild("Game1Remotes")
    if folder and folder:IsA("Folder") then
        return folder
    end
    if folder then
        folder:Destroy()
    end
    folder = Instance.new("Folder")
    folder.Name = "Game1Remotes"
    folder.Parent = ReplicatedStorage
    return folder
end

local function ensureRemoteFunction(parent: Instance, name: string): RemoteFunction
    local current = parent:FindFirstChild(name)
    if current and current:IsA("RemoteFunction") then
        return current
    end
    if current then
        current:Destroy()
    end
    local remote = Instance.new("RemoteFunction")
    remote.Name = name
    remote.Parent = parent
    return remote
end

local function characterLabel(row: any): string
    local displayName = tostring(row.displayName or row.id or "")
    local identity = string.format("%s / %s", tostring(row.race or "?"), tostring(row.gender or "?"))
    if displayName == "" then
        return identity
    end
    return displayName .. " · " .. identity
end

local function availableCharacters()
    local rows = {}
    for _, row in ipairs(CharacterService.ListAvailable()) do
        table.insert(rows, {
            id = tostring(row.id or ""),
            label = characterLabel(row),
            race = tostring(row.race or ""),
            gender = tostring(row.gender or ""),
        })
    end
    table.sort(rows, function(left, right)
        return left.label < right.label
    end)
    return rows
end

local function availableWeapons()
    local rows = {
        {
            slug = "",
            label = "Unarmed / Hands",
            weaponType = "hands",
            rarity = "",
            attackRadiusStuds = AttackConfig.Range,
            meleeArcAngleDegrees = AttackConfig.MeleeDefaultArcAngle,
            synthetic = true,
        },
    }
    for _, row in ipairs(WeaponEquipService.ListAvailable()) do
        local label = tostring(row.nameEn or row.slug)
        local russian = tostring(row.nameRu or "")
        if russian ~= "" then
            label ..= " / " .. russian
        end
        table.insert(rows, {
            slug = tostring(row.slug or ""),
            label = label,
            weaponType = tostring(row.weaponType or ""),
            rarity = tostring(row.rarity or ""),
            attackRadiusStuds = tonumber(row.attackRadiusStuds) or AttackConfig.Range,
            meleeArcAngleDegrees = tonumber(row.meleeArcAngleDegrees) or AttackConfig.MeleeDefaultArcAngle,
            synthetic = false,
        })
    end
    return rows
end

local function buildCatalog(player: Player)
    if not PublishedDebugAccess.ServerAllowed(player) then return {ok=false, error="Developer debug access denied"} end
    local weapons = availableWeapons()
    local categoriesSeen = { hands = true }
    for _, row in ipairs(weapons) do
        categoriesSeen[tostring(row.weaponType or "hands")] = true
    end
    local categories = {}
    for category in pairs(categoriesSeen) do
        table.insert(categories, category)
    end
    table.sort(categories, function(left, right)
        if left == "hands" then
            return true
        end
        if right == "hands" then
            return false
        end
        return left < right
    end)

    local selectedArchetype = tostring(player:GetAttribute("SelectedCharacterArchetype") or "")
    if selectedArchetype == "" then
        selectedArchetype = tostring((if RunService:IsStudio() then CharacterRegistry.studioAdminArchetypeId or CharacterRegistry.defaultArchetypeId else CharacterRegistry.defaultArchetypeId) or "")
    end
    local character = player.Character
    -- The equipped runtime model is authoritative, even for Hands. Saved
    -- selections are merely pending preferences for the next Accept Loadout.
    local selectedWeaponSlug = if character then
        tostring(character:GetAttribute("EquippedWeaponSlug") or "")
        else tostring(player:GetAttribute("SelectedWeaponSlug") or "")

    return {
        characters = availableCharacters(),
        inventoryOwned = Economy.Enabled or Economy.SessionOwned,
        categories = categories,
        categoryLabels = {
            hands = "Hands",
            dagger = "Dagger",
            sword = "Sword",
            bigsword = "Bigsword",
            dualswords = "Dualswords",
            bow = "Bow",
        },
        weapons = weapons,
        selectedArchetype = if character then tostring(character:GetAttribute("CharacterArchetype") or selectedArchetype) else selectedArchetype,
        selectedWeaponSlug = selectedWeaponSlug,
        actualAttackRadiusStuds = character and tonumber(character:GetAttribute("AttackRadius")) or nil,
        radiusOverridden = tonumber(player:GetAttribute("Game1TestAttackRadiusOverride")) ~= nil,
        actualMeleeArcAngleDegrees = character and tonumber(character:GetAttribute("MeleeArcAngle")) or nil,
    }
end

-- Both debug controls write the same authoritative attributes as equipment.
-- Radius keeps its existing session override; arc is scoped to the current
-- equipment state and is reset naturally by Equip / Unequip / Respawn.
local RADIUS = {
    attribute = "AttackRadius", field = "attackRadiusStuds", default = AttackConfig.Range,
    maximum = AttackConfig.MaxAimDistance, label = "attack radius",
    persistentAttribute = "Game1TestAttackRadiusOverride",
}
local ARC = {
    attribute = "MeleeArcAngle", field = "meleeArcAngleDegrees", default = AttackConfig.MeleeDefaultArcAngle,
    maximum = 360, label = "attack arc",
}

local function weaponGeometryDefault(character: Model, spec: any): number
    local slug = string.lower(tostring(character:GetAttribute("EquippedWeaponSlug") or ""))
    local row = WeaponEquipService.GetAvailable(slug)
    return math.clamp(tonumber(row and row[spec.field]) or spec.default, 1, spec.maximum)
end

local function setTestGeometry(player: Player, value: any, spec: any, expectedCharacter: any?, expectedSlug: any?)
    if not PublishedDebugAccess.ServerAllowed(player) then return {ok=false, error="Developer debug access denied"} end
    local character = player.Character
    if not character then return {ok=false, error="character is not spawned"} end
    if player:GetAttribute("Game1GameplayTestActive") == true then return {ok=false,error="Use Gameplay Test"} end
    if spec == ARC and (character ~= expectedCharacter or tostring(character:GetAttribute("EquippedWeaponSlug") or "") ~= expectedSlug) then
        return {ok=false, error="equipment changed; retry with current weapon"}
    end
    local reset = value == nil or value == false or value == "default"
    local numeric
    if reset then
        numeric = weaponGeometryDefault(character, spec)
    else
        numeric = tonumber(value)
        if numeric == nil or numeric ~= numeric or math.abs(numeric) == math.huge then
            return {ok=false, error=spec.label .. " must be a finite number"}
        end
        numeric = math.clamp(numeric, 1, spec.maximum)
    end
    if spec.persistentAttribute then
        if reset then
            player:SetAttribute(spec.persistentAttribute, nil)
        else
            player:SetAttribute(spec.persistentAttribute, numeric)
        end
    end
    character:SetAttribute(spec.attribute, numeric)
    return {ok=true, [spec.field]=numeric, overridden=not reset}
end

local function setTestAttackRadius(player: Player, value: any)
    return setTestGeometry(player, value, RADIUS)
end

local function setTestAttackArc(player: Player, value: any, expectedCharacter: any?, expectedSlug: any?)
    return setTestGeometry(player, value, ARC, expectedCharacter, expectedSlug)
end

local function applyLoadout(player: Player, archetypeValue: any, weaponSlugValue: any)
    if not PublishedDebugAccess.ServerAllowed(player) then return {ok=false, error="Developer debug access denied"} end
    if player:GetAttribute("Game1GameplayTestActive") == true then return {ok=false,error="Use Gameplay Test"} end
    local archetype = string.lower(tostring(archetypeValue or ""))
    local weaponSlug = string.lower(tostring(weaponSlugValue or ""))
    if archetype == "" or not CharacterService.IsAvailable(archetype) then
        return { ok = false, error = "selected character archetype is not available" }
    end
    if weaponSlug ~= "" and not WeaponEquipService.GetAvailable(weaponSlug) then
        return { ok = false, error = "selected weapon is not registered" }
    end

    if Economy.Enabled or Economy.SessionOwned then
        local character=player.Character
        if not character or not character.Parent or character:GetAttribute("LifeState")~="Alive"
            or character:GetAttribute("AttackEndsAt")~=nil or player:GetAttribute("CharacterCreationPending")==true then
            return {ok=false,error="character_unavailable"}
        end
        if character:GetAttribute("CharacterArchetype")~=archetype then
            return {ok=false,error="Select another character through the character menu"}
        end
        local accepted,reason
        if Economy.Enabled then
            accepted,reason=require(Inventory:WaitForChild("StudioOwnedInventory")).EquipWeaponByModel(player,character,weaponSlug)
        else
            local items=require(Inventory:WaitForChild("ItemInventoryService"))
            local expected=character:GetAttribute("EquippedItemInstanceId")
            local id=""
            if weaponSlug~="" then
                local snapshot,problem=items.RespawnSnapshot(player,character)
                if not snapshot then return {ok=false,error=problem} end
                id=Session.WeaponInstanceForModel(snapshot,weaponSlug,expected)
                if not id then return {ok=false,error="item_not_owned"} end
            end
            accepted,reason=items.EquipOwnedItem(player,character,id,expected)
        end
        if not accepted then return {ok=false,error=reason} end
        local override=tonumber(player:GetAttribute("Game1TestAttackRadiusOverride"))
        if override then character:SetAttribute("AttackRadius",math.clamp(override,1,AttackConfig.MaxAimDistance)) end
        return {ok=true,archetype=archetype,weaponSlug=weaponSlug,
            weaponType=tostring(character:GetAttribute("EquippedWeaponType") or "hands"),
            animationSet=tostring(character:GetAttribute("AnimationWeaponSet") or "hands"),
            attackRadiusStuds=tonumber(character:GetAttribute("AttackRadius")) or AttackConfig.Range,
            meleeArcAngleDegrees=tonumber(character:GetAttribute("MeleeArcAngle")) or AttackConfig.MeleeDefaultArcAngle}
    end

    player:SetAttribute("SelectedWeaponSlug", weaponSlug)
    local character = CharacterService.Respawn(player, archetype)
    if not character then
        return { ok = false, error = "failed to spawn selected character archetype" }
    end

    local equipped = true
    local equipError = nil
    if weaponSlug == "" then
        WeaponEquipService.Unequip(character)
    else
        equipped, equipError = WeaponEquipService.Equip(character, weaponSlug)
    end
    if not equipped then
        return { ok = false, error = equipError or "failed to equip selected weapon" }
    end

    local radiusOverride = tonumber(player:GetAttribute("Game1TestAttackRadiusOverride"))
    if radiusOverride ~= nil then
        character:SetAttribute("AttackRadius", math.clamp(radiusOverride, 1, AttackConfig.MaxAimDistance))
    end
    character:SetAttribute("WeaponLoadoutSource", "studio-test")
    player:SetAttribute("Game1TestLoadoutActive", true)
    BowAmmo.BindLoadout(player, character, true)
    return {
        ok = true,
        archetype = archetype,
        weaponSlug = weaponSlug,
        weaponType = tostring(character:GetAttribute("EquippedWeaponType") or "hands"),
        animationSet = tostring(character:GetAttribute("AnimationWeaponSet") or "hands"),
        attackRadiusStuds = tonumber(character:GetAttribute("AttackRadius")) or AttackConfig.Range,
        meleeArcAngleDegrees = tonumber(character:GetAttribute("MeleeArcAngle")) or AttackConfig.MeleeDefaultArcAngle,
    }
end

local function bindPlayer(player: Player)
    player.CharacterAdded:Connect(function(character)
        task.defer(function()
            if not PublishedDebugAccess.ServerAllowed(player) or player.Parent ~= Players or player.Character ~= character then
                return
            end
            if player:GetAttribute("Game1GameplayTestActive") == true then return end
            if player:GetAttribute("Game1TestLoadoutActive") ~= true then
                return
            end
            local weaponSlug = string.lower(tostring(player:GetAttribute("SelectedWeaponSlug") or ""))
            if weaponSlug == "" then
                WeaponEquipService.Unequip(character)
                character:SetAttribute("WeaponLoadoutSource", "studio-test")
                BowAmmo.BindLoadout(player, character, false)
                local radiusOverride = tonumber(player:GetAttribute("Game1TestAttackRadiusOverride"))
                if radiusOverride ~= nil then
                    character:SetAttribute("AttackRadius", math.clamp(radiusOverride, 1, AttackConfig.MaxAimDistance))
                end
                return
            end
            local ok, reason = WeaponEquipService.Equip(character, weaponSlug)
            if ok then
                character:SetAttribute("WeaponLoadoutSource", "studio-test")
                BowAmmo.BindLoadout(player, character, false)
                local radiusOverride = tonumber(player:GetAttribute("Game1TestAttackRadiusOverride"))
                if radiusOverride ~= nil then
                    character:SetAttribute("AttackRadius", math.clamp(radiusOverride, 1, AttackConfig.MaxAimDistance))
                end
            else
                warn("[game1][test-loadout] " .. tostring(reason))
            end
        end)
    end)
end

function TestLoadoutService.Start()
    if started or not PublishedDebugAccess.ServerEnabled() then
        return
    end
    started = true

    local remotes = ensureRemoteFolder()
    local catalog = ensureRemoteFunction(remotes, "GetTestLoadoutCatalog")
    local apply = ensureRemoteFunction(remotes, "ApplyTestLoadout")
    local radius = ensureRemoteFunction(remotes, "SetTestAttackRadius")
    local arc = ensureRemoteFunction(remotes, "SetTestAttackArc")
    catalog.OnServerInvoke = buildCatalog
    apply.OnServerInvoke = applyLoadout
    radius.OnServerInvoke = setTestAttackRadius
    arc.OnServerInvoke = setTestAttackArc

    -- Only legacy non-owned testing may restore its transient model loadout.
    if not Economy.Enabled and not Economy.SessionOwned then
        Players.PlayerAdded:Connect(bindPlayer)
        for _, player in ipairs(Players:GetPlayers()) do bindPlayer(player) end
    end
end

return table.freeze(TestLoadoutService)
