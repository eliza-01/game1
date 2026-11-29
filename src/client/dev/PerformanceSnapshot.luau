-- Read-only boundary inventory, never called in a frame callback. Counts are
-- client-resident Instances, not actual GPU draw calls or visible triangles.
local Workspace = game:GetService("Workspace")
local Stats = game:GetService("Stats")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RuntimeVersion = require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("RuntimeVersion"))
local Options = require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("GameOptions"))
local Snapshot = {}
function Snapshot.Read()
    local counts = {meshParts=0, meshPartsNotFullyTransparent=0, bones=0, animators=0,
        lights=0, enabledLights=0, enabledShadowLights=0, emitters=0, enabledEmitters=0,
        enabledFireSmokeSparkles=0, shadowParts=0}
    for _, node in ipairs(Workspace:GetDescendants()) do
        if node:IsA("MeshPart") then
            counts.meshParts += 1
            if node.Transparency < 1 and node.LocalTransparencyModifier < 1 then
                counts.meshPartsNotFullyTransparent += 1
            end
        end
        if node:IsA("BasePart") and node.CastShadow then counts.shadowParts += 1 end
        if node:IsA("Bone") then counts.bones += 1 end
        if node:IsA("Animator") then counts.animators += 1 end
        if node:IsA("Light") then
            counts.lights += 1
            if node.Enabled then
                counts.enabledLights += 1
                if node.Shadows then counts.enabledShadowLights += 1 end
            end
        elseif node:IsA("ParticleEmitter") then
            counts.emitters += 1
            if node.Enabled then counts.enabledEmitters += 1 end
        elseif node:IsA("Fire") or node:IsA("Smoke") or node:IsA("Sparkles") then
            if node.Enabled then counts.enabledFireSmokeSparkles += 1 end
        end
    end
    local stats = {}
    -- Availability differs across device/engine/security context. Missing is
    -- omitted, not reported as zero. Render frame time is seconds if available.
    for _, key in ipairs({"InstanceCount", "PrimitivesCount", "MovingPrimitivesCount",
        "RenderCPUFrameTime", "RenderGPUFrameTime"}) do
        local ok, value = pcall(function() return Stats[key] end)
        if ok and type(value)=="number" and value==value and math.abs(value)<math.huge then stats[key]=value end
    end
    local ok, memory = pcall(function() return Stats:GetTotalMemoryUsageMb() end)
    if ok and type(memory)=="number" and memory==memory and math.abs(memory)<math.huge then stats.memoryMb=memory end
    local camera = Workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize
    local sockets = nil
    if Options.WorldSocketsEnabled() then
        sockets = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("SocketSpatialRegistry")).Stats()
    end
    local playerGui=Players.LocalPlayer and Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
    return {appearanceDebugActive=playerGui~=nil and playerGui:GetAttribute("Game1AppearanceDebugActive")==true, runtimeVersion=RuntimeVersion.Version, placeVersion=game.PlaceVersion, sockets=sockets,
        worldSocketsEnabled=Options.WorldSocketsEnabled(),
        counts=counts, stats=stats, viewport=viewport and {x=viewport.X,y=viewport.Y} or nil}
end
return table.freeze(Snapshot)
