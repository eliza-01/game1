-- Convert a skinned part's authored hinge-only surface bounds to separate
-- physical boxes. Never rotate or recenter the visual MeshPart itself.
local Collision = require(script.Parent.HouseHingeCollider)
local Studio = {}
local function vec(values)
    assert(type(values)=="table" and #values==3,"Invalid authored hinge bounds")
    return Vector3.new(values[1],values[2],values[3])
end
-- An imported skinned MeshPart.Size is an engine-local bounds envelope,
-- not the authored v3 geometry AABB. Validate invariant rest-Bone spacing instead;
-- Roblox may give a separately imported skinned MeshPart a different local origin.
local function publishedScale(mesh, names, anchors, placement)
    assert(type(anchors) == "table", mesh.Name .. ": missing authored hinge anchors; update Control Center")
    local measured = {}
    for _, name in names do
        local authored = vec(assert(anchors[name], mesh.Name .. ": missing authored hinge anchor " .. name))
        local bone = mesh:FindFirstChild(name, true)
        assert(bone and bone:IsA("Bone") and bone:IsDescendantOf(mesh),
            mesh.Name .. ": published hinge Bone missing: " .. name)
        table.insert(measured, {name=name, authored=authored, imported=bone.WorldCFrame.Position})
    end

    -- Published skinned MeshParts may have a local origin different from the
    -- house/armature pivot. Translation and rigid orientation therefore must
    -- not participate in scale validation. Pairwise hinge spacing is invariant
    -- to both and still detects non-uniform/incorrect publication scale.
    local ratios = {}
    for i = 1, #measured - 1 do
        for j = i + 1, #measured do
            local authoredDistance = (measured[i].authored - measured[j].authored).Magnitude
            if authoredDistance > 0.0001 then
                local importedDistance = (measured[i].imported - measured[j].imported).Magnitude
                local ratio = importedDistance / authoredDistance
                assert(ratio == ratio and ratio > 0.00001 and ratio < 1000,
                    mesh.Name .. ": invalid imported hinge scale")
                table.insert(ratios, ratio)
            end
        end
    end

    if #ratios == 0 then
        -- A mixed single-hinge door has no second moving Bone from which to
        -- establish an invariant distance. Its v3 envelope is only a scale
        -- fallback; absolute MeshPart bounds are deliberately not compared.
        local authoredDiagonal = vec(placement.size).Magnitude
        local importedDiagonal = mesh.Size.Magnitude
        assert(authoredDiagonal > 0.00001 and importedDiagonal > 0.00001,
            mesh.Name .. ": hinge geometry cannot establish imported scale")
        local scale = importedDiagonal / authoredDiagonal
        assert(scale == scale and scale > 0.00001 and scale < 1000,
            mesh.Name .. ": invalid imported hinge scale")
        return scale
    end

    table.sort(ratios)
    local scale = ratios[math.ceil(#ratios / 2)]
    for _, ratio in ratios do
        assert(math.abs(ratio - scale) <= math.max(0.005, scale * 0.02),
            mesh.Name .. ": published hinge spacing disagrees with authored FBX; check scale")
    end
    return scale
end

local function validEnvelope(mesh, placement)
    assert(placement and placement.version == 3,
        mesh.Name .. ": missing v3 placement; replace original FBX")
    local center, authoredSize = vec(placement.centerInPivot), vec(placement.size)
    for _, axis in {"X", "Y", "Z"} do
        local actual = mesh.Size[axis]
        assert(actual == actual and actual > 0 and actual < math.huge,
            mesh.Name .. ": invalid imported MeshPart size")
        assert(authoredSize[axis] >= 0 and authoredSize[axis] < math.huge
            and center[axis] == center[axis] and math.abs(center[axis]) < math.huge,
            mesh.Name .. ": invalid authored v3 envelope")
    end
    local positive = 0
    for _, axis in {"X", "Y", "Z"} do
        if authoredSize[axis] > 0.00001 then positive += 1 end
    end
    assert(positive >= 2, mesh.Name .. ": authored hinge mesh has no surface")
    return center, authoredSize
end

function Studio.Apply(mesh, names, bounds, anchors, mixed, placement, pivot, parent, settings)
    if not names or #names==0 then return end
    -- The skinned visual is intentionally No Collide.  Hinge physics is a
    -- separate authored Box contract and must not depend on MeshPart.CanCollide.
    -- An authored fully weighted single door has exactly the old box; its
    -- actual published dimensions are more authoritative than FBX.
    -- Only the legacy single-hinge door may use the whole MeshPart envelope.
    -- A single shutter still uses its authored hingeBounds; its MeshPart can
    -- contain the frame or other fixed geometry.
    local single = #names==1 and not mixed and names[1] == "door_01_hinge_socket"
    if settings.collisionFidelity ~= "Box" then
        error(mesh.Name .. ": hinged visuals require Box collision or No Collide + House Collision Blueprint")
    end
    if single then
        local part = Collision.Create(mesh,names[1],mesh.CFrame,mesh.Size)
        part.CanCollide = true
        part.CanQuery = true
        part.Parent=parent
    else
        assert(type(bounds) == "table", mesh.Name .. ": missing authored hinge surface bounds")
        validEnvelope(mesh, placement)
        local scale = publishedScale(mesh, names, anchors, placement)
        -- Independent skinned FBX imports may rotate their local AABB,
        -- changing each Size axis. The diagonal must still be plausible;
        -- otherwise matching Bone positions alone cannot prove the skin.
        local authoredDiagonal = vec(placement.size).Magnitude * scale
        local importedDiagonal = mesh.Size.Magnitude
        assert(authoredDiagonal > 0.00001
            and importedDiagonal >= authoredDiagonal * 0.5
            and importedDiagonal <= authoredDiagonal * 2,
            mesh.Name .. ": imported mesh geometry differs drastically from authored FBX; check publication")
        for _, name in names do
            local row=assert(bounds[name],mesh.Name..": missing bounds for "..name)
            local hinge = mesh:FindFirstChild(name, true)
            assert(hinge and hinge:IsA("Bone"), mesh.Name .. ": published hinge Bone missing: " .. name)
            local authoredAnchor = vec(assert(anchors[name], mesh.Name .. ": missing authored hinge anchor " .. name))
            local center, size = vec(row.centerInPivot), vec(row.size)
            local meshCenter, meshSize = vec(placement.centerInPivot), vec(placement.size)
            for _, axis in {"X", "Y", "Z"} do
                assert(size[axis] >= 0 and size[axis] < math.huge
                    and math.abs(center[axis] - meshCenter[axis]) + size[axis] / 2
                        <= meshSize[axis] / 2 + 0.02,
                    mesh.Name .. ": authored hinge bounds exceed mesh envelope: " .. name)
            end
            -- Anchor the box to the imported Bone, not to the imported
            -- carrier translation.  The authored centre is an offset from
            -- that hinge anchor in house space; this survives independent
            -- MeshPart origin rebasing during publication.
            -- The stored bounds are already converted to Roblox axes. The
            -- imported carrier CFrame contains the FBX up-axis conversion,
            -- so applying its rotation here would add a second 90-degree
            -- turn. Keep the authored offset in Roblox coordinates.
            local offset=(center-authoredAnchor)*scale
            local worldPosition=hinge.WorldCFrame.Position+offset
            -- The bounds are an AABB in house-pivot axes. Do not apply the
            -- Bone's roll here: root Bone roll describes the animation frame,
            -- while reusing it for the AABB rotates some shutters diagonally.
            -- The hinge service still rotates this closed box around the Bone.
            local frame=CFrame.new(worldPosition)
            local part=Collision.Create(mesh,name,frame,size*scale)
            part.CanCollide = true
            part.CanQuery = true
            part.Parent=parent
        end
    end
    Collision.DisableVisual(mesh)
end
return table.freeze(Studio)
