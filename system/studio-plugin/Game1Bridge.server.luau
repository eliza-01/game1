local AssetService = game:GetService("AssetService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Selection = game:GetService("Selection")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LocationCommands = require(script.Parent.modules.LocationCommands)
local StudioMarkerVisibility = require(script.Parent.modules.StudioMarkerVisibility)
local StudioPlotsVisibility = require(script.Parent.modules.StudioPlotsVisibility)
local StudioDebugPreferenceBridge = require(script.Parent.modules.StudioDebugPreferenceBridge)
local StudioOptionsDraftBridge = require(script.Parent.modules.StudioOptionsDraftBridge)
local StudioModelLoadCommands = require(script.Parent.modules.StudioModelLoadCommands)
local StudioActorSpawnCommands = require(script.Parent.modules.StudioActorSpawnCommands)
local StudioTimelineEditorCommands = require(script.Parent.modules.StudioTimelineEditorCommands)
local DecoManager = require(script.Parent.modules.DecoManager)
local StudioDecoSyncCommands = require(script.Parent.modules.StudioDecoSyncCommands)
local StudioPlaceRegistryCommands = require(script.Parent.modules.StudioPlaceRegistryCommands)
local StudioCharacterTestStand = require(script.Parent.modules.StudioCharacterTestStand)
local StudioHousePlacementCapture = require(script.Parent.modules.StudioHousePlacementCapture)
local StudioHousePlacementPreview = require(script.Parent.modules.StudioHousePlacementPreview)
local StudioRealEstatePlacedPhysicsGuard = require(script.Parent.modules.StudioRealEstatePlacedPhysicsGuard)
local RetiredCleanup = require(script.Parent.modules.StudioRetiredColMeshCleanup)

local AGENT_BASE_URL = "http://127.0.0.1:43821"
local AGENT_TOKEN = "Game1LocalControlV1"
local toolbar = plugin:CreateToolbar("game1")
require(script.Parent.modules.StudioPlacementAppearanceOverride).Install(toolbar, Selection, RunService, ChangeHistoryService)
local rangeOk, rangeError = pcall(function()
    require(script.Parent.modules.StudioExtraRange).Install(plugin, toolbar, Selection, RunService, ChangeHistoryService)
end)
if not rangeOk then warn("[game1] Extra Range unavailable: "..tostring(rangeError)) end
local nativeTrialOk, nativeTrialError = pcall(function()
    require(script.Parent.modules.StudioNativeLayerValidation).Install(plugin, toolbar, AGENT_BASE_URL, AGENT_TOKEN)
end)
if not nativeTrialOk then warn("[game1] Native Layers unavailable: " .. tostring(nativeTrialError)) end
local tintLabOk, tintLabError = pcall(function()
    require(script.Parent.modules.StudioMonsterTintLab)({
        plugin = plugin, toolbar = toolbar, RunService = RunService, HttpService = HttpService,
        Selection = Selection, agentBaseUrl = AGENT_BASE_URL, agentToken = AGENT_TOKEN,
    })
end)
if not tintLabOk then warn("[game1] Tint Lab unavailable: " .. tostring(tintLabError)) end
local markerVisibility = StudioMarkerVisibility.new(plugin, toolbar, Workspace)
local plotsVisibility = StudioPlotsVisibility.new({
    plugin = plugin,
    toolbar = toolbar,
    Workspace = Workspace,
    CoreGui = game:GetService("CoreGui"),
    TweenService = game:GetService("TweenService"),
    RunService = RunService,
    Selection = Selection,
    PhysicsService = game:GetService("PhysicsService"),
})
local AGENT_URL = AGENT_BASE_URL .. "/api/agent/info"
local BRIDGE_URL = "http://127.0.0.1:43137"
local BRIDGE_TOKEN = "Game1StudioBridgeV1"
require(script.Parent.modules.StudioSocketVolumeAuthoring)({
    plugin=plugin, toolbar=toolbar, Selection=Selection, Workspace=Workspace, RunService=RunService,
    HttpService=HttpService, agentBaseUrl=AGENT_BASE_URL, agentToken=AGENT_TOKEN,
})

-- One-time destructive M342 cleanup of owned source templates and placed world models.
-- Unmanaged characters/objects are never scanned as migration targets.
if not RunService:IsRunning() then
    local workspaceRemoved = RetiredCleanup.CleanManagedTree(Workspace)
    local templatesRemoved = RetiredCleanup.CleanManagedTree(ServerStorage)
    local legacyPlaces = RetiredCleanup.CleanLegacyAssetTree(Workspace:FindFirstChild("Places"))
    local legacyPlots = RetiredCleanup.CleanLegacyAssetTree(Workspace:FindFirstChild("Plots"))
    local legacyTemplates = RetiredCleanup.CleanLegacyAssetTree(ServerStorage)
    print(('[game1 plugin] M342R COL cleanup · managed %d/%d · templates %d/%d · old Places %d · old Plots %d · old templates %d')
        :format(workspaceRemoved.estate, workspaceRemoved.location,
            templatesRemoved.estate, templatesRemoved.location,
            legacyPlaces, legacyPlots, legacyTemplates))
end
local stopEstateCopyGuard = StudioRealEstatePlacedPhysicsGuard.Start(Workspace, RunService)
plugin.Unloading:Connect(stopEstateCopyGuard)

local characterStand = StudioCharacterTestStand.new({
    plugin = plugin,
    toolbar = toolbar,
    AssetService = AssetService,
    Workspace = Workspace,
    Selection = Selection,
    RunService = RunService,
    ChangeHistoryService = ChangeHistoryService,
})

local locationCommands = LocationCommands({
    HttpService = HttpService,
    Selection = Selection,
    Workspace = Workspace,
    BRIDGE_URL = BRIDGE_URL,
    BRIDGE_TOKEN = BRIDGE_TOKEN,
})

local decoManager = DecoManager.new({
    plugin = plugin,
    toolbar = toolbar,
    HttpService = HttpService,
    AssetService = AssetService,
    Workspace = Workspace, Selection = Selection,
    ServerStorage = ServerStorage,
    ChangeHistoryService = ChangeHistoryService,
    UserInputService = UserInputService,
    agentBaseUrl = AGENT_BASE_URL,
    agentToken = AGENT_TOKEN,
})

StudioDebugPreferenceBridge({
    plugin = plugin,
    ReplicatedStorage = ReplicatedStorage,
    RunService = RunService,
})
StudioOptionsDraftBridge({
    ReplicatedStorage = ReplicatedStorage,
    RunService = RunService,
    HttpService = HttpService,
    agentBaseUrl = AGENT_BASE_URL,
    agentToken = AGENT_TOKEN,
})

require(script.Parent.modules.StudioLodPreviewBridge)({
    plugin = plugin, ReplicatedStorage = ReplicatedStorage, RunService = RunService,
    HttpService = HttpService, agentBaseUrl = AGENT_BASE_URL, agentToken = AGENT_TOKEN,
})

local function checkAgent()
    local ok, response = pcall(HttpService.RequestAsync, HttpService, {
        Url = AGENT_URL,
        Method = "GET",
        Headers = { ["X-Control-Token"] = AGENT_TOKEN },
    })
    if not ok then
        warn("[game1 plugin] control center agent is unavailable: " .. tostring(response))
        return
    end
    if not response.Success then
        warn(("[game1 plugin] agent http %d: %s"):format(response.StatusCode, response.Body))
        return
    end
    local decodedOk, data = pcall(HttpService.JSONDecode, HttpService, response.Body)
    if decodedOk then
        print(("[game1 plugin] connected · %s · %s"):format(tostring(data.project), tostring(data.build)))
    else
        print("[game1 plugin] connected")
    end
end


local handleModelLoad = StudioModelLoadCommands({
    AssetService = AssetService,
    HttpService = HttpService,
    ServerStorage = ServerStorage,
    bridgeUrl = BRIDGE_URL,
    bridgeToken = BRIDGE_TOKEN,
})

local spawnAuthoring
local handleMonsterSpawn, monsterSpawnMarkers = StudioActorSpawnCommands({
    plugin = plugin,
    RunService = RunService,
    agentBaseUrl = AGENT_BASE_URL, agentToken = AGENT_TOKEN,
    onDatabaseDeleted = function(id)
        if spawnAuthoring then spawnAuthoring(id) end
    end,
    HttpService = HttpService,
    Selection = Selection,
    ServerStorage = ServerStorage,
    UserInputService = UserInputService,
    Workspace = Workspace,
    bridgeUrl = BRIDGE_URL,
    bridgeToken = BRIDGE_TOKEN,
})

-- Studio owns placement; Database may request a guarded deletion via the existing bridge.
local spawnAuthoringOk, spawnAuthoringError = pcall(function()
    spawnAuthoring = require(script.Parent.modules.StudioMonsterSpawnAuthoring).new({
        plugin = plugin, toolbar = toolbar, RunService = RunService, HttpService = HttpService,
        agentBaseUrl = AGENT_BASE_URL, agentToken = AGENT_TOKEN, markers = monsterSpawnMarkers,
    })
end)
if not spawnAuthoringOk then warn("[game1 plugin] Monster Spawns: " .. tostring(spawnAuthoringError)) end

local waterOk,waterError=pcall(function()
    require(script.Parent.modules.StudioWaterTuner).new(plugin,toolbar)
end)
if not waterOk then warn("[game1 plugin] Water Tuner: "..tostring(waterError)) end

local rescueOk,rescueError=pcall(function()
    require(script.Parent.modules.StudioRescueRoutes).new(plugin,toolbar)
end)
if not rescueOk then warn("[game1 plugin] Rescue Routes: "..tostring(rescueError)) end

local questRouteOk, openQuestRoute = pcall(function()
    return require(script.Parent.modules.StudioQuestRoutes).new(plugin, toolbar, BRIDGE_URL, BRIDGE_TOKEN,
        AGENT_BASE_URL, AGENT_TOKEN)
end)
if not questRouteOk then warn("[game1 plugin] Quest Route: "..tostring(openQuestRoute)) end

local handleTimelineEditor = StudioTimelineEditorCommands({
    plugin = plugin,
    AssetService = AssetService,
    AnimationClipProvider = game:GetService("AnimationClipProvider"),
    TweenService = game:GetService("TweenService"),
    HttpService = HttpService,
    UserInputService = UserInputService,
    agentBaseUrl = AGENT_BASE_URL,
    agentToken = AGENT_TOKEN,
    bridgeUrl = BRIDGE_URL,
    bridgeToken = BRIDGE_TOKEN,
})

local handleDecoRefresh = StudioDecoSyncCommands({
    HttpService = HttpService,
    decoManager = decoManager,
    RunService = RunService,
    bridgeUrl = BRIDGE_URL,
    bridgeToken = BRIDGE_TOKEN,
})

local handlePlaceRegistry = StudioPlaceRegistryCommands({
    HttpService = HttpService,
    Workspace = Workspace,
    Selection = Selection,
    ChangeHistoryService = ChangeHistoryService,
    RunService = RunService,
    decoManager = decoManager,
    bridgeUrl = BRIDGE_URL,
    bridgeToken = BRIDGE_TOKEN,
})

-- Collision Authoring is optional at plugin startup. A syntax/runtime error in
-- its module must never hide Plots, Place Registry or the rest of Game1Bridge.
local collisionController = nil
local collisionModuleOk, collisionModule = pcall(require, script.Parent.modules.StudioLocationCollisionAuthoring)
if collisionModuleOk then
    local controllerOk, controller = pcall(collisionModule, {
        HttpService = HttpService, Selection = Selection, Workspace = Workspace,
        RunService = RunService, bridgeUrl = BRIDGE_URL, bridgeToken = BRIDGE_TOKEN,
    })
    if controllerOk and type(controller) == "table"
        and type(controller.handle) == "function" and type(controller.dispose) == "function" then
        collisionController = controller
        plugin.Unloading:Connect(function()
            local unloadOk, unloadError = pcall(controller.dispose)
            if not unloadOk then warn("[Game1] Collision preview cleanup: " .. tostring(unloadError)) end
        end)
    else
        warn("[Game1] Collision Authoring disabled: " .. tostring(controller))
    end
else
    warn("[Game1] Collision Authoring unavailable: " .. tostring(collisionModule))
end

-- Optional: a failure in whole-Model replacement must never hide Plots or Place Registry.
local handleLocationInstanceReplace = nil
do
    local loaded, module = pcall(require, script.Parent.modules.StudioLocationInstanceReplace)
    if loaded then
        local ok, controller = pcall(module, {
            HttpService=HttpService, Workspace=Workspace, Selection=Selection,
            ChangeHistoryService=ChangeHistoryService, RunService=RunService,
            decoManager=decoManager, bridgeUrl=BRIDGE_URL, bridgeToken=BRIDGE_TOKEN,
        })
        if ok and type(controller)=="function" then
            handleLocationInstanceReplace = controller
        else warn("[Game1] Instance Manager disabled: "..tostring(controller)) end
    else warn("[Game1] Instance Manager unavailable: "..tostring(module)) end
end

local handleHousePlacementCapture = StudioHousePlacementCapture({
    HttpService = HttpService,
    Selection = Selection,
    Workspace = Workspace,
    RunService = RunService,
    bridgeUrl = BRIDGE_URL,
    bridgeToken = BRIDGE_TOKEN,
})
local handleHousePlacementPreview = StudioHousePlacementPreview({HttpService=HttpService,
    Workspace=Workspace, ServerStorage=ServerStorage, RunService=RunService,
    ChangeHistoryService=ChangeHistoryService, bridgeUrl=BRIDGE_URL, bridgeToken=BRIDGE_TOKEN})
local handleMnpcCapture = require(script.Parent.modules.StudioMnpcCaptureCommand)({
    RunService = RunService, HttpService = HttpService, bridgeUrl = BRIDGE_URL, bridgeToken = BRIDGE_TOKEN,
})
local handleMnpcAlignment = require(script.Parent.modules.StudioMnpcAlignmentCommand)({
    RunService = RunService, HttpService = HttpService, bridgeUrl = BRIDGE_URL, bridgeToken = BRIDGE_TOKEN,
})
local handleHitboxCapture = require(script.Parent.modules.StudioHitboxAssetCommand)({
    RunService = RunService, HttpService = HttpService, bridgeUrl = BRIDGE_URL, bridgeToken = BRIDGE_TOKEN,
})
local function pollBridge()
    if RunService:IsRunning() then
        return
    end
    local ok, response = pcall(HttpService.RequestAsync, HttpService, {
        Url = BRIDGE_URL .. "/command",
        Method = "GET",
        Headers = { ["X-Game1-Token"] = BRIDGE_TOKEN },
    })
    if not ok or not response.Success then
        return
    end
    local decodeOk, data = pcall(HttpService.JSONDecode, HttpService, response.Body)
    if not decodeOk or type(data) ~= "table" then
        return
    end
    if data.command == "model-load" then
        handleModelLoad(data)
    elseif data.command == "monster-spawn" then
        handleMonsterSpawn(data)
    elseif data.command == "mnpc-capture-v1" then
        handleMnpcCapture(data)
    elseif data.command == "hitbox-capture-v1" then
        handleHitboxCapture(data)
    elseif data.command == "mnpc-align-v1" then
        handleMnpcAlignment(data)
    elseif data.command == "timeline-editor" then
        handleTimelineEditor(data)
    elseif data.command == "quest-route-open" and questRouteOk then
        local success, problem = pcall(openQuestRoute,data)
        if not success then warn("[game1 plugin] Quest Route: "..tostring(problem)) end
    elseif data.command == "location-authoring" then
        locationCommands.handle(data)
    elseif data.command == "deco-refresh" then
        handleDecoRefresh(data)
    elseif data.command == "location-collision-authoring-v1"
        or data.command == "house-collision-authoring-v1" then
        if collisionController then
            local collisionOk, collisionError = pcall(collisionController.handle, data)
            if not collisionOk then
                warn("[Game1] Collision Authoring command failed: " .. tostring(collisionError))
            end
        else
            warn("[Game1] Collision Authoring unavailable; other Bridge tools continue")
        end
    elseif data.command == "location-instance-replace-v4" then
        if handleLocationInstanceReplace then
            local ok, problem = pcall(handleLocationInstanceReplace,data)
            if not ok then warn("[Game1] Instance Manager error: "..tostring(problem)) end
        else warn("[Game1] Instance Manager unavailable; other Bridge tools continue") end
    elseif data.command == "location-place-registry" then
        handlePlaceRegistry(data)
    elseif data.command == "house-placement-capture-v2" then
        handleHousePlacementCapture(data)
    elseif data.command == "house-placement-preview-v4" then handleHousePlacementPreview(data)
    end
end

task.spawn(function()
    while true do
        pollBridge()
        task.wait(1)
    end
end)

print("[game1 plugin] loaded · model bridge v24 · M768 rig-sync · Character Test Stand + DecoManager identity-only placement + environment bounce authoring + locations + viewport timeline pose sampler")
