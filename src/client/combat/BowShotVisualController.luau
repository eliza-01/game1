-- Client-only visual arrows. Local Release predicts a cosmetic flight; only
-- the server supplies authoritative contact. No per-frame raycasts or physics.
-- Bone-local sticking follows the proven RobloxLineage presentation principle.
local ContactSound = require(script.Parent.Parent:WaitForChild("audio"):WaitForChild("CombatContactSound"))
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Combat = ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("combat")
local Factory = require(Combat:WaitForChild("ArrowVisualFactory"))
local Policy = require(Combat:WaitForChild("BowProjectileConfig"))
local Contact = require(Combat:WaitForChild("BowContactPolicy"))
local Range = require(Combat:WaitForChild("BowRangeGeometry"))
local Geometry = require(Combat:WaitForChild("BowAimGeometry"))
local Catalog = require(ReplicatedStorage:WaitForChild("Game1Shared")
    :WaitForChild("weapon"):WaitForChild("ArrowRegistry"))

local Controller = {}
local started = false
local flights = {}
local attachedBones = {}
local renderConnection: RBXScriptConnection? = nil
local boneElapsed = 0
local folder: Folder? = nil

local function visualFolder(): Folder
    if folder and folder.Parent then return folder end
    local current = Workspace:FindFirstChild("Game1LocalArrows")
    if current and current:IsA("Folder") then
        folder = current
    else
        folder = Instance.new("Folder")
        folder.Name = "Game1LocalArrows"
        folder.Parent = Workspace
    end
    return folder :: Folder
end

local function frameAt(position: Vector3, direction: Vector3): CFrame
    local up = if math.abs(direction:Dot(Vector3.yAxis)) > 0.98 then Vector3.zAxis else Vector3.yAxis
    return CFrame.lookAt(position, position + direction, up)
end

local function nearestBone(target: Model, at: Vector3): Bone?
    local visual = target:FindFirstChild("Visual") or target:FindFirstChild("ImportedRig") or target
    local nearest: Bone? = nil
    local best = math.huge
    for _, node in ipairs(visual:GetDescendants()) do
        if node:IsA("Bone") then
            local d = (node.TransformedWorldCFrame.Position - at).Magnitude
            if d < best then best, nearest = d, node end
        end
    end
    return nearest
end

local function landscapeModel(part: BasePart): Model?
    local cursor = part.Parent
    while cursor and cursor ~= Workspace do
        if cursor:IsA("Model") and cursor:GetAttribute("LandscapeAuthoringTool") == "Game1LandscapePainter" then
            return cursor
        end
        cursor = cursor.Parent
    end
    return nil
end

-- Native weld for any rigid moving prop. Only bone-driven skinned characters
-- need client frame updates. A static object keeps the anchored cosmetic arrow.
local function weldToPart(visual: Model, hitPart: BasePart)
    local root = visual.PrimaryPart or visual:FindFirstChildWhichIsA("BasePart", true)
    if not root then return end
    for _, part in ipairs(visual:GetDescendants()) do
        if part:IsA("BasePart") then
            part.Anchored = false
            part.CanCollide = false
            part.CanTouch = false
            part.CanQuery = false
            part.Massless = true
            if part ~= root then
                local join = Instance.new("WeldConstraint")
                join.Name = "ArrowVisualWeld"
                join.Part0 = root
                join.Part1 = part
                join.Parent = root
            end
        end
    end
    local join = Instance.new("WeldConstraint")
    join.Name = "ArrowVisualWeld"
    join.Part0 = hitPart
    join.Part1 = root
    join.Parent = root
end

