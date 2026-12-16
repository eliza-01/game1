-- Shared Studio/runtime collision primitive. Visual MeshParts stay fixed; only
-- explicitly owned collision boxes follow their hinge, never stationary skin.
local Collision = {}
Collision.Owner = "Game1HouseHingeCollider"
Collision.Visual = "Game1HouseHingeVisual"
Collision.Closed = "Game1HouseHingeClosedLocal"
Collision.ClosedCanCollide = "Game1HouseHingeClosedCanCollide"
function Collision.Create(mesh, name, frame, size)
    local part = Instance.new("Part")
    part.Name = "__Game1HingeCollider_" .. mesh.Name .. "_" .. name
    part:SetAttribute(Collision.Owner,name)
    part:SetAttribute("Game1HouseHingeSource",mesh.Name)
    part.Size = Vector3.new(math.max(size.X,0.01),math.max(size.Y,0.01),math.max(size.Z,0.01))
    part.CFrame = frame
    part.Anchored = true
    part.Transparency = 1
    part.CastShadow = false
    part.Massless = true
    part.CollisionGroup = mesh.CollisionGroup
    part.Material = mesh.Material
    part.CanCollide = mesh.CanCollide
    part:SetAttribute(Collision.ClosedCanCollide, mesh.CanCollide)
    part.CanTouch = mesh.CanTouch
    part.CanQuery = mesh.CanQuery
    return part
end
function Collision.DisableVisual(mesh)
    mesh:SetAttribute(Collision.Visual,true)
    mesh.CanCollide = false
    mesh.CanTouch = false
    mesh.CanQuery = false
end
return table.freeze(Collision)
