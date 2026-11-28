-- Only distance observation is gated; work, readiness and dynamic actors are independent.
local Gate = {}
Gate.__index = Gate
function Gate.new(settings, teleportStuds)
    return setmetatable({interval=settings.intervalSeconds, threshold=settings.movementStuds,
        teleportStuds=teleportStuds}, Gate)
end
local function squared(a,b)
    local x,y,z=a.X-b.X,a.Y-b.Y,a.Z-b.Z
    return x*x+y*y+z*z
end
function Gate:Check(root, position, now, warp)
    if not root then self.root=nil; return false, false, false end
    local forced = self.root ~= root or self.position == nil or self.warp ~= warp
    local distance2 = self.position and squared(position,self.position) or math.huge
    -- Detect discontinuity from previous live position, not distance accumulated by walking.
    if self.root == root and self.live and squared(position,self.live) >= self.teleportStuds^2 then forced=true end
    self.live=position
    if not forced and now < self.nextCheck then return false, false, false end
    self.nextCheck=now+self.interval
    if not forced and (distance2 == 0 or distance2 < self.threshold^2) then return false, false, true end
    self.root,self.position,self.warp=root,position,warp
    return true, forced, false
end
return Gate