local function finish(entry: any)
    local visual: Model = entry.visual
    if not visual.Parent then return end
    -- Only confirmed flights reach finish; play even if there is no embeddable mesh.
    ContactSound.Play(entry.contactAudio,entry.point)
    local part: BasePart? = entry.hitPart
    local localContact: Vector3? = entry.hitLocal
    -- Never invent a surface from an actor's broad hitbox or its root pivot.
    if not part or not part:IsA("BasePart") or not part.Parent
        or typeof(localContact) ~= "Vector3" or not Contact.CanEmbed(part, entry.target) then
        visual:Destroy()
        return
    end
    local contact = part.CFrame:PointToWorldSpace(localContact)
    local chosenBone: Bone? = nil
    if entry.target and entry.target.Parent and entry.hitBone and entry.hitBone:IsA("Bone")
        and entry.hitBone:IsDescendantOf(entry.target) and typeof(entry.hitBoneLocal) == "Vector3" then
        -- Server captured a hitbox bone BEFORE damage triggered the Death pose;
        -- use that bone's actual local visual pose at the end of the flight.
        chosenBone = entry.hitBone
        contact = chosenBone.TransformedWorldCFrame:PointToWorldSpace(entry.hitBoneLocal)
    end
    -- A target that has travelled far from the frozen aim point was missed by
    -- the cosmetic flight. Do not visibly teleport the arrow across the map.
    if (contact - entry.point).Magnitude > Policy.MaxVisualAttachmentJump then
        visual:Destroy()
        return
    end
    local frame = Factory.ContactFrame(visual, contact, entry.direction,
        entry.penetrationStuds, part)
    Factory.Place(visual, frame, entry.correction)
    local target: Model? = entry.target
    if target and target.Parent then
        local bone = chosenBone or nearestBone(target, contact)
        if not bone then
            -- No reliable rig attachment: hide rather than let it float after Death.
            visual:Destroy()
            return
        end
        -- The CLIENT sees the actual animated Death pose. Take the local frame
        -- here, not from the server's potentially different Bone.Transform.
        local relative = bone.TransformedWorldCFrame:ToObjectSpace(visual:GetPivot())
        table.insert(attachedBones, {
            visual = visual,
            bone = bone,
            localFrame = relative,
            expires = os.clock() + Policy.StuckLifetime,
        })
    else
        local sway = landscapeModel(part)
        if sway then
            -- LandscapeSwayController uses Model:PivotTo on this parent, so its
            -- child arrow follows without a second per-frame animation loop.
            visual.Parent = sway
        elseif part.Anchored then
            -- Fixed world surface: leave anchored for a short visual lifetime.
        else
            weldToPart(visual, part)
        end
        Debris:AddItem(visual, Policy.StuckLifetime)
    end
end

local function step(dt: number)
    local now = Workspace:GetServerTimeNow()
    for index = #flights, 1, -1 do
        local entry = flights[index]
        local visual = entry.visual
        if not visual.Parent or (entry.predicted and (now >= entry.expiresAt
            or Players.LocalPlayer.Character ~= entry.character)) then
            visual:Destroy()
            table.remove(flights, index)
        else
            if entry.firstFrame then
                entry.firstFrame = nil
                entry.launchedAt = now -- show the nock before advancing flight
            end
            local t = math.clamp((now - entry.launchedAt) / entry.duration, 0, 1)
            local position = entry.origin:Lerp(entry.point, t)
            Factory.Place(visual, frameAt(position, entry.direction), entry.correction)
            -- A predicted endpoint is never a confirmed impact. Hold briefly
            -- there until the server confirms/rejects or the prediction expires.
            if t >= 1 and not entry.predicted then
                table.remove(flights, index)
                finish(entry)
            end
        end
    end
    boneElapsed += dt
    if boneElapsed >= Policy.BoneFollowStep then
        boneElapsed %= Policy.BoneFollowStep
        local clock = os.clock()
        for index = #attachedBones, 1, -1 do
            local entry = attachedBones[index]
            if clock >= entry.expires or not entry.bone.Parent or not entry.visual.Parent then
                entry.visual:Destroy()
                table.remove(attachedBones, index)
            else
                entry.visual:PivotTo(entry.bone.TransformedWorldCFrame * entry.localFrame)
            end
        end
    end
    if #flights == 0 and #attachedBones == 0 and renderConnection then
        renderConnection:Disconnect()
        renderConnection = nil
    end
end

local function appendFlight(entry)
    table.insert(flights, entry)
    while #flights + #attachedBones > Policy.MaxClientVisuals do
        local oldest = table.remove(flights, 1)
        if oldest then
            oldest.visual:Destroy()
        else
            local previous = table.remove(attachedBones, 1)
            if previous then previous.visual:Destroy() end
        end
    end
    if not renderConnection then
        renderConnection = RunService.RenderStepped:Connect(PerformanceProbe.Wrap("Combat.BowVisual", step))
    end
end

local function findPrediction(id: number): (any?, number?)
    for index, entry in ipairs(flights) do
        if entry.predicted and entry.clientAttackId == id then return entry, index end
    end
    return nil, nil
end

