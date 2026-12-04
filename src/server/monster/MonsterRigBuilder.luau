-- Preserve the published skeleton. Only the pinned old Gremlin publication
-- retains its previously validated native animation root adapter.
local MonsterRigBuilder = {}

local function bridgePinnedGremlin(visual: Model): number
    -- M684/M685 validated the old Gremlin with this hierarchy. Do not apply
    -- it to other published rigs: an added ancestor changes native clip binding.
    local bridged = 0
    for _, descendant in ipairs(visual:GetDescendants()) do
        if descendant:IsA("MeshPart") then
            local directBones = {}
            local animationRoot: Bone? = nil
            for _, child in ipairs(descendant:GetChildren()) do
                if child:IsA("Bone") then
                    if child.Name == "RootBone" then
                        animationRoot = child
                    else
                        table.insert(directBones, child)
                    end
                end
            end

            if #directBones > 0 then
                if not animationRoot then
                    animationRoot = Instance.new("Bone")
                    animationRoot.Name = "RootBone"
                    animationRoot.CFrame = CFrame.identity
                    animationRoot.Parent = descendant
                    animationRoot:SetAttribute("Game1RuntimeAnimationRoot", true)
                    bridged += 1
                end

                for _, bone in ipairs(directBones) do
                    -- Preserve the authored rest/world transform even if a source
                    -- asset already supplied a non-identity RootBone.
                    local authoredMeshLocal = bone.CFrame
                    bone.Parent = animationRoot
                    bone.CFrame = animationRoot.CFrame:Inverse() * authoredMeshLocal
                end
            end
        end
    end

    return bridged
end

-- Explicit publication-scoped compatibility, never guessed from bone names.
-- Keep the ID in sync with the FULL fingerprint policy in mnpc_lod_resource.py.
local GREMLIN_BRIDGE_MODEL_ID = "87741870449847"

function MonsterRigBuilder.Prepare(visual: Model, definition: any): number
    assert(type(definition) == "table", "Monster rig requires a published definition")
    local bridged = 0
    if definition.slug == "gremlin" and tostring(definition.modelAssetId) == GREMLIN_BRIDGE_MODEL_ID then
        bridged = bridgePinnedGremlin(visual)
    end
    visual:SetAttribute("Game1RuntimeAnimationRootBridgeCount", bridged)
    return bridged
end
return table.freeze(MonsterRigBuilder)
