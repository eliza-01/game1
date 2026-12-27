local Registry = require(script.Parent:WaitForChild("GameOptionsRegistry"))

local GameOptions = {}

local function finite(value: any, fallback: number): number
	local number = tonumber(value)
	if number == nil or number ~= number or number == math.huge or number == -math.huge then
		return fallback
	end
	return number
end

function GameOptions.CombatStateDurationSeconds(): number
	local combat = Registry.combat or {}
	return math.clamp(finite(combat.stateDurationSeconds, 6), 0, 3600)
end

-- Global authoring switch, applied on a fresh Play/server; old registries default OFF.
function GameOptions.WeaponBounceEnabled(): boolean
    return (Registry.combat or {}).weaponBounceEnabled == true
end

function GameOptions.CharacterLifePlaybackPercent(slot: any): number
	local life = Registry.characterAnimations or {}
	local normalized = string.lower(tostring(slot or ""))
	if normalized == "death" then
		return math.clamp(finite(life.deathPlaybackPercent, 100), 1, 400)
	elseif normalized == "revive" then
		return math.clamp(finite(life.revivePlaybackPercent, 100), 1, 400)
	end
	return 100
end

-- Saved camera defaults are authoritative; Studio debug uses an ephemeral copy.
function GameOptions.CameraSettings(): {[string]: number}
    local source = Registry.camera or {}
    return {
        targetHeight = math.clamp(finite(source.targetHeight, 5.5), 0, 12),
        distance = math.clamp(finite(source.distance, 10), 4, 18),
        pitchDegrees = math.clamp(finite(source.pitchDegrees, -12), -65, 60),
        characterX = math.clamp(finite(source.characterX, 0.5), 0.2, 0.8),
        characterY = math.clamp(finite(source.characterY, 0.5), 0.2, 0.8),
        cursorX = math.clamp(finite(source.cursorX, 0.5), 0.1, 0.9),
        cursorY = math.clamp(finite(source.cursorY, 0.5), 0.1, 0.9),
        mobileLookSpeed = math.clamp(finite(source.mobileLookSpeed, 1.5), 0.25, 4),
    }
end

-- A separate mobile look multiplier changes input response, not interpolation.
function GameOptions.MobileCameraSpeed(): number
    return math.clamp(finite((Registry.camera or {}).mobileLookSpeed, 1.5), 0.25, 4)
end

-- Configured visual profiles are generated from Asset Manager Options.
function GameOptions.HealthUiSettings(device: string): {[string]: any}
    local profiles = Registry.healthUi or {}
    return profiles[device] or profiles.desktop or {}
end

function GameOptions.UiPresentationSettings(device: string): {[string]: any}
    local profiles = Registry.uiPresentation or {}
    local fallback = require(script.Parent:WaitForChild("world"):WaitForChild("UiPresentationContract")).Defaults
    return profiles[device] or fallback[device] or fallback.desktop
end

-- Hide the visual stick only. The floating touch region and movement remain active.
function GameOptions.HideMoveStick(): boolean
    return (Registry.mobileUi or {}).hideMoveStick == true
end
function GameOptions.ShowMoveStickOnPress(): boolean
    return (Registry.mobileUi or {}).showMoveStickOnPress == true
end
function GameOptions.MobileZoomBounds(defaultMin: number, defaultMax: number): (number, number)
    local ui = Registry.mobileUi or {}
    local minimum = math.clamp(finite(ui.zoomMinStuds, defaultMin),1,100)
    local maximum = math.clamp(finite(ui.zoomMaxStuds, defaultMax),1,100)
    if minimum > maximum then return defaultMin, defaultMax end
    return minimum, maximum
end

function GameOptions.MobilePinchZoneRightPercent(): number
    return math.clamp(finite((Registry.mobileUi or {}).pinchZoneRightPercent,83),0,100)
end

-- Presentation only; old projections leave every HUD control at its native defaults.
function GameOptions.HudControlSettings(device: string): {[string]: any}
    local profiles = Registry.hudControls
    local source = if type(profiles) == "table" then profiles[device] else nil
    return if type(source) == "table" then source else {}
end

-- One authoring contract for camera composition and character selection UI.
function GameOptions.CharacterCreationSettings(): {[string]: any}
    return Registry.characterCreation or {enabled = false}
end

local EMPTY_STARTER_ITEMS = table.freeze({})
function GameOptions.StarterItemsSettings(): {any}
    local rows = Registry.starterItems
    return if rows == nil then EMPTY_STARTER_ITEMS else rows
end

local LEGACY_DEBUG_HOUSE = "house_level2_01"

-- An absent section is an older projection, not an explicit OFF switch.
function GameOptions.StartPlotSettings(): {selectionEnabled: boolean, debugEnabled: boolean, debugPlotIndex: number, debugHouseSlug: string?}
    local source = Registry.startPlot
    if source == nil then
        return {selectionEnabled=GameOptions.CharacterCreationSettings().enabled == true,debugEnabled=true,debugPlotIndex=0,
            debugHouseSlug=LEGACY_DEBUG_HOUSE}
    end
    if type(source) ~= "table" then source = {} end
    local index, slug = source.debugPlotIndex, source.debugHouseSlug
    -- Absence means legacy configuration; a malformed explicit value must not
    -- silently choose a different test house.
    local debugHouseSlug = if slug == nil then LEGACY_DEBUG_HOUSE
        elseif type(slug) == "string" and #slug <= 96 and slug:match("^[a-z0-9][a-z0-9_]*$") then slug else nil
    return {
        debugHouseSlug = debugHouseSlug,
        selectionEnabled = source.selectionEnabled == true,
        debugEnabled = source.debugEnabled == true,
        debugPlotIndex = if type(index) == "number" and index >= 1 and index <= 50 and index % 1 == 0 then index else 0,
    }
