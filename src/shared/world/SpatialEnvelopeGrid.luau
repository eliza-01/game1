-- Mutable horizontal broad phase for bounded world-space influence volumes.
-- No Instance access or gameplay policy. Callers supply a conservative envelope
-- and perform exact 3D tests. A point query touches exactly one cell.
local Grid = {}
Grid.__index = Grid

function Grid.new(cellSize)
    assert(cellSize > 0 and cellSize < math.huge, "invalid spatial cell size")
    return setmetatable({size = cellSize, columns = {}, entries = {}, count = 0}, Grid)
end

function Grid:Remove(value)
    local bounds = self.entries[value]
    if not bounds then return end
    for x = bounds.x0, bounds.x1 do
        local column = self.columns[x]
        for z = bounds.z0, bounds.z1 do
            local bucket = column[z]
            bucket[value] = nil
            if not next(bucket) then column[z] = nil end
        end
        if not next(column) then self.columns[x] = nil end
    end
    self.entries[value] = nil
    self.count = self.count - 1
end

function Grid:Set(value, x, z, radius)
    assert(math.abs(x) < math.huge and math.abs(z) < math.huge
        and radius >= 0 and radius < math.huge, "invalid spatial envelope")
    return self:SetBounds(value,x-radius,z-radius,x+radius,z+radius)
end

function Grid:SetBounds(value, minX, minZ, maxX, maxZ)
    assert(math.abs(minX)<math.huge and math.abs(minZ)<math.huge
        and math.abs(maxX)<math.huge and math.abs(maxZ)<math.huge
        and minX<=maxX and minZ<=maxZ,"invalid spatial bounds")
    local size = self.size
    local x0, x1 = math.floor(minX/size), math.floor(maxX/size)
    local z0, z1 = math.floor(minZ/size), math.floor(maxZ/size)
    local old = self.entries[value]
    if old and old.x0 == x0 and old.x1 == x1 and old.z0 == z0 and old.z1 == z1 then return false end
    self:Remove(value)
    self.entries[value] = {x0=x0, x1=x1, z0=z0, z1=z1}
    self.count = self.count + 1
    for ix = x0, x1 do
        local column = self.columns[ix]
        if not column then column = {}; self.columns[ix] = column end
        for iz = z0, z1 do
            local bucket = column[iz]
            if not bucket then bucket = {}; column[iz] = bucket end
            bucket[value] = true
        end
    end
    return true
end

-- Borrowed bucket; callers must not mutate it or yield during iteration.
function Grid:Query(x, z)
    local column = self.columns[math.floor(x/self.size)]
    return column and column[math.floor(z/self.size)] or nil
end

return Grid
