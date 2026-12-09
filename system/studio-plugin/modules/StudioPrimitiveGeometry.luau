local Primitive = {}
function Primitive.ShapeOf(part: Instance): string
    if part:IsA("Part") then
        -- Studio now creates wedges as Part.Shape, not only as WedgePart.
        -- Normalize both representations to the existing Blueprint shape IDs.
        local shape = part.Shape
        if shape == Enum.PartType.Block then return "Block" end
        if shape == Enum.PartType.Ball then return "Ball" end
        if shape == Enum.PartType.Cylinder then return "Cylinder" end
        if shape == Enum.PartType.Wedge then return "Wedge" end
        if shape == Enum.PartType.CornerWedge then return "CornerWedge" end
        error("Unsupported primitive Part.Shape: " .. tostring(shape) .. " (" .. part:GetFullName() .. ")")
    end
    if part:IsA("WedgePart") then return "Wedge" end
    if part:IsA("CornerWedgePart") then return "CornerWedge" end
    error("Select only Part, WedgePart or CornerWedgePart; MeshPart is not a supported primitive")
end

function Primitive.Create(shape: string): BasePart
    if shape == "Wedge" then return Instance.new("WedgePart") end
    if shape == "CornerWedge" then return Instance.new("CornerWedgePart") end
    local part = Instance.new("Part")
    if shape == "Ball" then part.Shape = Enum.PartType.Ball
    elseif shape == "Cylinder" then part.Shape = Enum.PartType.Cylinder
    elseif shape ~= "Block" then part:Destroy(); error("Unsupported primitive shape: " .. tostring(shape)) end
    return part
end
return table.freeze(Primitive)
