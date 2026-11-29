-- Explicit per-placement transform adoption. The edited MeshPart is the source
-- of truth. Roblox Model:GetScale() is uniform: never call ScaleTo here.
local Geometry = require(script.Parent.StudioLocationCollisionTransform)
local Adopt = {}

local function close(a: CFrame, b: CFrame): boolean
    return (a.Position-b.Position).Magnitude <= 0.003
        and a.LookVector:Dot(b.LookVector) >= 0.99999
        and a.UpVector:Dot(b.UpVector) >= 0.99999
end

function Adopt.Inspect(root: Model, mesh: MeshPart, entry: any): (any?, string?)
    if not root or not mesh or not entry.collisionBlueprint
        or entry.collisionBlueprint.schemaVersion ~= 2 then return nil end
    if entry.rigManifest and entry.rigManifest.rigKind ~= "static" then return nil end
    local resolved, anchor = pcall(Geometry.Resolve, root, entry.collisionBlueprint)
    if not resolved or anchor.mesh ~= mesh then return nil end
    local localPivot = anchor.anchorFrame:Inverse()
    local offset = localPivot.Position
    local ratio = anchor.ratios
    local desired = mesh.CFrame * CFrame.new(offset.X*ratio.X,offset.Y*ratio.Y,offset.Z*ratio.Z)
        * localPivot.Rotation
    local oldPivot = root:GetPivot()
    local scale = root:GetScale()
    local manualSize = (ratio - Vector3.new(scale,scale,scale)).Magnitude > math.max(0.003,scale*0.003)
    if not manualSize and close(oldPivot,desired) then return nil end
    if mesh.Parent ~= root or (root.PrimaryPart ~= nil and root.PrimaryPart ~= mesh) then
        return nil,"Transform Sync: требуется однозначный MeshPart / Model pivot"
    end
    local collisionParts = {}
    for _, obj in ipairs(root:GetDescendants()) do
        if obj == mesh then continue end
        if obj.Parent == root and obj:GetAttribute("Game1LocationCollisionOwned") == true
            and obj:IsA("BasePart") and not obj:IsA("MeshPart") and #obj:GetChildren() == 0 then
            collisionParts[obj]={frame=obj.CFrame,size=obj.Size,id=obj:GetAttribute("Game1LocationCollisionPartId")}
            continue
        end
        if obj.Parent == mesh and (obj:IsA("SurfaceAppearance") or obj:IsA("Texture")
            or obj:IsA("Decal")) then continue end
        return nil,"Transform Sync: дополнительные Parts, сокеты или rig требуют ручной проверки"
    end
    return {root=root,mesh=mesh,primary=root.PrimaryPart,oldPivot=oldPivot,collisionParts=collisionParts,
        oldWorldPivot=root.WorldPivot,oldOffset=mesh.PivotOffset,scale=scale,
        frame=mesh.CFrame,size=mesh.Size,desired=desired,ratios=ratio,committed=false}
end

function Adopt.Prepare(ref: any): any
    local previous = ref.transformPlan
    if not previous or not ref.row.needsTransform or not ref.row.canSync then
        error("Transform Sync requires a verified static single-MeshPart placement; Scan again")
    end
    local plan = Adopt.Inspect(ref.root,ref.part,ref.entry)
    if not plan or plan.mesh ~= previous.mesh or plan.primary ~= previous.primary
        or plan.oldPivot ~= previous.oldPivot or plan.oldWorldPivot ~= previous.oldWorldPivot
        or plan.oldOffset ~= previous.oldOffset or plan.scale ~= previous.scale
        or plan.frame ~= previous.frame or plan.size ~= previous.size
        or not close(plan.desired,previous.desired) then
        error("Transform Sync evidence changed since Scan; Place unchanged")
    end
    if ref.root:GetAttribute("Game1DecoInstanceId") ~= ref.row.placementId
        or ref.root:GetAttribute("Game1DecoAssetSlug") ~= ref.entry.slug then
        error("Transform Sync placement identity changed since Scan")
    end
    for part,old in pairs(previous.collisionParts) do
        local now = plan.collisionParts[part]
        if not now or now.frame ~= old.frame or now.size ~= old.size or now.id ~= old.id then
            error("Transform Sync collision changed since Scan")
        end
    end
    for part in pairs(plan.collisionParts) do
        if not previous.collisionParts[part] then error("Transform Sync collision changed since Scan") end
    end
    return plan
end

function Adopt.Commit(plan: any)
    local root,mesh = plan.root,plan.mesh
    if mesh.CFrame ~= plan.frame or mesh.Size ~= plan.size or root:GetPivot() ~= plan.oldPivot
        or root.PrimaryPart ~= plan.primary or root:GetScale() ~= plan.scale then
        error("Transform Sync placement changed before commit")
    end
    plan.committed = true
    -- Change only pivot metadata, not world geometry. Explicit WorldPivot also
    -- prevents a previously implicit bounding-box pivot from moving when a
    -- missing generated collision Part is added back.
    if plan.primary == mesh then
        mesh.PivotOffset = mesh.CFrame:ToObjectSpace(plan.desired)
    else
        root.WorldPivot = plan.desired
    end
    Adopt.AssertCurrent(plan)
end

function Adopt.AssertCurrent(plan: any)
    if plan.mesh.Size ~= plan.size or plan.mesh.CFrame ~= plan.frame
        or plan.root.PrimaryPart ~= plan.primary or plan.root:GetScale() ~= plan.scale
        or not close(plan.root:GetPivot(),plan.desired) then
        error("Transform Sync changed visual geometry or failed pivot adoption")
    end
end

function Adopt.Rollback(plan: any)
    if not plan.committed then return end
    if plan.primary == plan.mesh then
        plan.mesh.PivotOffset = plan.oldOffset
    else
        plan.root.WorldPivot = plan.oldPivot
    end
end

return table.freeze(Adopt)
