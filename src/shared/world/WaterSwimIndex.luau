-- M771: one event-maintained spatial index per VM. Independent of visual LOD,
-- transparency, generated images, CanQuery and Water Tuner preview rendering.
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")
local Grid = require(script.Parent:WaitForChild("SpatialEnvelopeGrid"))
local Profile = require(script.Parent:WaitForChild("WaterProfile"))
local Policy = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("SurfaceSwimmingPolicy"))
local Index = {}
local grid = Grid.new(64)
local rows = {}
local started = false

local function refresh(part, row)
    grid:Remove(part)
    row.frame = nil
    if not Profile.ValidatePart(part) then return end
    local cf, size = part.CFrame, part.Size
    local n = cf.UpVector
    if n.Y < Policy.MinimumUpY then return end
    local top = cf.Position + n * (size.Y/2)
    local r, z = cf.RightVector, cf.LookVector
    local dx = math.abs(r.X)*size.X/2 + math.abs(z.X)*size.Z/2
    local dz = math.abs(r.Z)*size.X/2 + math.abs(z.Z)*size.Z/2
    row.frame, row.size, row.top, row.normal = cf, size, top, n
    grid:SetBounds(part, top.X-dx-0.001, top.Z-dz-0.001, top.X+dx+0.001, top.Z+dz+0.001)
end

local function remove(part)
    local row = rows[part]
    if not row then return end
    rows[part] = nil
    grid:Remove(part)
    for _, connection in ipairs(row.connections) do connection:Disconnect() end
end

local function add(part)
    if rows[part] or not part:IsA("Part") then return end
    local row = {connections = {}}
    rows[part] = row
    local function changed() refresh(part, row) end
    row.connections = {
        part:GetPropertyChangedSignal("CFrame"):Connect(changed),
        part:GetPropertyChangedSignal("Size"):Connect(changed),
        part:GetPropertyChangedSignal("Shape"):Connect(changed),
        part.AncestryChanged:Connect(changed),
    }
    changed()
end

function Index.Start()
    if started then return end
    started = true
    CollectionService:GetInstanceAddedSignal(Profile.Tag):Connect(add)
    CollectionService:GetInstanceRemovedSignal(Profile.Tag):Connect(remove)
    for _, part in ipairs(CollectionService:GetTagged(Profile.Tag)) do add(part) end
end

function Index.HeightAt(point, minimumY, maximumY)
    Index.Start()
    local bucket = grid:Query(point.X, point.Z)
    local best = nil
    if not bucket then return nil end
    for part in pairs(bucket) do
        local row = rows[part]
        if row and row.frame then
            local c,n = row.top,row.normal
            local height = Policy.SurfaceHeight(c.X,c.Y,c.Z,n.X,n.Y,n.Z,point.X,point.Z)
            if height and height >= minimumY and height <= maximumY and (not best or height > best) then
                local p = row.frame:PointToObjectSpace(Vector3.new(point.X,height,point.Z))
                if math.abs(p.X) <= row.size.X/2 + 0.001 and math.abs(p.Z) <= row.size.Z/2 + 0.001 then
                    best = height
                end
            end
        end
    end
    return best
end

return Index
