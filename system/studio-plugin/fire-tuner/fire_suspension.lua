-- Edit-only batch operation. Never create or simulate a physical constraint.
local SystemFolders = (__GAME1_SYSTEM_FOLDERS__)
local Pose = (__GAME1_SUSPENSION_POSE__)
local Sync = {}

local function isLantern(model)
    local slug = model:GetAttribute("LandscapeAssetSlug")
    return model:GetAttribute("LandscapeAuthoringTool") == "Game1LandscapePainter"
        and type(slug) == "string" and string.match(string.lower(slug), "^lantern") ~= nil
        and model:GetAttribute("LandscapeTetherEnabled") == true
        and model:GetAttribute("LandscapeSwayEnabled") == true
end

local function sameFrame(a, b)
    local relative = a:ToObjectSpace(b)
    local _, angle = relative:ToAxisAngle()
    return relative.Position.Magnitude < 0.0001 and math.abs(angle) < 0.0001
end

local function prepare(model)
    local anchor = model:GetAttribute("LandscapeSurfacePoint")
    local line = model:FindFirstChild("LandscapeAttachmentLine")
    local proxy = model:FindFirstChild("LandscapeSwayTarget")
    if typeof(anchor) ~= "Vector3" or not line or not line:IsA("Part")
        or line:GetAttribute("Game1LandscapeAttachment") ~= true
        or not proxy or not proxy:IsA("BasePart")
        or proxy:GetAttribute("Game1LandscapeSwayTarget") ~= true then
        return nil, "missing anchor/tether/sway target; repair with Landscape Painter Apply"
    end
    -- Preserve the existing authoring contract. Do not silently relocate an
    -- obsolete stem mount or turn its world anchor into a different anchor.
    if model:GetAttribute("LandscapeAnchorKind") == "stem" then
        local link = model:FindFirstChild("LandscapeAnchorStem")
        local localPoint = model:GetAttribute("LandscapeStemLocalPoint")
        local parent = model.Parent
        local branch = parent and parent.Name == "Attachments" and parent.Parent
        if not branch or not branch:IsA("Model")
            or branch:GetAttribute("AuthoringTool") ~= "Game1LandscapePainter"
            or model:GetAttribute("LandscapeBranchStrokeId") ~= branch:GetAttribute("StrokeId")
            or not link or not link:IsA("ObjectValue") or not link.Value or not link.Value:IsA("BasePart")
            or not link.Value:IsDescendantOf(branch) or typeof(localPoint) ~= "Vector3"
            or (link.Value.CFrame:PointToWorldSpace(localPoint) - anchor).Magnitude > 0.01 then
            return nil, "stale stem anchor; repair with Landscape Painter Apply"
        end
    end
    local pivot = model:GetPivot()
    if (pivot.Position - anchor).Magnitude <= 0.025 then
        return nil, "tether too short; repair with Landscape Painter Apply"
    end
    if (proxy.Position - pivot.Position).Magnitude < 0.015 then
        return nil, "undefined gravity direction; repair sway target with Landscape Painter Apply"
    end
    -- PivotTo also moves the owned tether. Save its original state and
    -- restore its two endpoints separately after the model rotation.
    local rest = Pose.GravityPose(model, anchor, pivot)
    local frame, length = Pose.LineFrame(anchor, rest.Position)
    if not frame then return nil, "invalid rest tether" end
    if sameFrame(pivot, rest) and sameFrame(line.CFrame, frame)
        and math.abs(line.Size.X - length) < 0.0001 then return false end
    return {model=model, anchor=anchor, pivot=pivot, rest=rest, line=line,
        lineFrame=line.CFrame, lineSize=line.Size}
end

function Sync.Sync(workspace, history)
    local folder = SystemFolders.Find(workspace, "Game1LandscapeDecor")
    if not folder then return "No Landscape Painter placements found" end
    local plans = {}
    local unchanged, skipped = 0, 0
    for _, model in ipairs(folder:GetDescendants()) do
        if model:IsA("Model") and isLantern(model) then
            local plan, reason = prepare(model)
            if plan then
                table.insert(plans, plan)
            elseif plan == false then
                unchanged = unchanged + 1
            else
                skipped = skipped + 1
                warn("[SuspensionSync] " .. model:GetFullName() .. ": " .. reason)
            end
        end
    end
    if #plans > 0 then
        local recording = assert(history:TryBeginRecording("Game1LanternRestPose", "Sync hanging lanterns"),
            "Finish active Studio edit first")
        local applied = 0
        local ok, reason = pcall(function()
            for i, plan in ipairs(plans) do
                applied = i
                plan.model:PivotTo(plan.rest)
                Pose.PositionLine(plan.model, plan.anchor, plan.rest.Position)
            end
        end)
        if not ok then
            for i = applied, 1, -1 do
                local plan = plans[i]
                plan.model:PivotTo(plan.pivot)
                plan.line.Size = plan.lineSize
                plan.line.CFrame = plan.lineFrame
            end
            history:FinishRecording(recording, Enum.FinishRecordingOperation.Cancel)
            error(reason)
        end
        history:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
    end
    local message = string.format("Synced: %d · unchanged: %d · skipped: %d", #plans, unchanged, skipped)
    print("[SuspensionSync] " .. message)
    return message
end

return Sync
