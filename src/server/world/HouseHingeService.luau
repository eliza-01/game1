-- Server owns state and collision; clients own visual Bone.Transform.
-- No frame connection for a stationary hinge or a noncollidable animation.
local CollectionService=game:GetService("CollectionService")
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local RunService=game:GetService("RunService")
local Workspace=game:GetService("Workspace")
local Rig=require(ReplicatedStorage:WaitForChild("Game1Shared"):WaitForChild("world"):WaitForChild("HouseHingeRig"))
local Collision=require(script.Parent:WaitForChild("HouseDoorCollision"))
local Service={}
local entries,active={},{}
local connection=nil
local function isShutter(name)
    return name:match("^window_%d%d_shutter_0[12]_socket$") ~= nil
end
local function stopIfIdle()
    if connection and not next(active) then connection:Disconnect();connection=nil end
end
local function state(house,name)
    local entry=entries[house]
    return entry and entry[name]
end
local function pose(item,fraction)
    -- Shutter colliders stay permanently in their authored closed position.
    -- Only the skinned visual follows Bone.Transform.
    if item.staticCollider then return end
    local joint=item.binding.joints[1]
    if joint.bone.Parent then Collision.Pose(item.colliders,joint.bone.WorldCFrame,item.angle*fraction) end
end
local function doorFlags(item,moving,open)
    if item.name~=Rig.Door then return end
    local door=item.house:FindFirstChild("DoorAssembly")
    if door then
        door:SetAttribute("Game1DoorMoving",moving)
        door:SetAttribute("Game1DoorOpen",open)
    end
end
local function finish(item,token)
    if item.token~=token then return end
    item.token=nil
    active[item]=nil
    pose(item,if item.open then 1 else 0)
    if item.staticCollider then
        -- Open shutters never collide. During closing the rest-frame collider
        -- is enabled only after the visual leaf has reached the closed pose.
        Collision.SetClosed(item.colliders,not item.open)
    elseif item.snapshot then
        Collision.Restore(item.snapshot);item.snapshot=nil
    end
    doorFlags(item,false,item.open)
    local changed=item.changed
    item.changed=nil
    if changed then changed() end
    stopIfIdle()
end
local function startCollisionClock()
    if connection or not next(active) then return end
    local accumulated=0
    connection=RunService.Heartbeat:Connect(function(dt)
        accumulated+=dt
        if accumulated<1/30 then return end
        accumulated%=1/30
        local now=Workspace:GetServerTimeNow()
        for item, token in active do
            local fraction,moving=Rig.Fraction(item.transition,now,item.seconds,item.seconds)
            pose(item,fraction)
            if not moving then finish(item,token) end
        end
    end)
end
function Service.Register(house, anchors)
    if entries[house] then return end
    local bindings=Rig.BindHouse(house)
    -- An ambiguous or missing interaction anchor must not produce an action.
    for name in bindings do
        if not anchors[name] then bindings[name]=nil end
    end
    local collisions,invalid=Collision.Bind(house,bindings)
    local entry={}
    entries[house]=entry
    for name,binding in bindings do
        if invalid[name] then continue end
        local angle,seconds=Rig.Settings(house,name)
        local transition=house:GetAttribute(Rig.Attribute(name))
        if typeof(transition)~="number" then transition=0 end
        local open=transition>0
        local item={house=house,name=name,binding=binding,colliders=collisions[name],angle=angle,
            seconds=seconds,transition=transition,open=open,staticCollider=isShutter(name)}
        entry[name]=item
        if item.staticCollider then
            Collision.SetClosed(item.colliders,not open)
        else
            pose(item,if open then 1 else 0)
        end
        doorFlags(item,false,open)
        house:SetAttribute(Rig.Attribute(name),if open then Workspace:GetServerTimeNow()-seconds-1 else 0)
    end
    if next(entry) then CollectionService:AddTag(house,Rig.Tag) end
end
function Service.Ready(house,name) return state(house,name)~=nil end
function Service.IsMoving(house,name)
    local item=state(house,name)
    return item~=nil and item.token~=nil
end
function Service.IsOpen(house,name)
    local item=state(house,name)
    return item~=nil and item.open
end
function Service.Toggle(house,name,changed)
    local item=state(house,name)
    if not item then return false,"Authored hinge is unavailable: "..name end
    if item.token then return false,"hinge is already moving" end
    local token={}
    item.token=token
    item.changed=changed
    item.open=not item.open
    local now=Workspace:GetServerTimeNow()
    item.transition=if item.open then now else -now
    -- Preserve the old door rule: opening temporarily suspends collision so
    -- the moving leaf cannot push the player; closing keeps it active.
    if #item.colliders>0 then
        if item.staticCollider then
            -- Static shutter collider: disable immediately when motion starts.
            -- Closing keeps it off until finish() re-enables it at rest.
            Collision.SetClosed(item.colliders,false)
        else
            if item.open then item.snapshot=Collision.Suspend(item.colliders) end
            active[item]=token
            startCollisionClock()
        end
    end
    doorFlags(item,true,item.open)
    house:SetAttribute(Rig.Attribute(name),item.transition)
    if changed then changed() end
    task.delay(item.seconds,function() finish(item,token) end)
    return true,""
end
function Service.Cleanup(house)
    local entry=entries[house]
    if not entry then return end
    entries[house]=nil
    for _, item in entry do
        if item.token then
            item.changed=nil
            finish(item,item.token)
        end
    end
    CollectionService:RemoveTag(house,Rig.Tag)
end
return table.freeze(Service)
