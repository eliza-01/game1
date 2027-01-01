-- Client-only anchored pendulum presentation. The rig and its authored pivot
-- remain intact; the model rotates around its stored mount point. No joints,
-- unanchored parts, continuous server physics or per-frame remotes.
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local EnvironmentSound = require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("EnvironmentSoundController"))
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local SystemFolders = require(Shared:WaitForChild("world"):WaitForChild("WorkspaceSystemFolders"))
local Config = require(Shared:WaitForChild("world"):WaitForChild("LandscapeSwayConfig"))
local Distances = require(script.Parent:WaitForChild("WorldEffectDistances"))
local Graphics = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("GraphicsState"))
local AnchorIndex = require(script.Parent:WaitForChild("WorldEffectAnchorIndex"))
local TreeImpact = require(script.Parent:WaitForChild("TreeImpactVisual"))
local OreImpact = require(script.Parent:WaitForChild("OreImpactVisual"))
local index = AnchorIndex.new(function(model) return model:GetPivot().Position end)
local registered = {}
local boundFolder, folderConnections = nil, {}
local started = false
local Controller = {}
local active: {[Model]: any} = {}
local connection: RBXScriptConnection? = nil
local random = Random.new()
local DOWN = -Vector3.yAxis
local lastDraw = 0

local function horizontal(vector: Vector3): Vector3
    local flat = Vector3.new(vector.X, 0, vector.Z)
    return if flat.Magnitude > 0.001 then flat.Unit else Vector3.xAxis
end

-- Shared with Fire Tuner's one-shot Edit Mode suspension sync.
local Pose = require(Shared:WaitForChild("world"):WaitForChild("LandscapeSuspensionPose"))
local gravityPose = Pose.GravityPose
local rotateAround = Pose.RotateAround
local positionLine = Pose.PositionLine

-- Game1 characters use RootCollider, not HumanoidRootPart. Reuse the same
-- physical root as MovementController and CameraController; retain Roblox
-- avatar compatibility for Play tests using the default character rig.
local function viewerPosition(): Vector3?
    local character = Players.LocalPlayer.Character
    if not character then return nil end
    local root = character:FindFirstChild("RootCollider")
        or character:FindFirstChild("HumanoidRootPart")
        or character:FindFirstChild("NavigationRoot")
    return if root and root:IsA("BasePart") then root.Position else nil
end

local function qualityAllows(model: Model): boolean
    local slug = model:GetAttribute("LandscapeAssetSlug") or model:GetAttribute("Game1DecoAssetSlug")
    if type(slug) ~= "string" then slug = model.Name end
    local lantern = string.match(string.lower(slug), "^lantern") ~= nil
    return not lantern or Graphics.Vfx() == "High"
end

local function near(model: Model, position: Vector3?): boolean
    return position ~= nil and qualityAllows(model)
        and Distances.InRange("sway", (position - model:GetPivot().Position).Magnitude, active[model] ~= nil)
end

local function add(model: Model)
    if active[model] or not qualityAllows(model) or model:GetAttribute("LandscapeSwayEnabled") ~= true
        or model:GetAttribute("LandscapeTetherEnabled") ~= true then return end
    local anchor = model:GetAttribute("LandscapeSurfacePoint")
    if typeof(anchor) ~= "Vector3" then return end
    local pivot = model:GetPivot()
    if (pivot.Position - anchor).Magnitude <= 0.025 then return end
    local rest = gravityPose(model, anchor, pivot)
    local azimuth = random:NextNumber(-math.pi, math.pi)
    active[model] = {
        anchor = anchor,
        original = pivot,
        rest = rest,
        entered = os.clock(),
        phase = random:NextNumber(0, math.pi * 2),
        ambientAxis = DOWN:Cross(Vector3.new(math.cos(azimuth), 0, math.sin(azimuth))).Unit,
        ambientAngle = Config.AmbientAngle * random:NextNumber(0.65, 1),
        impact = nil,
        wind = nil,
    }
end

local function treeInRange(distance)
    return Distances.InRange("sway", distance, false)
end

