-- Authoring only. Accept a KeyframeSequence and an explicit, verified skeleton
-- mask. Never edit the source clip, publish an asset or touch a live rig.
local Compiler = {}

function Compiler.UpperBody(source, parents, upper, priority, sourceCarrier, allowSyntheticRoot)
    assert(source:IsA("KeyframeSequence"), "expected KeyframeSequence")
    assert(not sourceCarrier or (sourceCarrier ~= "" and parents[sourceCarrier] == nil), "carrier collides with authored bone")
    local derived = source:Clone()
    assert(derived, "source clip cannot be cloned")
    local ok, result = pcall(function()
        local report = {frames = 0, duration = 0, kept = 0, removed = 0, structural = 0, active = {}, carrierKeys = 0, carrierActiveKeys = 0, carrierNonIdentityKeys = 0}
        for _, frame in ipairs(derived:GetKeyframes()) do
            report.frames = report.frames + 1
            report.duration = math.max(report.duration, frame.Time)
            local seen = {}
            local function visit(pose, parentName, depth, insideCarrier, parentPath)
                local name = pose.Name
                local path = parentPath .. "/" .. name
                local known = parents[name] ~= nil
                local carrier = not known and depth == 0 and name == sourceCarrier
                local synthetic = not known and allowSyntheticRoot and name == "RootBone"
                    and parentName == "" and (depth == 0 or (depth == 1 and insideCarrier))
                assert(pose.Weight >= 0 and pose.Weight <= 1, "invalid pose weight: " .. name)
                if known then
                    assert(not seen[name], "ambiguous pose: " .. name)
                    seen[name] = true
                    assert(parents[name] == parentName, "pose parent mismatch: " .. path .. " expected=" .. parents[name] .. " actual=" .. parentName)
                    parentName = name
                else
                    -- The registered source armature is an FBX hierarchy wrapper,
                    -- not an authored bone. Imported clips may give it weight 1.
                    -- Neutralize only that explicit root in the derived candidate;
                    -- native parity still has to prove that this is safe.
                    if carrier then
                        assert(not seen[name], "ambiguous carrier: " .. name)
                        seen[name] = true
                        report.carrierKeys = report.carrierKeys + 1
                        if pose.Weight > 0 then report.carrierActiveKeys = report.carrierActiveKeys + 1 end
                        if pose.CFrame ~= CFrame.identity then report.carrierNonIdentityKeys = report.carrierNonIdentityKeys + 1 end
                    elseif synthetic then
                        assert(not seen[name], "ambiguous synthetic root: " .. name)
                        seen[name] = true
                        -- A live MNPC synthetic RootBone can be animated. Without
                        -- live topology, only a neutral wrapper is safe to stage.
                        assert(pose.CFrame == CFrame.identity, "moving synthetic root: " .. name)
                    else
                        assert(pose.Weight == 0, "unknown active pose: " .. path)
                        assert(depth == 0, "unknown nested pose: " .. name)
                    end
                end
                local keep = known and upper[name]
                local childKept = false
                for _, child in ipairs(pose:GetChildren()) do
                    assert(child:IsA("Pose"), "unexpected pose child: " .. child.ClassName)
                    if carrier or synthetic then
                        assert(parents[child.Name] == "" or (carrier and allowSyntheticRoot and child.Name == "RootBone"),
                            "unexpected carrier child: " .. path .. "/" .. child.Name)
                    end
                    if visit(child, parentName, depth + 1, carrier, path) then childKept = true end
                end
                if keep then
                    if pose.Weight > 0 then
                        report.kept = report.kept + 1
                        report.active[name] = true
                    end
                    return true
                end
                if pose.Weight > 0 then report.removed = report.removed + 1 end
                if childKept then
                    -- Roblox's own exporter already uses zero-weight ancestors
                    -- to retain paths without animating the parent joint.
                    pose.Weight = 0
                    pose.CFrame = CFrame.identity
                    report.structural = report.structural + 1
                    return true
                end
                pose:Destroy()
                return false
            end
            for _, child in ipairs(frame:GetChildren()) do
                if child:IsA("Pose") then
                    visit(child, "", 0, false, "")
                else
                    assert(child:IsA("KeyframeMarker"), "unexpected keyframe child: " .. child.ClassName)
                end
            end
        end
        assert(report.frames >= 2 and report.duration > 0 and report.kept > 0, "empty or untimed upper layer")
        derived.Priority = priority
        return report
    end)
    if not ok then
        derived:Destroy()
        error(result, 0)
    end
    return derived, result
end

return Compiler
