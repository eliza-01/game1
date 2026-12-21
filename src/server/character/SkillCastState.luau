-- Server-owned delayed action state. Adapters resolve definitions and destinations.
local Cast = {}

function Cast.Create(clock, schedule, definition, character, destination, transfer, publish, interruption, lockMovement)
    local active, cooldown, serial = {}, {}, 0
    local service = {}
    local function release(owner, action)
        if active[owner] ~= action then return false end
        active[owner] = nil
        if action.releaseMovement then action.releaseMovement() end
        return true
    end
    local function fail(owner, action, reason)
        if not release(owner, action) then return end
        publish(owner,{status="failed",skillId=action.id,destination=action.mode,
            serial=action.serial,character=action.actor,serverTime=clock(),reason=reason})
    end
    local function interruptionState(actor)
        if interruption then return interruption(actor) end
        return false, 0
    end
    function service.Request(owner, id, ...)
        if type(id) ~= "string" or #id > 64 or select("#", ...) ~= 0 then return false, "invalid_request" end
        local spec = definition(id)
        if not spec or spec.kind ~= "spell" or not spec.effect or spec.effect.type ~= "teleport"
            or (spec.effect.destination ~= "square" and spec.effect.destination ~= "plot")
            or type(spec.castMs) ~= "number" or spec.castMs ~= spec.castMs or spec.castMs < 0 or spec.castMs > 3600000
            or type(spec.cooldownMs) ~= "number" or spec.cooldownMs ~= spec.cooldownMs or spec.cooldownMs < 0 or spec.cooldownMs > 86400000 then
            return false, "skill_unavailable"
        end
        local mode = spec.effect.destination -- Only the server catalog chooses the destination.
        local actor = character(owner)
        if not actor then return false, "character_unavailable" end
        if active[owner] then return false, "casting" end
        local stunned, stunEpoch = interruptionState(actor)
        if stunned then return false, "stunned" end
        local now = clock()
        if cooldown[owner] and (cooldown[owner][id] or 0) > now then return false, "cooldown" end
        local valid, reason = destination(owner, actor, mode)
        if not valid then return false, reason or "destination_unavailable" end
        serial += 1
        local action = {serial=serial, actor=actor, id=id, mode=mode, stunEpoch=stunEpoch}
        if spec.castMs > 0 and lockMovement then
            action.releaseMovement = lockMovement(owner, actor, serial)
            if not action.releaseMovement then return false, "character_unavailable" end
        end
        active[owner] = action
        local endsAt = now + spec.castMs / 1000
        action.endsAt = endsAt
        publish(owner,{status="started",skillId=id,destination=mode,serial=serial,character=actor,serverTime=now,endsAt=endsAt})
        schedule(spec.castMs / 1000,function()
            if active[owner] ~= action then return end
            if character(owner) ~= actor then fail(owner, action, "character_unavailable"); return end
            local frame, why = destination(owner, actor, mode)
            -- A destination adapter may eventually yield for streaming. A stale
            -- cast must not unlock, move, or start a cooldown for its successor.
            if active[owner] ~= action then return end
            if character(owner) ~= actor then fail(owner, action, "character_unavailable"); return end
            local nowStunned, nowEpoch = interruptionState(actor)
            if nowStunned or nowEpoch ~= action.stunEpoch then fail(owner, action, "stunned"); return end
            local ok = false
            if frame then ok, why = transfer(owner, actor, frame) end
            if not release(owner, action) then return end
            local at = clock()
            local untilTime
            if ok then
                cooldown[owner] = cooldown[owner] or {}
                untilTime = at + spec.cooldownMs / 1000
                cooldown[owner][id] = untilTime
            end
            publish(owner,{status=if ok then "resolved" else "failed",skillId=id,destination=mode,
                serial=action.serial,character=actor,serverTime=at,cooldownEndsAt=untilTime,reason=if ok then nil else why})
        end)
        return true
    end
    function service.Remove(owner)
        local running = active[owner]
        if running then release(owner, running) end
        cooldown[owner] = nil
    end
    function service.InvalidateCharacter(owner, actor)
        local running = active[owner]
        if running and running.actor == actor then fail(owner, running, "character_unavailable") end
    end
    function service.CheckStun(owner, actor)
        local running = active[owner]
        if not running or running.actor ~= actor then return end
        local stunned, epoch = interruptionState(actor)
        if stunned or epoch ~= running.stunEpoch then fail(owner, running, "stunned") end
    end
    function service.Snapshot(owner)
        local running = active[owner]
        return {active=if running then {skillId=running.id,destination=running.mode,serial=running.serial,endsAt=running.endsAt} else nil,
            cooldowns=table.clone(cooldown[owner] or {}),serverTime=clock()}
    end
    return table.freeze(service)
end
return table.freeze(Cast)
