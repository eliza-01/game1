-- Wallet is a core HUD projection, not a dependency of combat or optional DEV.
-- Mount it independently: a yielding animation/audio/service startup cannot hide it.
task.spawn(function()
    local ok, err = pcall(function()
        local combat = assert(script:WaitForChild("combat", 10), "combat HUD folder missing")
        local wallet = assert(combat:WaitForChild("WalletHud", 10), "WalletHud missing")
        require(wallet).Start()
    end)
    if not ok then warn("[game1][wallet] startup failed: " .. tostring(err)) end
end)

task.spawn(function()
    local ok, err = pcall(function()
        require(script:WaitForChild("inventory"):WaitForChild("ItemInventoryFeedback")).Start()
    end)
    if not ok then warn("[game1][inventory] feedback startup: " .. tostring(err)) end
end)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
task.spawn(function()
    require(script:WaitForChild("npc"):WaitForChild("NpcDialogController")).Start()
end)
task.spawn(function()
    require(script:WaitForChild("npc"):WaitForChild("NpcBufferController")).Start()
end)
task.spawn(function()
    local npc = script:WaitForChild("npc")
    require(npc:WaitForChild("InteractionWindowRouter")).Start()
    require(npc:WaitForChild("ShopWindow")).Start()
end)

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
-- Language selection is mounted before the gameplay surfaces. It is optional
-- to gameplay boot and its preference load does not block movement or combat.
local LanguageState = require(script:WaitForChild("localization"):WaitForChild("LanguageState"))
LanguageState.Start()
require(script:WaitForChild("localization"):WaitForChild("LanguageMenuController")).Start()
local ProjectInfo = require(Shared:WaitForChild("ProjectInfo"))
local RuntimeVersion = require(Shared:WaitForChild("RuntimeVersion"))

local CharacterRoot = script:WaitForChild("character")
local CombatRoot = script:WaitForChild("combat")
local DevRoot = script:WaitForChild("dev")
local MovementController = require(CharacterRoot:WaitForChild("MovementController"))
local CameraController = require(CharacterRoot:WaitForChild("CameraController"))
local MobileInputController = require(CharacterRoot:WaitForChild("MobileInputController"))
local MnpcOverheadController = require(CombatRoot:WaitForChild("MnpcOverheadController"))
local PlayerHealthHudController = require(CombatRoot:WaitForChild("PlayerHealthHudController"))
local DeathRespawnController = require(CharacterRoot:WaitForChild("DeathRespawnController"))
local AnimationRoot = CharacterRoot:WaitForChild("animation")
local CharacterAnimationController = require(AnimationRoot:WaitForChild("CharacterAnimationController"))
local AttackController = require(CombatRoot:WaitForChild("AttackController"))
local HitEffectController = require(CombatRoot:WaitForChild("HitEffectController"))
local CombatFeedbackController = require(CombatRoot:WaitForChild("CombatFeedbackController"))
local WeaponBounceController = require(CombatRoot:WaitForChild("WeaponBounceController"))
local AimPoseController = require(CombatRoot:WaitForChild("AimPoseController"))
local WeaponRoot = script:WaitForChild("weapon")
task.spawn(function()
    local ok,err=pcall(function() require(WeaponRoot:WaitForChild("WeaponUpgradeFxController")).Start() end)
    if not ok then warn("[game1][upgrade-fx] "..tostring(err)) end
end)
-- Local Studio weapon FX experiment. Published places never start this preview.
if game:GetService("RunService"):IsStudio() then
    task.spawn(function()
        local ok,err=pcall(function()
            require(DevRoot:WaitForChild("WeaponFxDebugController")).Start(require(WeaponRoot:WaitForChild("WeaponFxPreview")))
        end)
        if not ok then warn("[game1][weapon-fx] preview unavailable: "..tostring(err)) end
    end)
end
local WeaponSelectionController = require(WeaponRoot:WaitForChild("WeaponSelectionController"))
local NpcWeaponVisibilityController = require(WeaponRoot:WaitForChild("NpcWeaponVisibilityController"))
local socketsEnabled = require(Shared:WaitForChild("GameOptions")).WorldSocketsEnabled()
local MonsterRoot = script:WaitForChild("monster")
local MonsterAttackLocomotionController = require(MonsterRoot:WaitForChild("MonsterAttackLocomotionController"))
local NpcAttackLocomotionController = require(script:WaitForChild("actor"):WaitForChild("NpcAttackLocomotionController"))

print(("[game1][client] %s v%s · runtime %s")
    :format(ProjectInfo.Name, ProjectInfo.Version, RuntimeVersion.Version))

