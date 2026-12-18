--!strict
local Route = {}
local STEPS = 6
local RADIUS = 5

local function quadratic(a: Vector3, b: Vector3, c: Vector3, t: number): Vector3
    return a:Lerp(b, t):Lerp(b:Lerp(c, t), t)
end

function Route.Round(points: {Vector3}, clear: (Vector3, Vector3) -> boolean): {Vector3}
    if #points < 3 then return table.clone(points) end
    local result = {points[1]}
    for i = 2, #points - 1 do
        local corner = points[i]
        local incoming, outgoing = points[i-1] - corner, points[i+1] - corner
        local distance = math.min(RADIUS, incoming.Magnitude * 0.4, outgoing.Magnitude * 0.4)
        local accepted = false
        for _ = 1, 3 do
            if distance < 0.2 or incoming.Unit:Dot(outgoing.Unit) > 0.98 then break end
            local a, c = corner + incoming.Unit * distance, corner + outgoing.Unit * distance
            local arc = {a}
            local valid = clear(result[#result], a)
            for step = 1, STEPS do
                if not valid then break end
                local point = quadratic(a, corner, c, step / STEPS)
                valid = clear(arc[#arc], point)
                table.insert(arc, point)
            end
            if valid then
                for _, point in arc do table.insert(result, point) end
                accepted = true
                break
            end
            distance *= 0.5
        end
        if not accepted then table.insert(result, corner) end
    end
    table.insert(result, points[#points])
    return result
end

function Route.Index(points: {Vector3})
    local edges = {}
    local length = 0
    for i = 2, #points do
        local a, b = points[i-1], points[i]
        local size = (b-a).Magnitude
        if size > 1e-4 then
            table.insert(edges, {a = a, b = b, first = length, last = length + size, size = size})
            length += size
        end
    end
    return {edges = edges, length = length}
end

local function edgeAt(edges: any, distance: number): number
    local lo, hi = 1, #edges
    while lo < hi do
        local middle = math.floor((lo + hi) / 2)
        if distance > edges[middle].last then lo = middle + 1 else hi = middle end
    end
    return lo
end

function Route.Sample(path: any, distance: number): (Vector3, Vector3)
    distance = math.clamp(distance, 0, path.length)
    local edge = path.edges[edgeAt(path.edges, distance)]
    return edge.a:Lerp(edge.b, (distance-edge.first)/edge.size), (edge.b-edge.a)/edge.size
end

-- A render-only trim on the already selected path. In particular it never
-- changes the authoritative join or sends a connector through new geometry.
function Route.VisibleOffset(path: any, offset: number, origin: Vector3, lookahead: number, corridor: number): number
    local limit = math.min(path.length, offset + lookahead)
    local best, rangeSquared = offset, corridor * corridor
    local edges = path.edges
    for i = edgeAt(edges, offset), #edges do
        local edge = edges[i]
        if edge.first >= limit then break end
        local along = (origin - edge.a):Dot(edge.b - edge.a) / edge.size
        local distance = math.clamp(edge.first + along, math.max(offset, edge.first), math.min(edge.last, limit))
        local gap = origin - edge.a:Lerp(edge.b, (distance - edge.first) / edge.size)
        local squared = gap:Dot(gap)
        if squared < rangeSquared then
            best, rangeSquared = distance, squared
        end
    end
    return best
end

function Route.Join(path: any, origin: Vector3, clear: (Vector3, Vector3) -> boolean): (number, boolean)
    local candidates = {}
    local nearest, nearestDistance = 0, math.huge
    for _, edge in path.edges do
        local direction = edge.b - edge.a
        local t = math.clamp((origin-edge.a):Dot(direction)/(edge.size*edge.size), 0, 1)
        local point = edge.a:Lerp(edge.b, t)
        local delta = point-origin
        local distance = delta:Dot(delta)
        local offset = edge.first + t*edge.size
        if distance < nearestDistance then nearest, nearestDistance = offset, distance end
        if math.abs(delta.Y) > 4 or distance > 36*36 then continue end
        table.insert(candidates,{point=point, offset=offset, distance=distance})
    end
    table.sort(candidates,function(a,b)
        if a.distance == b.distance then return a.offset > b.offset end
        return a.distance < b.distance
    end)
    for i = 1, math.min(6, #candidates) do
        local item = candidates[i]
        if clear(origin,item.point) then return item.offset,true end
    end
    return nearest,false
end

return table.freeze(Route)
