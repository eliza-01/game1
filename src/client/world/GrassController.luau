-- One client-owned budget for Grass 02; authored placement/physics stay server-owned.
local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Input = game:GetService("UserInputService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Options = require(Shared:WaitForChild("GameOptionsRegistry"))
local Graphics = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("GraphicsState"))
local Probe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local AnchorIndex = require(script.Parent:WaitForChild("WorldEffectAnchorIndex"))
local Pose = require(script.Parent:WaitForChild("GrassBendPose"))
local Controller = {}
local settings = Options.assetMechanics and Options.assetMechanics.grass_02
local entries, active = {}, {}
local index = AnchorIndex.new(function(model) return model:GetPivot().Position end)
local started = false
local scanElapsed = 0
local directionX, directionZ = 1, 0
local SLUG = "grass_02"
local function isGrass(model)
    return model:GetAttribute("Game1DecoAssetSlug") == SLUG or model:GetAttribute("LandscapeAssetSlug") == SLUG
end
local function localFoot()
    local character = Players.LocalPlayer.Character
    if not character then return nil end
    local root = character:FindFirstChild("RootCollider") or character:FindFirstChild("HumanoidRootPart")
    if not root or not root:IsA("BasePart") then return nil end
    return root.Position - Vector3.new(0,root.Size.Y*0.5,0)
end
local function deactivate(model)
    local state = active[model]
    if state then Pose.Reset(state.pose); active[model]=nil end
end
local function forget(model)
    local entry = entries[model]
    if not entry then return end
    deactivate(model)
    entries[model]=nil
    index:Remove(model)
    for _, c in ipairs(entry.connections) do c:Disconnect() end
end
local function rebind(model, entry)
    deactivate(model)
    index:Remove(model)
    entry.pose=nil
    if not isGrass(model) or not model:IsDescendantOf(Workspace) then return end
    entry.pose=Pose.Bind(model)
    if entry.pose then index:Track(model) end
end
local function schedule(model, entry)
    if entry.pending then return end
    deactivate(model)
    index:Remove(model)
    entry.pose=nil
    entry.pending=true
    task.defer(function()
        if entries[model]~=entry then return end
        entry.pending=false
        rebind(model,entry)
    end)
end
local function discover(model)
    if entries[model] or not model:IsDescendantOf(Workspace) then return end
    -- Watch canonically named models even if streaming delivers attributes late.
    if not isGrass(model) and model.Name ~= SLUG and model.Name:sub(1,#SLUG+1) ~= SLUG.."_" then return end
    local entry={connections={}}
    entries[model]=entry
    local function watch(signal, callback)
        table.insert(entry.connections,signal:Connect(callback))
    end
    local function topology(child)
        if child:IsA("Bone") or child:IsA("MeshPart") then schedule(model,entry) end
    end
    watch(model.DescendantAdded,topology)
    watch(model.DescendantRemoving,topology)
    for _, name in ipairs({"Game1DecoAssetSlug","LandscapeAssetSlug"}) do
        watch(model:GetAttributeChangedSignal(name),function() schedule(model,entry) end)
    end
    watch(model.AncestryChanged,function()
        if not model:IsDescendantOf(Workspace) then forget(model) end
    end)
    rebind(model,entry)
end

local function lowQuality()
    return Graphics.Vfx()=="Low" or (Input.TouchEnabled and not Input.KeyboardEnabled)
end
local function observe()
    local camera=Workspace.CurrentCamera
    local low=lowQuality()
    local scale=low and 0.65 or 1
    local near,far=settings.nearDistance*scale,settings.farDistance*scale
    local budget=math.max(12,math.floor(settings.maxBones*(low and 0.5 or 1)))
    local candidates={}
    if camera then
        local origin=camera.CFrame.Position
        for model in pairs(index:Query(origin,far+3)) do
            local entry=entries[model]
            if entry and entry.pose and entry.pose.visual.LocalTransparencyModifier < 1 then
                local distance=(model:GetPivot().Position-origin).Magnitude
                if distance<=far+(active[model] and 3 or 0) then
                    table.insert(candidates,{model=model,pose=entry.pose,distance=distance})
                end
            end
        end
    end
    table.sort(candidates,function(a,b) return a.distance<b.distance end)
    local wanted={}
    for _, candidate in ipairs(candidates) do
        local count=#candidate.pose.bones
        if count<=budget then
            budget=budget-count
            local model=candidate.model
            wanted[model]=true
            local state=active[model]
            if not state then state={pose=candidate.pose,elapsed=0,sinceDraw=0};active[model]=state end
            state.near=candidate.distance<=near+(state.near and 3 or 0)
            state.step=state.near and (low and 1/15 or 1/30) or (low and 1/5 or 1/10)
        end
        if budget<12 then break end
    end
    for model in pairs(active) do if not wanted[model] then deactivate(model) end end
end
local scan=Probe.Wrap("World.GrassObserve",observe)
local function render(dt)
    if not next(active) then return end
    local now=Workspace:GetServerTimeNow()
    local foot=localFoot()
    for _, state in pairs(active) do
        state.elapsed=state.elapsed+dt
        state.sinceDraw=state.sinceDraw+dt
        if state.elapsed>=state.step then
            local elapsed=state.sinceDraw
            state.sinceDraw=0
            state.elapsed=state.elapsed%state.step
            -- Contact is evaluated only for admitted islands; it also works
            -- in the far tier (camera can be offset from the player).
            Pose.Update(state.pose,settings,now,math.min(elapsed,0.5),foot,directionX,directionZ,true)
        end
    end
end
local draw=Probe.Wrap("World.GrassRender",render)
function Controller.Start()
    if started then return end
    started=true
    if not settings or not settings.enabled or (not settings.windEnabled and not settings.contactEnabled) then return end
    directionX=math.cos(math.rad(settings.windDirection))
    directionZ=math.sin(math.rad(settings.windDirection))
    Workspace.DescendantAdded:Connect(function(object)
        if object:IsA("Model") then task.defer(discover,object) end
    end)
    Workspace.DescendantRemoving:Connect(function(object)
        if entries[object] then forget(object) end
    end)
    for _, object in ipairs(Workspace:GetDescendants()) do
        if object:IsA("Model") then discover(object) end
    end
    scan()
    RunService.Heartbeat:Connect(function(dt)
        scanElapsed=scanElapsed+dt
        if scanElapsed>=0.25 then scanElapsed=scanElapsed%0.25;scan() end
        if next(active) then draw(dt) end
    end)
end
return table.freeze(Controller)
