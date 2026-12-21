--!strict
-- One server-owned serial queue, grouped by an authored recipe. No scheduler
-- or Roblox objects here; all mutation is performed by the owning fireplace.
local CookQueue = {}
type Row = {
    total: number,
    completed: number,
    collected: number,
    unitSeconds: number,
    heldSeconds: number?,
    order: number,
}
export type State = {
    rows: {[string]: Row},
    nextOrder: number,
    revision: number,
    activeId: string?,
    activeEndsAt: number?,
    preferredId: string?,
}

function CookQueue.New(): State
    return {rows = {}, nextOrder = 0, revision = 0}
end

local function changed(queue: State)
    queue.revision += 1
end

function CookQueue.HasWork(queue: State, id: string): boolean
    local row = queue.rows[id]
    return row ~= nil and row.completed < row.total
end

function CookQueue.HasOutstanding(queue: State): boolean
    for _, row in pairs(queue.rows) do
        if row.completed < row.total then return true end
    end
    return false
end

function CookQueue.Add(queue: State, id: string, seconds: number)
    local row = queue.rows[id]
    if not row then
        queue.nextOrder += 1
        row = {total = 0, completed = 0, collected = 0, unitSeconds = seconds, order = queue.nextOrder}
        queue.rows[id] = row
    end
    row.total += 1
    changed(queue)
end

local function start(queue: State, id: string, row: Row, at: number): string
    queue.activeId = id
    queue.activeEndsAt = at + (row.heldSeconds or row.unitSeconds)
    row.heldSeconds = nil
    queue.preferredId = nil
    changed(queue)
    return id
end

function CookQueue.Begin(queue: State, at: number): string?
    if queue.activeId then return nil end
    local preferred = queue.preferredId
    if preferred and CookQueue.HasWork(queue, preferred) then
        return start(queue, preferred, queue.rows[preferred], at)
    end
    local pick: string? = nil
    local order = math.huge
    for id, row in pairs(queue.rows) do
        if row.completed < row.total and row.order < order then
            pick, order = id, row.order
        end
    end
    return if pick then start(queue, pick, queue.rows[pick], at) else nil
end

function CookQueue.Prioritize(queue: State, id: string, at: number): string?
    if id == queue.activeId or not CookQueue.HasWork(queue, id) then return nil end
    local previous, endsAt = queue.activeId, queue.activeEndsAt
    if previous and endsAt then
        local old = queue.rows[previous]
        old.heldSeconds = math.clamp(endsAt - at, 0, old.unitSeconds)
    end
    return start(queue, id, queue.rows[id], at)
end

function CookQueue.Complete(queue: State, at: number): string?
    local id, finishAt = queue.activeId, queue.activeEndsAt
    if not id or not finishAt or at < finishAt then return nil end
    local row = queue.rows[id]
    row.completed += 1
    queue.activeId, queue.activeEndsAt = nil, nil
    -- Follow the selected recipe across its batch, then resume older pending
    -- work. Fuel rules in the fireplace determine whether Begin may be called.
    queue.preferredId = if row.completed < row.total then id else nil
    changed(queue)
    return id
end

function CookQueue.Ready(queue: State, id: string): number
    local row = queue.rows[id]
    return if row then row.completed - row.collected else 0
end

function CookQueue.FirstReady(queue: State): string?
    local pick: string? = nil
    local order = math.huge
    for id, row in pairs(queue.rows) do
        if row.collected < row.completed and row.order < order then
            pick, order = id, row.order
        end
    end
    return pick
end

function CookQueue.Collect(queue: State, id: string, count: number)
    local row = queue.rows[id]
    assert(row and count > 0 and count % 1 == 0 and count <= row.completed - row.collected, "collecting unavailable dishes")
    row.collected += count
    if row.collected == row.total then queue.rows[id] = nil end
    if next(queue.rows) == nil then queue.nextOrder = 0 end
    changed(queue)
end

function CookQueue.Clear(queue: State)
    queue.activeId, queue.activeEndsAt, queue.preferredId = nil, nil, nil
    queue.nextOrder = 0
    table.clear(queue.rows)
    changed(queue)
end

function CookQueue.Snapshot(queue: State, at: number)
    local byRecipe = {}
    local totalRemainingSeconds, totalSeconds = 0, 0
    for id, row in pairs(queue.rows) do
        local activeEndsAt = if queue.activeId == id then queue.activeEndsAt else nil
        local outstanding = row.total - row.completed
        local remainingSeconds = 0
        if outstanding > 0 then
            remainingSeconds = if activeEndsAt then math.clamp(activeEndsAt - at, 0, row.unitSeconds)
                else row.heldSeconds or row.unitSeconds
            totalRemainingSeconds += remainingSeconds + (outstanding - 1) * row.unitSeconds
        end
        totalSeconds += row.total * row.unitSeconds
        byRecipe[id] = {total = row.total, completed = row.completed, ready = row.completed - row.collected,
            unitSeconds = row.unitSeconds, remainingSeconds = remainingSeconds, activeEndsAt = activeEndsAt}
    end
    return {revision = queue.revision, activeId = queue.activeId, activeEndsAt = queue.activeEndsAt,
        totalRemainingSeconds = totalRemainingSeconds, totalSeconds = totalSeconds, byRecipe = byRecipe}
end

return table.freeze(CookQueue)
