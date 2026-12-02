-- Cosmetic timeline cadence, independent of world-space face attachment.
local Cadence = {}
-- FollowPose always runs, including when expression evaluation is disabled.
-- Distance lookup is injected and only used on the slow observation cadence.
function Cadence.Step(session, delta, own, localRoot, distanceOf, evaluate, intervalFor)
    session.lodElapsed = (session.lodElapsed or math.huge) + delta
    if own or session.lodElapsed >= .25 or session.interval == nil then
        session.lodElapsed = 0
        local interval = intervalFor(not own and distanceOf(session,localRoot) or nil, own)
        local previous = session.interval
        session.interval = interval
        if interval == math.huge and previous ~= math.huge then
            session.presenter:Reset()
            session.presenter:UpdateExpression(0,false)
        elseif previous == math.huge and interval ~= math.huge then
            session.owner, session.bodyOwner, session.state = nil,nil,nil
            session.elapsed = 0
        end
    end
    if session.interval == math.huge then session.presenter:FollowPose(); return end
    session.elapsed = (session.elapsed or 0) + delta
    if session.elapsed >= session.interval then
        local elapsed = session.elapsed
        session.elapsed = 0
        evaluate(session,elapsed)
    else
        session.presenter:FollowPose()
    end
end
return table.freeze(Cadence)
