-- Shared by Edit Mode and runtime.
local Geometry = require(script.Parent:WaitForChild("SocketVolumeGeometry"))
local Bindings = {}
Bindings.RootAnchor = "$root"
local function shutter(key)
    return key:match("^window_%d%d_shutter_0[12]_socket$") ~= nil and key:sub(8,9) ~= "00"
end
function Bindings.Stable(key)
    return key=="door_01_hinge_socket" or shutter(key) or key=="windmill_door_handle_socket"
end
function Bindings.Identity(model)
    local slug = model:GetAttribute("Game1RealEstateSlug")
    if typeof(slug)=="string" then return "real_estate",slug end
    slug = model:GetAttribute("Game1DecoAssetSlug") or model:GetAttribute("LandscapeAssetSlug")
    if typeof(slug)=="string" then return "location_assets",slug end
end
function Bindings.Owner(instance)
    local node = instance
    while node do
        if node:IsA("Model") and Bindings.Identity(node) then return node end
        node = node.Parent
    end
end
-- Match the existing publication owner policy: the door mesh owns its hinge,
-- otherwise the first case-insensitively sorted moving mesh. No handle marker
-- or descendant traversal order participates. Reject unrelated/ambiguous rigs.
local HOUSE_HINGE="door_01_hinge_socket"
local function doorHinge(owner, copies)
    local door=owner:FindFirstChild("DoorAssembly")
    if not door or not door:IsA("Model") or (door:GetAttribute("Game1DoorPivotMode")~="rigid_model" and door:GetAttribute("Game1DoorPivotMode")~="bone_skin") then return false end
    local candidates={}
    local seen={}
    local carrierSeen=false
    for _, copy in ipairs(copies) do
        local part=copy.Parent
        -- Runtime LOD preserves the authored Bone under a technical Part.
        if not copy:IsA("Bone") or not part or not part:IsA("BasePart") then return false end
        if copy:IsDescendantOf(door) then
            local name=part.Name
            local lower=name:lower()
            if seen[lower] then return false end
            seen[lower]=true
            table.insert(candidates,{bone=copy,name=name,lower=lower})
        elseif not carrierSeen and part:GetAttribute("Game1HouseRigCarrier")==true and part.Name=="rig_carrier" then
            carrierSeen=true
        else
            return false
        end
        -- An independent technical carrier may keep a hinge when a house
        -- has no static sockets. It is not a moving door or action anchor.
    end
    table.sort(candidates,function(a,b)
        if a.name=="door" then return b.name~="door" end
        if b.name=="door" then return false end
        return a.lower<b.lower
    end)
    return candidates[1] and candidates[1].bone or false
end
function Bindings.Anchors(owner)
    local anchors = {[Bindings.RootAnchor]=owner}
    local hingeCopies={}
    for _, item in ipairs(owner:GetDescendants()) do
        if item:IsA("Attachment") then
            if anchors[item.Name] ~= nil then anchors[item.Name]=false else anchors[item.Name]=item end
            if item.Name==HOUSE_HINGE then table.insert(hingeCopies,item) end
        end
    end
    if Bindings.Identity(owner)=="real_estate" and #hingeCopies>0 then
        anchors[HOUSE_HINGE]=doorHinge(owner,hingeCopies)
    end
    return anchors
end
function Bindings.AnchorFrame(anchor, stable)
    if not anchor or not anchor.Parent then return nil end
    if anchor:IsA("Model") then return anchor:GetPivot() end
    -- House hinges never move their owning MeshPart. Rest-frame OBBs stay
    -- on the aperture, independent of the client-local Bone.Transform.
    if stable and anchor:IsA("Bone") and (anchor.Name==HOUSE_HINGE or shutter(anchor.Name)) then
        return anchor.WorldCFrame
    end
    if stable then
        local node=anchor
        while node and node:IsA("Attachment") do
            if node:IsA("Bone") and node.Name=="windmill_door_socket" then
                local parent=node.Parent
                local rest=if parent:IsA("Bone") then parent.TransformedWorldCFrame*node.CFrame elseif parent:IsA("BasePart") then parent.CFrame*node.CFrame else node.WorldCFrame
                local actual=if anchor:IsA("Bone") then anchor.TransformedWorldCFrame else anchor.WorldCFrame
                return rest*node.TransformedWorldCFrame:ToObjectSpace(actual)
            end
            node=node.Parent
        end
    end
    return if anchor:IsA("Bone") then anchor.TransformedWorldCFrame else anchor.WorldCFrame
end
function Bindings.World(owner, anchor, volume, stable)
    if not anchor or (anchor~=owner and not anchor:IsDescendantOf(owner)) then return nil end
    local frame = Bindings.AnchorFrame(anchor, stable)
    if not frame then return nil end
    return Geometry.Frame(frame, volume, owner:GetScale())
end
return table.freeze(Bindings)