local function tickSway()
    local now = os.clock()
    if now - lastDraw < 1 / Config.PresentationHz then return end
    lastDraw = now
    local position = viewerPosition()
    if TreeImpact.HasActive() then TreeImpact.Step(now, position, treeInRange) end
    for model, state in pairs(active) do
        if not model.Parent or not near(model, position) or model:GetAttribute("LandscapeSwayEnabled") ~= true or model:GetAttribute("LandscapeTetherEnabled") ~= true then
            if model.Parent then
                model:PivotTo(state.rest)
                positionLine(model, state.anchor, state.rest.Position)
                index:Invalidate(model)
            end
            active[model] = nil
        else
            local t = now - state.entered
            -- Ease from the edited pose into the gravity rest pose once on
            -- entering range; do not reset this when a hit or wind arrives.
            local settle = math.clamp(t / Config.SettleSeconds, 0, 1)
            settle = 1 - (1 - settle) ^ 3
            local base = state.original:Lerp(state.rest, settle)
            local ambient = state.ambientAngle * math.sin(now * Config.AmbientFrequency + state.phase)
            local angleFrame = CFrame.fromAxisAngle(state.ambientAxis, ambient)
            if state.impact then
                local elapsed = now - state.impact.at
                if elapsed > Config.Duration then
                    state.impact = nil
                else
                    local angle = state.impact.amplitude * math.exp(-Config.Decay * elapsed)
                        * math.sin(Config.Frequency * elapsed)
                    angleFrame = CFrame.fromAxisAngle(state.impact.axis, angle) * angleFrame
                end
            end
            if state.wind then
                local elapsed = now - state.wind.at
                if elapsed > state.wind.seconds then
                    state.wind = nil
                elseif elapsed >= 0 then
                    local fade = math.min(1, elapsed * 2, (state.wind.seconds - elapsed) * 1.3)
                    local angle = state.wind.amplitude * math.max(0, fade)
                        * math.sin(now * Config.WindFrequency + state.phase)
                    angleFrame = CFrame.fromAxisAngle(state.wind.axis, angle) * angleFrame
                end
            end
            local frame = rotateAround(state.anchor, angleFrame) * base
            model:PivotTo(frame)
            positionLine(model, state.anchor, frame.Position)
            index:Invalidate(model)
        end
    end
    if not next(active) and not TreeImpact.HasActive() and connection then connection:Disconnect(); connection = nil end
end

local function ensureRunning()
    if not connection and (next(active) or TreeImpact.HasActive()) then
        connection = RunService.RenderStepped:Connect(PerformanceProbe.Wrap("World.SwayRender", tickSway))
    end
end

