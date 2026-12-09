-- The animation owns timing. Only resolve a replacement on a Common run
-- marker, once per actor sample, without touching physics or animation state.
local Workspace=game:GetService("Workspace")
local Audio=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("audio")
local Data=require(Audio:WaitForChild("SoundEnvironmentData"))
local Surface=require(Audio:WaitForChild("SurfaceSoundMaterial"))
local RunSurface={}
local bindings=Data.materials or {}
local enabled=next(bindings)~=nil
local radiusCache={}
local maxRadius=0
for _, rows in pairs(bindings) do
    for _, ref in pairs(rows) do
        local cue=Data.cues[ref]
        if cue then
            for _, variant in ipairs(cue.variants) do
                if variant.volume>0 then maxRadius=math.max(maxRadius,variant.distance) end
            end
        end
    end
end
local params=RaycastParams.new()
params.FilterType=Enum.RaycastFilterType.Exclude
params.RespectCanCollide=true
params.IgnoreWater=true
local FLOOR_SLACK=.65
local function commonStep(marker)
    return marker.event=="step" and type(marker.group)=="string" and marker.group:sub(1,1)==":"
end
-- A replacement group's roll-off distance must not be clipped by the old
-- fallback group's radius. Cache once per immutable runtime actor definition.
function RunSurface.Radius(actor)
    if not enabled then return actor.clipRadius end
    local cached=radiusCache[actor]
    if cached then return cached end
    local radius=actor.clipRadius
    if maxRadius>radius then
        for _, row in pairs(actor.clips) do
            if row.slot=="run" then
                for _, marker in ipairs(row.markers) do
                    if commonStep(marker) and (marker.surfaceGain or 1)>0 then
                        radiusCache[actor]=maxRadius;return maxRadius
                    end
                end
            end
        end
    end
    radiusCache[actor]=radius
    return radius
end
-- Only profiles with eligible Common run cues request surface warm-up.
function RunSurface.AppendWarmCues(actor,cues)
    if not enabled then return end
    local eligible=false
    for _,row in pairs(actor.clips) do
        if row.slot=="run" then
            for _,marker in ipairs(row.markers) do if commonStep(marker) then eligible=true;break end end
        end
        if eligible then break end
    end
    if not eligible then return end
    for _,source in ipairs({"terrain","assets"}) do
        local rows=bindings[source] or {}
        for _,family in ipairs({"earth","grass","snow","stone","sand","metal","wood"}) do
            local cue=Data.cues[rows[family]]
            if cue then cues[#cues+1]=cue end
        end
    end
end
function RunSurface.Resolve(model)
    if not enabled then return nil end
    local nav=model:FindFirstChild("NavigationRoot")
    local distance
    if nav then
        local root=model:FindFirstChild("RootCollider")
        if not nav:IsA("BasePart") or not root or not root:IsA("BasePart") then return nil end
        -- Character visual sole = bottom of the separate combat RootCollider.
        distance=nav.Position.Y-root.Position.Y+root.Size.Y*.5
    else
        nav=model:FindFirstChild("HumanoidRootPart")
        local humanoid=model:FindFirstChildOfClass("Humanoid")
        if not nav or not nav:IsA("BasePart") or not humanoid then return nil end
        -- MNPC navigation body uses Humanoid.HipHeight, NOT its combat OBB.
        distance=nav.Size.Y*.5+humanoid.HipHeight
    end
    if distance<=0 then return nil end
    params.FilterDescendantsInstances={model}
    params.CollisionGroup=nav.CollisionGroup
    local hit=Workspace:Raycast(nav.Position,Vector3.new(0,-(distance+FLOOR_SLACK),0),params)
    if not hit or hit.Normal.Y<=.2 then return nil end
    local source,family=Surface.Classify(hit.Instance,hit.Material)
    local ref=source and family and bindings[source] and bindings[source][family]
    return ref and Data.cues[ref] or nil
end
-- Only one ray per actual crossing sample (including layered markers).
-- Unique actor steps, all non-run markers and an explicitly chosen variant
-- in the very same group keep their existing audio and gain.
function RunSurface.ForSample(model,row)
    if not enabled or not row or row.slot~="run" then return nil end
    local checked,replacement=false,nil
    return function(marker)
        if not commonStep(marker) then return marker end
        if not checked then replacement=RunSurface.Resolve(model);checked=true end
        if replacement and replacement.group~=marker.group then return replacement,marker.surfaceGain end
        return marker
    end
end
return table.freeze(RunSurface)
