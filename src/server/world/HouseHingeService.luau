-- Server owns state and collision; clients own visual Bone.Transform.
-- Doors and shutters share one rigid-box contract: only the moving collider
-- Parts are posed, never the stationary skin or the visual MeshPart.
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
local function stopIfIdle()
    if connection and not next(active) then connection:Disconnect();connection=nil end
end
local function state(house,name)
    local entry=entries[house]
    return entry and entry[name]
end
local function pose(item,fraction)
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
    if item.name==Rig.Door then
        Collision.SetDoorPassable(item.colliders,item.open)
    elseif item.snapshot then
        Collision.Restore(item.snapshot)
        item.snapshot=nil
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
    local bindings=Rig.BindHouse(house, true)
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
            seconds=seconds,transition=transition,open=open}
        entry[name]=item
        pose(item,if open then 1 else 0)
        if name==Rig.Door then Collision.SetDoorPassable(item.colliders,open) end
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
    -- Passage doors stay passable while open and during either tween. Restore
    -- only their own authored flags at the closed pose. Shutters keep their
    -- previous opening-only collision suspension.
    if #item.colliders>0 then
        if name==Rig.Door then
            Collision.SetDoorPassable(item.colliders,true)
        elseif item.open then
            item.snapshot=Collision.Suspend(item.colliders)
        end
        active[item]=token
        startCollisionClock()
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
