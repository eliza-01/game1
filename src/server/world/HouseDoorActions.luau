--!strict
-- One state policy for the registered doorway, used for presentation and dispatch.
-- Lock bones are visual mounts, not interaction targets.
local Actions = {}
local OPEN = table.freeze({kind = "door", text = "Открыть дверь", icon = "DoorClosed"})
local CLOSE = table.freeze({kind = "door", text = "Закрыть дверь", icon = "DoorOpen"})
local UNLOCK = table.freeze({kind = "lock", text = "Снять замок · ключ", icon = "LockClosed"})
local LOCK = table.freeze({kind = "lock", text = "Навесить замок · ключ", icon = "LockOpen"})

function Actions.Resolve(open, moving, hasLock, locked)
    if moving then return nil, nil end
    if hasLock and locked then return UNLOCK, nil end
    if open then return CLOSE, nil end
    if hasLock then return OPEN, LOCK end
    return OPEN, nil
end

return table.freeze(Actions)