end

function GameOptions.PlayerSwimmingSettings(): {[string]: any}
    local source = Registry.playerSwimming or {}
    return {
        enabled = source.enabled ~= false,
        speedMultiplier = math.clamp(finite(source.speedMultiplier, 0.6), 0.1, 1),
        idleImmersionStuds = finite(source.idleImmersionStuds, 2.2),
        moveImmersionStuds = finite(source.moveImmersionStuds, 2.2),
        jumpHeightMultiplier = math.clamp(finite(source.jumpHeightMultiplier, 1), 0.1, 4),
        bobAmplitude = math.clamp(finite(source.bobAmplitude, 0.08), 0, 0.2),
        bobPeriod = math.clamp(finite(source.bobPeriod, 2), 1, 8),
    }
end

function GameOptions.PlayerJumpSettings(): {[string]: number}
    local jump = Registry.playerJump or {}
    return {
        heightMultiplier = math.clamp(finite(jump.heightMultiplier, 2), 0.5, 4),
        descentTimeMultiplier = math.clamp(finite(jump.descentTimeMultiplier, 2), 0.5, 4),
    }
end

function GameOptions.StartedLanguage(): string?
    local debugUi = Registry.debugUi or {}
    return if debugUi.startedLanguage == true then debugUi.startLocale or "auto" else nil
end

function GameOptions.StartInGameplayHub(): boolean
    return (Registry.debugUi or {}).startInHub == true
end

function GameOptions.ShowPublishedDebugControls(): boolean
    return (Registry.debugUi or {}).showPublishedControls == true
end

function GameOptions.NpcOverheadSettings(device: string): {[string]: number}
    local profiles = Registry.npcOverhead or {}
    local source = profiles[device] or profiles.desktop or {}
    return {
        nameRadiusStuds = math.clamp(finite(source.nameRadiusStuds, 70), 10, 800),
        healthRadiusStuds = math.clamp(finite(source.healthRadiusStuds, 70), 10, 800),
    }
end

function GameOptions.HostileNoDamageReturnSeconds(): number
    return math.clamp(finite((Registry.monsterAi or {}).noDamageReturnSeconds, 30), 1, 3600)
end

-- One persisted authoring option for both MNPC domains; read at server startup.
-- Startup-only A/B switch for all world socket gameplay domains.
-- Missing setting keeps the normal game enabled; not a per-player debug flag.
function GameOptions.WorldSocketsEnabled(): boolean
    return (Registry.socketRuntime or {}).enabled ~= false
end

-- Generated Options is the runtime authority. Defaults are only for old registries.
function GameOptions.StaticWorldLodSettings()
    local source = Registry.staticWorldLod or {}
    return table.freeze({
        intervalSeconds = math.clamp(finite(source.intervalMs, 500), 50, 5000) / 1000,
        movementStuds = math.clamp(finite(source.movementStuds, 2), 0, 100),
    })
end

function GameOptions.MnpcDemandEnabled(): boolean
    return (Registry.mnpcDemand or {}).enabled == true
end

function GameOptions.AdaptiveAISettings()
    local source = (Registry.monsterAi or {}).adaptiveLod or {}
    return table.freeze({
        enabled = source.enabled == true,
        dormantSeconds = math.clamp(finite(source.dormantSeconds, 2), 0.3, 2),
    })
end

function GameOptions.NavigationBudgetSettings()
    local source = (Registry.monsterAi or {}).navigationBudget or {}
    return table.freeze({
        concurrent = math.floor(math.clamp(finite(source.concurrent, 2), 1, 8)),
        startsPerSecond = math.floor(math.clamp(finite(source.startsPerSecond, 8), 1, 30)),
    })
end

function GameOptions.ExperimentalMonsterNavigation()
    local source = (Registry.monsterAi or {}).experimentalNavigation or {}
    return table.freeze({
        enabled = source.enabled ~= false,
        runtimeEnabled = source.runtimeEnabled == true,
        sampleSeconds = math.clamp(finite(source.sampleSeconds, 1), .5, 3),
        stuckPercent = math.clamp(finite(source.stuckPercent, 50), 10, 90),
        stuckReturnSeconds = math.clamp(finite(source.stuckReturnSeconds, 30), 5, 300),
        searchDistance = math.clamp(finite(source.searchDistance, 40), 10, 100),
        routeConnectionHeight = math.clamp(finite(source.routeConnectionHeight, 2), 0, 100),
        blockedRetreatBuffer = math.clamp(finite(source.blockedRetreatBuffer, 2), 0, 20),
        blockedRetreatSpeedMultiplier = math.clamp(finite(source.blockedRetreatSpeedMultiplier, 1), 0.1, 5),
        blockedReengageSpeedMultiplier = math.clamp(finite(source.blockedReengageSpeedMultiplier, 1.5), 0.1, 5),
        rescueRouteSpeedMultiplier = math.clamp(finite(source.rescueRouteSpeedMultiplier, 1.5), 0.1, 5),
        searchWidth = math.clamp(finite(source.searchWidth, 60), 10, 120),
        recheckSeconds = math.clamp(finite(source.recheckSeconds, 1), .5, 3),
    })
end

return table.freeze(GameOptions)