function Controller.Predict(character: Model, id: number, launch: Vector3, cameraOrigin: Vector3, direction: Vector3)
    if not started or Players.LocalPlayer.Character ~= character or findPrediction(id) then return end
    local root = character:FindFirstChild("RootCollider")
    if not root or not root:IsA("BasePart") or not Geometry.ValidateLaunch(root, launch) then return end
    local origin, aim = Geometry.Validate(root, cameraOrigin, direction)
    if not origin or not aim then return end
    local range = math.clamp(tonumber(character:GetAttribute("AttackRadius")) or Policy.MaxDistance, 1, Policy.MaxDistance)
    -- Two bounded cosmetic queries at Release only. No hitbox/target/damage
    -- information is sent by this path or used as a confirmed impact.
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {character}
    params.RespectCanCollide = false
    local hit = Workspace:Raycast(origin, aim * Range.CastDistance(root.Position, origin, range, Policy.MaxDistance), params)
    local point = if hit and Range.Within(root.Position, hit.Position, range) then hit.Position else origin + aim * range
    local delta = point - launch
    if delta.Magnitude <= 0.01 then return end
    if not Range.Within(root.Position, point, range) then
        point = launch + delta.Unit * math.min(delta.Magnitude, range)
    end
    local blocker = Workspace:Raycast(launch, point - launch, params)
    if blocker then point = blocker.Position end
    local span = point - launch
    if span.Magnitude <= 0.01 then return end
    local slug, row, speed = Factory.ActiveDefinition()
    local now = Workspace:GetServerTimeNow()
    local visual, correction = Factory.Create(row, slug, frameAt(launch, span.Unit), visualFolder())
    appendFlight({visual = visual, correction = correction, arrowSlug = slug,
        origin = launch, point = point, direction = span.Unit,
        duration = math.max(0.02, span.Magnitude / speed), launchedAt = now,
        predicted = true, firstFrame = true, clientAttackId = id, character = character,
        expiresAt = now + Policy.PredictionTimeoutSeconds})
end

local function accept(payload: any)
    if type(payload) ~= "table" or payload.schemaVersion ~= 1 then return end
    local own = payload.shooterUserId == Players.LocalPlayer.UserId
    local prediction, index
    if own and type(payload.clientAttackId) == "number" then
        prediction, index = findPrediction(payload.clientAttackId)
    end
    if payload.rejected then
        if prediction then
            prediction.visual:Destroy()
            table.remove(flights, index)
        end
        return
    end
    if typeof(payload.origin) ~= "Vector3" or typeof(payload.point) ~= "Vector3"
        or type(payload.duration) ~= "number" or type(payload.launchedAt) ~= "number" then return end
    local now = Workspace:GetServerTimeNow()
    if now - payload.launchedAt > payload.duration + Policy.StuckLifetime then return end
    local span = payload.point - payload.origin
    if span.Magnitude <= 0.01 or payload.duration <= 0 then return end
    local slug = tostring(payload.arrowSlug or "")
    local entry = {
        origin = payload.origin,
        point = payload.point,
        direction = span.Unit,
        duration = payload.duration,
        launchedAt = payload.launchedAt,
        contactAudio = payload.contactAudio,
        hitPart = payload.hitPart,
        hitLocal = payload.hitLocal,
        hitBone = payload.hitBone,
        hitBoneLocal = payload.hitBoneLocal,
        target = payload.target,
        penetrationStuds = payload.penetrationStuds,
    }
    if prediction then
        table.remove(flights, index)
        if prediction.visual.Parent and prediction.arrowSlug == slug then
            -- Reuse the same model. Keep the current position when it is on or
            -- near the confirmed path; otherwise correct onto that path. Never
            -- replay the shot from the nock after network confirmation.
            local position = prediction.visual:GetPivot().Position
            local axis = span.Unit
            local progress = (position - payload.origin):Dot(axis)
            local closest = payload.origin + axis * math.clamp(progress, 0, span.Magnitude)
            local localAge = math.max(0, now - prediction.launchedAt)
            local serverAge = math.max(0, now - payload.launchedAt)
            if progress < 0 or progress > span.Magnitude
                or (position - closest).Magnitude > Policy.PredictionCorrectionLimit then
                local t = math.clamp(math.max(localAge, serverAge) / payload.duration, 0, 1)
                position = payload.origin:Lerp(payload.point, t)
            end
            local remaining = (payload.point - position).Magnitude
            entry.origin = position
            entry.duration = math.max(0.02, remaining / (span.Magnitude / payload.duration))
            entry.launchedAt = now
            entry.direction = if remaining > 0.01 then (payload.point - position).Unit else axis
            entry.firstFrame = prediction.firstFrame
            entry.visual, entry.correction = prediction.visual, prediction.correction
            Factory.Place(entry.visual, frameAt(position, entry.direction), entry.correction)
        else
            prediction.visual:Destroy()
        end
    end
    if not entry.visual then
        local row = Catalog.arrows and Catalog.arrows[slug] or nil
        local t = math.clamp((now - payload.launchedAt) / payload.duration, 0, 1)
        entry.visual, entry.correction = Factory.Create(row, slug,
            frameAt(payload.origin:Lerp(payload.point, t), span.Unit), visualFolder())
    end
    appendFlight(entry)
end

function Controller.Start()
    if started then return end
    started = true
    local remotes = ReplicatedStorage:WaitForChild("Game1Remotes")
    remotes:WaitForChild("BowShotVisual").OnClientEvent:Connect(accept)
end

return table.freeze(Controller)
