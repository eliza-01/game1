-- Read-only authoring experiment for one observed malformed source revision.
-- Do not relax ClipCompiler or publish this diagnostic copy.
local Trial = {}
local controls = {face_brow_l = true, face_brow_r = true, face_eye_l = true, face_eye_r = true}
Trial.Controls = controls
function Trial.IsKnownSource(profile)
    return profile.identity == "human_female" and profile.attack.clipId == "human_female__weapon__hands__attack__01"
        and profile.attack.assetId == "82219458610259"
        and profile.attack.sha256 == "a96cf157498c1356187e1495206714cb513d2e14304045fdbf6b0ca67155a10a"
end
function Trial.Normalize(source, parents)
    assert(source:IsA("KeyframeSequence"), "expected KeyframeSequence")
    local copy = assert(source:Clone(), "source clone failed")
    local ok, reason = pcall(function()
        local frames = copy:GetKeyframes()
        assert(#frames == 46, "unexpected source frame count")
        for _, frame in ipairs(frames) do
            local detached, parentPose, seen = {}, nil, {}
            local function visit(node)
                if not node:IsA("Pose") then return end
                if node.Name == "face_head" then
                    assert(not parentPose, "ambiguous face_head")
                    parentPose = node
                elseif controls[node.Name] then
                    assert(not seen[node.Name], "duplicate face control: " .. node.Name)
                    seen[node.Name] = true
                    assert(node.Parent == frame and #node:GetChildren() == 0 and node.Weight > 0
                        and node.CFrame ~= CFrame.identity and parents[node.Name] == "face_head", "unexpected detached face control: " .. node.Name)
                    detached[node.Name] = node
                end
                for _, child in ipairs(node:GetChildren()) do visit(child) end
            end
            for _, child in ipairs(frame:GetChildren()) do visit(child) end
            assert(parentPose, "missing face_head pose")
            for name in pairs(controls) do
                local node = assert(detached[name], "missing detached face control: " .. name)
                node.Parent = parentPose
            end
        end
    end)
    if not ok then copy:Destroy(); error(reason, 0) end
    return copy
end
return Trial
