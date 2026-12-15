-- Convert a skinned part's authored hinge-only surface bounds to separate
-- physical boxes. Never rotate or recenter the visual MeshPart itself.
local Collision = require(script.Parent.HouseHingeCollider)
local Studio = {}
local function vec(values)
    assert(type(values)=="table" and #values==3,"Invalid authored hinge bounds")
    return Vector3.new(values[1],values[2],values[3])
end
local function localBounds(mesh, pivot)
    local lower = Vector3.new(math.huge,math.huge,math.huge)
    local upper = -lower
    for _, x in {-1,1} do
        for _, y in {-1,1} do
            for _, z in {-1,1} do
                local corner = mesh.CFrame:PointToWorldSpace(mesh.Size*Vector3.new(x,y,z)/2)
                local point = pivot:PointToObjectSpace(corner)
                lower = Vector3.new(math.min(lower.X,point.X),math.min(lower.Y,point.Y),math.min(lower.Z,point.Z))
                upper = Vector3.new(math.max(upper.X,point.X),math.max(upper.Y,point.Y),math.max(upper.Z,point.Z))
            end
        end
    end
    return (lower+upper)/2,upper-lower
end
function Studio.Apply(mesh, names, bounds, mixed, placement, pivot, parent, settings)
    if not names or #names==0 then return end
    if mesh.CanCollide then
        -- An authored fully weighted single door has exactly the old box;
        -- its actual published dimensions are more authoritative than FBX.
        local single = #names==1 and not mixed
        if settings.collisionFidelity ~= "Box" then
            error(mesh.Name .. ": hinged visuals require Box collision or No Collide + House Collision Blueprint")
        end
        if single then
            local part = Collision.Create(mesh,names[1],mesh.CFrame,mesh.Size)
            part.Parent=parent
        else
            assert(bounds and placement and placement.version==3,mesh.Name..": missing hinge surface bounds; replace original FBX")
            local actualCenter,actualSize=localBounds(mesh,pivot)
            local declaredCenter,declaredSize=vec(placement.centerInPivot),vec(placement.size)
            local ratios={}
            for _, axis in {"X","Y","Z"} do
                if declaredSize[axis]>0.00001 then table.insert(ratios,actualSize[axis]/declaredSize[axis]) end
            end
            assert(#ratios>=2,mesh.Name..": invalid hinge bounds scale")
            local scale=ratios[1]
            for _, ratio in ratios do
                assert(math.abs(ratio-scale)<=math.max(0.005,scale*0.02),mesh.Name..": hinge bounds disagree with imported geometry; check FBX axis/scale")
            end
            assert((actualCenter-declaredCenter*scale).Magnitude<=math.max(0.05,actualSize.Magnitude*0.02),
                mesh.Name..": hinge bounds centre disagrees with imported geometry; check shared pivot")
            for _, name in names do
                local row=assert(bounds[name],mesh.Name..": missing bounds for "..name)
                local frame=pivot*CFrame.new(vec(row.centerInPivot)*scale)
                local part=Collision.Create(mesh,name,frame,vec(row.size)*scale)
                part.Parent=parent
            end
        end
    end
    Collision.DisableVisual(mesh)
end
return table.freeze(Studio)
