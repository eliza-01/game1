--!strict
-- Explicit startup dependencies; keep the existing execution order.
-- Each require occurs inside Start, so a failed NPC module cannot suppress
-- later independent debug remotes or monster lifecycle startup.
local ServiceCatalog = {}
local RunService = game:GetService("RunService")
local function debugAccess()
    return require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
        :WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
end
local function publishedDebugEnabled(): boolean
    return debugAccess().ServerEnabled()
end
local function gameplayTestEnabled(): boolean
    return debugAccess().GameplayTestEnabled()
end

function ServiceCatalog.Build(root: Instance)
    local character = root:WaitForChild("character")
    local combat = root:WaitForChild("combat")
    local dev = root:WaitForChild("dev")
    local monster = root:WaitForChild("monster")
    local npc = root:WaitForChild("npc")
    local world = root:WaitForChild("world")
    local economy = require(root:WaitForChild("inventory"):WaitForChild("StudioEconomyMode"))
    local owned = economy.Enabled
    local inventoryOwnsEquipment = owned or economy.SessionOwned
    local socketsEnabled = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
        :WaitForChild("GameOptions")).WorldSocketsEnabled()
    if not socketsEnabled then warn("[game1][sockets] OFF · world socket services disabled for A/B") end

    return {
        {name = "PlayerLanguageService", critical = false, start = function()
            require(root:WaitForChild("localization"):WaitForChild("PlayerLanguageService")).Start()
        end},
        {name = "Game1AuthoringCleanupService", critical = false, start = function()
            require(world:WaitForChild("Game1AuthoringCleanupService")).Start()
        end},
        {name = "EnvironmentAssetService", critical = true, start = function()
            local EnvironmentAssetService = require(world:WaitForChild("EnvironmentAssetService"))
            EnvironmentAssetService.Start()
        end},
        {name = "TorchAudioSourceService", critical = false, dependsOn = {"EnvironmentAssetService"}, start = function()
            require(world:WaitForChild("TorchAudioSourceService")).Start()
        end},
        {name = "LocationLodTemplateService", critical = false, dependsOn = {"EnvironmentAssetService"}, start = function()
            require(world:WaitForChild("LocationLodTemplateService")).Start()
        end},
        {name = "LandscapeSwayService", critical = false, start = function()
            require(world:WaitForChild("LandscapeSwayService")).Start()
        end},
        {name = "PlotMarkerVisibilityService", critical = false, start = function()
            require(world:WaitForChild("PlotMarkerVisibilityService")).Start()
        end},
        {name = "HouseSocketService", critical = false, start = function()
            if socketsEnabled then require(world:WaitForChild("HouseSocketService")).Start() end
        end},
        {name = "LocationCampfireService", critical = false,
            dependsOn = {"EnvironmentAssetService", "HouseSocketService"}, start = function()
            if socketsEnabled then require(world:WaitForChild("LocationCampfireService")).Start() end
        end},
        {name = "WindmillDoorService", critical = false, dependsOn = {"EnvironmentAssetService"}, start = function()
            if socketsEnabled then require(world:WaitForChild("WindmillDoorService")).Start() end
        end},
        {name = "GateDoorService", critical = false, dependsOn = {"EnvironmentAssetService"}, start = function()
            require(world:WaitForChild("GateDoorService")).Start()
        end},
        {name = "EntityHitboxService", critical = true, start = function()
            local EntityHitboxService = require(combat:WaitForChild("EntityHitboxService"))
            EntityHitboxService.Start()
        end},
        {name = "WeaponBounceService", critical = false, start = function()
            local WeaponBounceService = require(combat:WaitForChild("WeaponBounceService"))
            WeaponBounceService.Start()
        end},
        {name = "HitEffectService", critical = false, start = function()
            require(combat:WaitForChild("HitEffectService")).Start()
        end},
        {name = "CombatFeedbackService", critical = false, start = function()
            require(combat:WaitForChild("CombatFeedbackService")).Start()
        end},
        {name = "BowHitscanService", critical = false, dependsOn = {"EntityHitboxService"}, start = function()
            require(combat:WaitForChild("BowHitscanService")).Start()
        end},
        {name = "ItemInventoryService", critical = false, start = function()
            require(root:WaitForChild("inventory"):WaitForChild("ItemInventoryService")).Start()
        end},
        {name = "GatheringService", critical = false, dependsOn = {"EnvironmentAssetService", "ItemInventoryService"}, start = function()
            if not owned then require(root:WaitForChild("gathering"):WaitForChild("GatheringService")).Start() end
        end},
        {name = "AttackService", critical = true, dependsOn = {"EntityHitboxService"}, start = function()
            require(combat:WaitForChild("AttackService")).Start()
        end},
        {name = "CharacterService", critical = true, dependsOn = {"EntityHitboxService", "AttackService"}, start = function()
            require(character:WaitForChild("CharacterService")).Start()
        end},
        {name = "EntranceService", critical = false, dependsOn = {"CharacterService"}, start = function()
            require(world:WaitForChild("EntranceService")).Start()
        end},
        {name = "VillagePortalService", critical = false, dependsOn = {"CharacterService"}, start = function()
            require(world:WaitForChild("VillagePortalService")).Start()
        end},
        {name = "FishingService", critical = false, dependsOn = {"CharacterService", "ItemInventoryService"}, start = function()
            if inventoryOwnsEquipment and not owned then require(root:WaitForChild("fishing"):WaitForChild("FishingService")).Start() end
        end},
        {name = "SkillService", critical = false, dependsOn = {"CharacterService"}, start = function()
            require(character:WaitForChild("SkillService")).Start()
        end},
        {name = "CharacterRegenerationService", critical = false, dependsOn = {"CharacterService"}, start = function()
            require(character:WaitForChild("CharacterRegenerationService")).Start()
        end},
        {name = "HomeRunService", critical = false, dependsOn = {"CharacterService"}, start = function()
            require(character:WaitForChild("HomeRunService")).Start()
        end},
        {name = "CombatContactEvents", critical = false, start = function()
            require(root:WaitForChild("audio"):WaitForChild("CombatContactEvents")).Start()
        end},
        {name = "MonsterSoundEvents", critical = false, start = function()
            require(root:WaitForChild("audio"):WaitForChild("MonsterSoundEvents")).Start()
        end},
        {name = "MonsterSpawnerService", critical = false, dependsOn = {"EntityHitboxService", "CharacterService"}, start = function()
            local MonsterSpawnerService = require(monster:WaitForChild("MonsterSpawnerService"))
            MonsterSpawnerService.Start()
        end},
        {name = "MonsterAIService", critical = false, dependsOn = {"MonsterSpawnerService"}, start = function()
            require(monster:WaitForChild("MonsterAIService")).Start()
        end},
        {name = "NpcSpawnerService", critical = false, dependsOn = {"EntityHitboxService", "CharacterService"}, start = function()
            require(npc:WaitForChild("NpcSpawnerService")).Start()
        end},
        {name = "PublishedDebugAccessService", critical = false, start = function()
            if publishedDebugEnabled() then require(dev:WaitForChild("PublishedDebugAccessService")).Start() end
        end},
        {name = "RuntimeAcceptanceService", critical = false, dependsOn = {"PublishedDebugAccessService"}, start = function()
            if publishedDebugEnabled() then require(dev:WaitForChild("RuntimeAcceptanceService")).Start() end
        end},
        {name = "CustomScalingDebugService", critical = false, start = function()
            if publishedDebugEnabled() then require(dev:WaitForChild("CustomScalingDebugService")).Start() end
        end},
        {name = "WeaponSelectionService", critical = false, dependsOn = {"CharacterService"}, start = function()
            if not inventoryOwnsEquipment then require(root:WaitForChild("weapon"):WaitForChild("WeaponSelectionService")).Start() end
        end},
        {name = "DevInventoryService", critical = false, dependsOn = {"WeaponSelectionService"}, start = function()
            if not inventoryOwnsEquipment then require(root:WaitForChild("weapon"):WaitForChild("WeaponSelectionService")).StartInventory() end
        end},
        {name = "TestLoadoutService", critical = false, dependsOn = {"CharacterService", "AttackService", "ItemInventoryService", "PublishedDebugAccessService"}, start = function()
            if publishedDebugEnabled() then
                local TestLoadoutService = require(dev:WaitForChild("TestLoadoutService"))
                TestLoadoutService.Start()
            end
        end},
        {name = "GameplayTestService", critical = false, dependsOn = {"CharacterService", "MonsterAIService", "PublishedDebugAccessService"}, start = function()
            if not owned and gameplayTestEnabled() then require(dev:WaitForChild("GameplayTestService")).Start() end
        end},
        {name = "GameplayAggroService", critical = false, dependsOn = {"GameplayTestService"}, start = function()
            if not owned and RunService:IsStudio() and gameplayTestEnabled() then require(dev:WaitForChild("GameplayAggroService")).Start() end
        end},
        {name = "HouseSocketDebugService", critical = false, dependsOn = {"HouseSocketService"}, start = function()
            if socketsEnabled and publishedDebugEnabled() then require(dev:WaitForChild("HouseSocketDebugService")).Start() end
        end},
        {name = "NetworkMotionDiagnosticService", critical = false, dependsOn = {"PublishedDebugAccessService"}, start = function()
            if publishedDebugEnabled() then require(dev:WaitForChild("NetworkMotionDiagnosticService")).Start() end
        end},
        {name = "CameraDebugService", critical = false, start = function()
            if publishedDebugEnabled() then require(dev:WaitForChild("CameraDebugService")).Start() end
        end},
        {name = "HealthUiDebugService", critical = false, start = function()
            if publishedDebugEnabled() then require(dev:WaitForChild("HealthUiDebugService")).Start() end
        end},
        {name = "EnchantPresetDebugService", critical = false, start = function()
            if game:GetService("RunService"):IsStudio() then require(dev:WaitForChild("EnchantPresetDebugService")).Start() end
        end},
        {name = "UiPresentationDebugService", critical = false, start = function()
            if publishedDebugEnabled() then require(dev:WaitForChild("UiPresentationDebugService")).Start() end
        end},
    }
end

return ServiceCatalog
