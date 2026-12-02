-- Owns only the physical suspension of an idle, invisible shell. No health,
-- position, population or combat ownership. The demand scheduler calls it.
local Sleep = {}

local function grounded(agent)
    -- Custom navigation rigs can report Air even when resting on a static
    -- surface. Validate support directly only at admission, never while asleep.
    local root, humanoid = agent.root, agent.humanoid
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {agent.model}
    params.RespectCanCollide = true
    params.CollisionGroup = root.CollisionGroup
    params.IgnoreWater = true
    local depth = root.Size.Y * 0.5 + math.max(0, humanoid.HipHeight) + 0.35
    local hit = game:GetService("Workspace"):Raycast(root.Position, Vector3.new(0,-depth,0), params)
    local support = hit and hit.Instance
    return support ~= nil and hit.Normal.Y > 0.5
        and (support:IsA("Terrain") or (support:IsA("BasePart") and support.Anchored))
end

function Sleep.Try(record, agent)
    if record.motion or not record.callbacks.pauseWander then return false end
    local root, humanoid = agent.root, agent.humanoid
    if not root or not root.Parent or root.Anchored or not humanoid or not humanoid.Parent
        or root.AssemblyLinearVelocity.Magnitude > 0.5
        or root.AssemblyAngularVelocity.Magnitude > 0.5 then return false end
    if not grounded(agent) or not record.callbacks.pauseWander() then return false end
    record.motion = {root=root, agent=agent}
    agent.physicalSleep = true
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    root.Anchored = true
    return true
end

function Sleep.Wake(record, resume)
    local motion = record.motion
    if not motion then return end
    record.motion = nil
    motion.agent.physicalSleep = nil
    local root = motion.root
    if root.Parent then
        root.Anchored = false
        local ok, err = pcall(function() root:SetNetworkOwner(nil) end)
        if not ok then warn("[game1][physical-sleep] network owner: " .. tostring(err)) end
    end
    if resume then record.callbacks.resumeWander() end
end
return table.freeze(Sleep)