local function scanNearby()
    local folder = SystemFolders.Find(workspace, "Game1LandscapeDecor")
    local position = viewerPosition()
    if not folder or not position then return end
    local candidates = {}
    local nearby = index:Query(position, Distances.SearchRadius("sway"))
    for item in pairs(active) do nearby[item] = true end
    for item in pairs(nearby) do
        if item:IsDescendantOf(folder) and item:GetAttribute("LandscapeSwayEnabled") == true
            and item:GetAttribute("LandscapeTetherEnabled") == true then
            local distance = (position - item:GetPivot().Position).Magnitude
            if qualityAllows(item) and Distances.InRange("sway", distance, active[item] ~= nil) then
                table.insert(candidates, {model = item, distance = distance})
            end
        end
    end
    table.sort(candidates, function(a, b) return a.distance < b.distance end)
    local wanted = {}
    for i = 1, math.min(Config.AmbientMaxTargets, #candidates) do
        local model = candidates[i].model
        wanted[model] = true
        add(model)
    end
    -- A hard active cap matters on mobile. Exit smoothly to the gravity rest
    -- position when a model drops out of the closest visible set.
    for model, state in pairs(active) do
        if not wanted[model] then
            if model.Parent then
                model:PivotTo(state.rest)
                positionLine(model, state.anchor, state.rest.Position)
                index:Invalidate(model)
            end
            active[model] = nil
        end
    end
    ensureRunning()
end

scanNearby = PerformanceProbe.Wrap("World.SwayScan", scanNearby)

local function impact(model: Model, direction: Vector3)
    if not near(model, viewerPosition()) then return end
    add(model)
    local state = active[model]
    if not state then return end
    local axis = DOWN:Cross(horizontal(direction))
    state.impact = {
        axis = axis.Unit,
        amplitude = Config.ImpactAngle,
        at = os.clock(),
    }
    ensureRunning()
end

local function wind(strength: number, seconds: number)
    if strength <= 0 or seconds <= 0 then return end
    EnvironmentSound.PlayEvent("wind",math.clamp(strength,0,1))
    scanNearby()
    local count = 0
    for _, state in pairs(active) do
        count += 1
        if count > Config.WindMaxTargets then break end
        local direction = horizontal(Vector3.new(random:NextNumber(-1, 1), 0, random:NextNumber(-1, 1)))
        state.wind = {
            axis = DOWN:Cross(direction).Unit,
            amplitude = Config.WindAngle * strength * random:NextNumber(0.5, 1),
            at = os.clock() + random:NextNumber(0, math.min(1, seconds * 0.25)),
            seconds = seconds,
        }
    end
end

local function forget(model)
    local connections = registered[model]
    if not connections then return end
    registered[model] = nil
    for _, handle in ipairs(connections) do handle:Disconnect() end
    index:Remove(model)
    local state = active[model]
    if state and model.Parent then
        model:PivotTo(state.rest)
        positionLine(model, state.anchor, state.rest.Position)
    end
    active[model] = nil
    if not next(active) and not TreeImpact.HasActive() and connection then connection:Disconnect(); connection = nil end
end

local function discover(model)
    if not boundFolder or not model:IsA("Model") or not model:IsDescendantOf(boundFolder) or registered[model] then return end
    local function refresh()
        if model:GetAttribute("LandscapeSwayEnabled") == true and model:GetAttribute("LandscapeTetherEnabled") == true then
            index:Track(model)
        else index:Remove(model) end
    end
    registered[model] = {
        model:GetAttributeChangedSignal("LandscapeSwayEnabled"):Connect(refresh),
        model:GetAttributeChangedSignal("LandscapeTetherEnabled"):Connect(refresh),
    }
    refresh()
end

local function bindFolder(folder)
    if folder == boundFolder then return end
    for _, handle in ipairs(folderConnections) do handle:Disconnect() end
    table.clear(folderConnections)
    for model in pairs(registered) do forget(model) end
    boundFolder = folder
    if not folder then return end
    table.insert(folderConnections, folder.DescendantAdded:Connect(discover))
    table.insert(folderConnections, folder.DescendantRemoving:Connect(forget))
    for _, item in ipairs(folder:GetDescendants()) do discover(item) end
end

function Controller.Start()
    if started then return end
    started = true
    SystemFolders.Watch(workspace, "Game1LandscapeDecor", bindFolder)
    -- Observe nearby indexed candidates; no periodic hierarchy inventory.
    -- The 24 Hz visual loop is disconnected when no targets are nearby.
    task.spawn(function()
        while true do
            scanNearby()
            task.wait(Config.AmbientScanSeconds)
        end
    end)
    -- Apply Low immediately to currently moving lanterns; no new render loop.
    Graphics.Changed:Connect(function()
        for model, state in pairs(active) do
            if not qualityAllows(model) then
                if model.Parent then
                    model:PivotTo(state.rest)
                    positionLine(model, state.anchor, state.rest.Position)
                    index:Invalidate(model)
                end
                active[model] = nil
            end
        end
        if not next(active) and not TreeImpact.HasActive() and connection then connection:Disconnect(); connection = nil end
        if Graphics.Vfx() == "High" then scanNearby() end
    end)
    local remote = ReplicatedStorage:WaitForChild("Game1Remotes"):WaitForChild("LandscapeSwayEvent")
    remote.OnClientEvent:Connect(function(event, one, two, three)
        if event == "impact" and typeof(one) == "Instance" and one:IsA("Model")
            and typeof(two) == "Vector3" then
            impact(one, two)
        elseif event == "gathering-impact" and typeof(one) == "Instance" and one:IsA("Model")
            and typeof(two) == "Vector3" then
            local position = viewerPosition()
            if position and one.Parent and treeInRange((one:GetPivot().Position-position).Magnitude) then
                TreeImpact.Impact(one, two, os.clock())
                ensureRunning()
            end
        elseif event == "ore-impact" and typeof(one)=="Vector3" and (two=="Turquoise" or two=="Violet") then
            local position=viewerPosition()
            if position and treeInRange((one-position).Magnitude) then OreImpact.Impact(one,two,three,Graphics.Vfx()~="High") end
        elseif event == "wind" and type(one) == "number" and type(two) == "number" then
            wind(math.clamp(one, 0, 1), math.clamp(two, 0, 30))
        end
    end)
end

return table.freeze(Controller)
