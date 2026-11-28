--!strict
-- Visual-only adapter to the existing LocationWorldStreamer; NO tick or
-- independent distance calculations. All rig_carrier Bones, attachments,
-- animation controllers, fire and lights remain server-owned in Workspace.
-- Recreated visual meshes are welded to their original Part proxies.
local Workspace = game:GetService("Workspace")
local Adapter = {}
local Job = require(script.Parent:WaitForChild("LodAssemblyJob"))

function Adapter.Register(record: any, paths: any, changed: any)
    local names = {}
    for _, spec in ipairs(record.components) do names[spec.name]=true end
    local connections = {}
    local function invalidate()
        record.bindingInvalid=true
        record.prototypeDirty=true
        record.prototypeEpoch=(record.prototypeEpoch or 0)+1
        changed(record)
    end
    paths:Add(record.modelPath,function(instance)
        for _, connection in ipairs(connections) do connection:Disconnect() end
        table.clear(connections)
        local root = if instance and instance:IsA("Model") then instance else nil
        record.liveRoot=root
        invalidate()
        if not root then return end
        local function onProxyChanged(obj)
            if record.liveRoot==root and obj:IsA("Part") and names[obj.Name] then invalidate() end
        end
        connections[1]=root.DescendantAdded:Connect(onProxyChanged)
        connections[2]=root.DescendantRemoving:Connect(onProxyChanged)
    end)
end

function Adapter.Prepare(prototype: Model, record: any, paint: any, asset: any, metadata: any): (any?, string?)
    local root = record.liveRoot
    if not root then return nil, "root unavailable" end
    local job = Job.new(function(work)
        local bundle = work:Own(Instance.new("Folder"))
        bundle.Name = "__Game1RuntimeVisuals"
        work.bundle = bundle
        work:Unit()
        for _, spec in ipairs(record.components) do
            local proxy = root:FindFirstChild(spec.name, true)
            local source = metadata.childrenByName[spec.name]
            if not proxy or not proxy:IsA("Part") or not source or not source:IsA("MeshPart") then
                work.retryable = true
                error("component unavailable")
            end
            work:Unit()
            local part = work:Own(source:Clone(), "meshClones")
            work:Unit()
            part.Size = proxy.Size
            part.CFrame = proxy.CFrame
            part.Anchored = false
            part.CanCollide = false
            part.CanTouch = false
            part.CanQuery = false
            paint(part, asset)
            work:Unit()
            part.Parent = bundle
            work:Unit()
            local joint = work:Own(Instance.new("Weld"), "weldCreates")
            joint.Name = "Game1VisualProxyWeld"
            joint.C0 = CFrame.identity
            joint.C1 = CFrame.identity
            joint.Part1 = part
            joint.Parent = part
            -- Part0 remains unset until atomic commit, so staging never joins
            -- a server-owned assembly or changes the active physical rig.
            work.links[#work.links+1] = {proxy=proxy, part=part, joint=joint, name=spec.name}
            work:Unit()
        end
    end)
    job.root = root
    job.links = {}
    return job, nil
end

function Adapter.RootAlive(job: any, record: any): boolean
    return record.liveRoot == job.root and job.root:IsDescendantOf(Workspace)
end

-- Validate every link before mutating anything. This is an explicitly reserved
-- non-yielding commit batch (at most 64 proxy validations and 64 bindings).
function Adapter.BindForCommit(job: any, record: any): boolean
    if not Adapter.RootAlive(job, record) then return false end
    for _, entry in ipairs(job.links) do
        if job.root:FindFirstChild(entry.name, true) ~= entry.proxy then return false end
    end
    for _, entry in ipairs(job.links) do
        entry.part.Size = entry.proxy.Size
        entry.part.CFrame = entry.proxy.CFrame
        entry.joint.Part0 = entry.proxy
    end
    return true
end

return table.freeze(Adapter)