MovementController.Start()
CharacterAnimationController.Start()
task.spawn(function()
    local ok, err = pcall(function()
        local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 20)
        if remotes then
            require(CharacterRoot:WaitForChild("SkillPresentation")).Start(
                game:GetService("Players").LocalPlayer, remotes, CharacterAnimationController)
        end
    end)
    if not ok then warn("[game1][skills] presentation startup: " .. tostring(err)) end
end)
require(AnimationRoot:WaitForChild("RemotePlayerAttackController")).Start()
require(AnimationRoot:WaitForChild("FaceAnimationController")).Start()
WeaponSelectionController.Start()
NpcWeaponVisibilityController.Start()
AimPoseController.Start()
CameraController.Start()
local portalSoundOk, portalSoundError = pcall(function() require(script:WaitForChild("audio"):WaitForChild("PortalSound")).Start() end)
if not portalSoundOk then warn("[game1][sounds] portal startup failed: " .. tostring(portalSoundError)) end
-- Character Creation camera shares CameraController, never replaces the game camera.
task.spawn(function()
    require(CharacterRoot:WaitForChild("CharacterCreationController")).Start()
end)
HitEffectController.Start()
require(MonsterRoot:WaitForChild("MonsterHomeRecallVisuals")).Start()
CombatFeedbackController.Start()
MonsterAttackLocomotionController.Start()
local soundOk, soundError = pcall(function() require(script:WaitForChild("audio"):WaitForChild("MonsterSoundController")).Start() end)
if not soundOk then warn("[game1][sounds] client startup failed: " .. tostring(soundError)) end
local clockOk,clockError=pcall(function()
    require(script:WaitForChild("world"):WaitForChild("DayNightController")).Start()
end)
if not clockOk then warn("[game1][day-night] "..tostring(clockError)) end
local envSoundOk,envSoundError=pcall(function() require(script:WaitForChild("audio"):WaitForChild("EnvironmentSoundController")).Start() end)
if not envSoundOk then warn("[game1][sounds] environment startup failed: "..tostring(envSoundError)) end
local waterSoundOk,waterSoundError=pcall(function() require(script:WaitForChild("audio"):WaitForChild("WaterContactSound")).Start() end)
if not waterSoundOk then warn("[game1][sounds] water startup failed: "..tostring(waterSoundError)) end
local equipmentSoundOk,equipmentSoundError=pcall(function() require(script:WaitForChild("audio"):WaitForChild("EquipmentSound")).Start() end)
if not equipmentSoundOk then warn("[game1][sounds] equipment sound startup failed: "..tostring(equipmentSoundError)) end
NpcAttackLocomotionController.Start()
local actorSoundOk,actorSoundError=pcall(function() require(script:WaitForChild("audio"):WaitForChild("ActorSoundController")).Start() end)
if not actorSoundOk then warn("[game1][sounds] actor startup failed: "..tostring(actorSoundError)) end
require(script:WaitForChild("actor"):WaitForChild("ActorDeathPoseController")).Start()
local contactSoundOk,contactSoundError=pcall(function() require(script:WaitForChild("audio"):WaitForChild("CombatContactSound")).Start() end)
if not contactSoundOk then warn("[game1][sounds] contact startup failed: "..tostring(contactSoundError)) end
local shieldOk, shieldError = pcall(function() require(script:WaitForChild("world"):WaitForChild("BoundaryForceFieldController")).Start() end)
if not shieldOk then warn("[game1][boundary-field] " .. tostring(shieldError)) end
require(CombatRoot:WaitForChild("BowShotVisualController")).Start()
AttackController.Start(MovementController, CharacterAnimationController, AimPoseController, CameraController)
MobileInputController.Start(MovementController, CameraController, AttackController)
WeaponBounceController.Start(CharacterAnimationController, AttackController)
MnpcOverheadController.Start()
PlayerHealthHudController.Start()
DeathRespawnController.Start()
if socketsEnabled then
    local worldSoundOk, worldSoundError = pcall(function()
        require(script:WaitForChild("audio"):WaitForChild("WorldInteractionSoundController")).Start()
    end)
    if not worldSoundOk then warn("[game1][sounds] interaction startup failed: " .. tostring(worldSoundError)) end
    local HouseSocketPromptController = require(script:WaitForChild("world"):WaitForChild("HouseSocketPromptController"))
    HouseSocketPromptController.Start()
    local chestOk, chestError = pcall(function()
        require(script:WaitForChild("world"):WaitForChild("HouseHingeVisualController")).Start()
    end)
    if not chestOk then warn("[game1][chest] client startup failed: " .. tostring(chestError)) end
    -- Presentation is optional. A HUD error must not cancel startup of
    -- subsequent world visuals or the entire Studio development toolbar.
    local fireplaceOk, fireplaceError = pcall(function()
        require(script:WaitForChild("world"):WaitForChild("HouseFireplaceController", 5)).Start()
    end)
    if not fireplaceOk then
        warn("[game1][client] fireplace information UI failed; other modules remain available: " .. tostring(fireplaceError))
    end
