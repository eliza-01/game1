--!strict
-- One state policy for a hinged door or chest, used for presentation and dispatch.
-- Lock bones are visual mounts, not interaction targets.
local Actions = {}
local OPEN = table.freeze({kind = "door", text = "Открыть дверь", icon = "DoorOpen"})
local CLOSE = table.freeze({kind = "door", text = "Закрыть дверь", icon = "DoorClosed"})
local UNLOCK = table.freeze({kind = "lock", text = "Снять замок · ключ", icon = "LockOpen", locking = false})
local LOCK = table.freeze({kind = "lock", text = "Навесить замок · ключ", icon = "LockClosed", locking = true})

local CHEST_OPEN = table.freeze({kind = "chest", text = "Открыть сундук", opening = true})
local CHEST_CLOSE = table.freeze({kind = "chest", text = "Закрыть сундук", opening = false})

local function resolve(open, moving, hasLock, locked, openAction, closeAction)
    if moving then return nil, nil end
    if hasLock and locked then return UNLOCK, nil end
    if open then return closeAction, nil end
    if hasLock then return openAction, LOCK end
    return openAction, nil
end

function Actions.Resolve(open, moving, hasLock, locked)
    return resolve(open, moving, hasLock, locked, OPEN, CLOSE)
end

function Actions.ResolveChest(open, moving, hasLock, locked)
    return resolve(open, moving, hasLock, locked, CHEST_OPEN, CHEST_CLOSE)
end

return table.freeze(Actions)