else
    warn("[game1][sockets] OFF · world socket controllers disabled for A/B")
end
-- Windmill bone skinning is evaluated independently on every client.
local windmillOk, windmillError = pcall(function()
    require(script:WaitForChild("world"):WaitForChild("WindmillVisualController")).Start()
end)
if not windmillOk then warn("[game1][client] windmill visuals failed: " .. tostring(windmillError)) end
require(script:WaitForChild("world"):WaitForChild("LocationWorldStreamer")).Start()
local grassOk, grassError = pcall(function()
    require(script:WaitForChild("world"):WaitForChild("GrassController")).Start()
end)
if not grassOk then warn("[game1][grass] startup failed: " .. tostring(grassError)) end
require(script:WaitForChild("world"):WaitForChild("LandscapeSwayController")).Start()
-- Lightweight foliage contact visual; independent of World LOD transitions.
local floraOk, floraError = pcall(function()
    require(script:WaitForChild("world"):WaitForChild("FloraLeafBurstController")).Start()
end)
if not floraOk then warn("[game1][client] flora effect startup failed: " .. tostring(floraError)) end
require(script:WaitForChild("world"):WaitForChild("BoneOrbController")).Start()
require(script:WaitForChild("world"):WaitForChild("BoneFireController")).Start()
local waterOk,waterError = pcall(function()
    require(script:WaitForChild("world"):WaitForChild("WaterSurfaceController")).Start()
end)
if not waterOk then warn("[game1][water] startup failed: "..tostring(waterError)) end
task.spawn(function()
    local ok,err=pcall(function() require(CharacterRoot:WaitForChild("FishingController")).Start() end)
    if not ok then warn("[game1][fishing] client startup failed: "..tostring(err)) end
end)
-- Debug modules are optional: Studio or global published debug enabled.
-- GP shares the authorized published debug policy; AG stays Studio-only.
local DebugAccess = require(Shared:WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
if DebugAccess.ClientAllowed() then
    require(DevRoot:WaitForChild("StudioDebugDock")).Start()
    require(DevRoot:WaitForChild("AppearanceDebugController")).Start()
    local profile = require(DevRoot:WaitForChild("DebugDockProfile")).Resolve(
        game:GetService("UserInputService").TouchEnabled, DebugAccess.GameplayTestEnabled())
    if DebugAccess.GameplayTestEnabled() then
        task.spawn(function()
            local ok, err = pcall(function()
                local module = assert(DevRoot:WaitForChild("GameplayTestController", 20), "GameplayTestController missing")
                require(module).Start()
            end)
            if not ok then warn("[game1][gameplay-test] client startup failed: " .. tostring(err)) end
        end)
        if game:GetService("RunService"):IsStudio() and profile.slots.AG ~= nil then
            task.spawn(function() require(DevRoot:WaitForChild("GameplayAggroController")).Start() end)
        end
        task.spawn(function() require(DevRoot:WaitForChild("GameplayBufferController")).Start() end)
    end
    if socketsEnabled and profile.slots.HS ~= nil then
        local HouseSocketDebugController = require(DevRoot:WaitForChild("HouseSocketDebugController"))
        HouseSocketDebugController.Start()
    end
    require(DevRoot:WaitForChild("CameraDebugController")).Start()
    require(DevRoot:WaitForChild("HealthUiDebugController")).Start()
    require(DevRoot:WaitForChild("UiPresentationDebugController")).Start()
    if profile.slots.TL ~= nil then
        local TestLoadoutController = require(DevRoot:WaitForChild("TestLoadoutController"))
        TestLoadoutController.Start()
    end
    if profile.slots.CS ~= nil then
        require(DevRoot:WaitForChild("CustomScalingDebugController")).Start()
    end
    local lodDebugOk, lodDebugError = pcall(function()
        require(DevRoot:WaitForChild("LodDebugController")).Start()
    end)
    if not lodDebugOk then warn("[game1][LOD] diagnostics UI failed: " .. tostring(lodDebugError)) end
end
