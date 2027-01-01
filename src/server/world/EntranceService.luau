-- Server-owned tagged entrances. One 10 Hz spatial scheduler, one tween
-- per moving gate, no client request or Touched events.
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local World = Shared:WaitForChild("world")
local Registry = require(World:WaitForChild("EntranceRegistry"))
local Grid = require(World:WaitForChild("SpatialEnvelopeGrid"))
local Proximity = require(script.Parent:WaitForChild("GateProximity"))
local Policy = require(script.Parent:WaitForChild("EntrancePolicy"))
local Root = require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local Warp = require(Shared:WaitForChild("character"):WaitForChild("CharacterWorldWarp"))
local Transfer = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CharacterWorldTransfer"))
local Service = {}
local TAG = "Game1Entrance"
local entries, active, previous = {}, {}, {}
local grid = Grid.new(32)
local started = false

local function bounds(model, frame)
    local low, high = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
    local count = 0
    for _, part in ipairs(model:GetDescendants()) do
        if not part:IsA("BasePart") then continue end
        count += 1
        local half = part.Size * 0.5
        for x = -1, 1, 2 do for y = -1, 1, 2 do for z = -1, 1, 2 do
            local q = frame:PointToObjectSpace(part.CFrame:PointToWorldSpace(Vector3.new(x*half.X, y*half.Y, z*half.Z)))
            low = Vector3.new(math.min(low.X,q.X), math.min(low.Y,q.Y), math.min(low.Z,q.Z))
            high = Vector3.new(math.max(high.X,q.X), math.max(high.Y,q.Y), math.max(high.Z,q.Z))
        end end end
    end
    if count == 0 then return nil end
    return low, high
end

local function occupied(entry)
    local actors = {}
    for _, player in Players:GetPlayers() do
        if player.Character then table.insert(actors, player.Character) end
    end
    for _, name in ipairs({"NPCs","Monsters"}) do
        local folder = workspace:FindFirstChild(name)
        if folder then table.insert(actors, folder) end
    end
    if #actors == 0 then return false end
    local params = OverlapParams.new()
    params.FilterType = Enum.RaycastFilterType.Include
    params.FilterDescendantsInstances = actors
    params.MaxParts = 1
    params.RespectCanCollide = true
    return #workspace:GetPartBoundsInBox(entry.sweepFrame, entry.sweepSize, params) > 0
end

local function clearPass(entry, player)
    local pass = entry.passes[player]
    if not pass then return end
    entry.passes[player] = nil
    for _, constraint in ipairs(pass.constraints) do constraint:Destroy() end
end

local function setPass(entry, player, root, allowed, outbound)
    local old = entry.passes[player]
    if old and (not allowed or old.root ~= root) then clearPass(entry, player); old = nil end
    if not allowed then return end
    if old then old.outbound=outbound; return end
    local constraints = {}
    -- Custom rig has one collision root; standard avatars can have several.
    for _, part in ipairs(player.Character:GetDescendants()) do
        if part:IsA("BasePart") and (part == root or part.CanCollide) then
            local constraint = Instance.new("NoCollisionConstraint")
            constraint.Name = "EntrancePass"
            constraint.Part0 = entry.blocker
            constraint.Part1 = part
            constraint.Parent = entry.blocker
            table.insert(constraints, constraint)
        end
    end
    entry.passes[player] = {root=root, constraints=constraints, outbound=outbound}
end

local function stop(entry)
    local motion = entry.motion
    entry.motion = nil
    if not motion then return end
    motion.changed:Disconnect()
    motion.completed:Disconnect()
    motion.tween:Cancel()
    motion.tween:Destroy()
    motion.value:Destroy()
end

local function apply(entry, fraction)
    entry.fraction = fraction
    entry.door:PivotTo(entry.closedPivot + entry.displacement * fraction)
end

local function publish(entry, open, moving)
    entry.open = open
    entry.model:SetAttribute("Game1EntranceOpen", open)
    entry.model:SetAttribute("Game1EntranceMoving", moving)
    active[entry] = (open or moving) and true or nil
end

local transition
transition = function(entry, opening)
    if entry.motion then return end
    if not opening and occupied(entry) then return end
    -- Blocker remains physically solid. Existing pass constraints persist
    -- during closure until all characters leave; moving leaves cannot push.
    for part in pairs(entry.original) do
        if part.Parent then part.CanCollide = false end
    end
    publish(entry, false, true)
    local target = opening and 1 or 0
    local value = Instance.new("NumberValue")
    value.Value = entry.fraction
    local duration = Policy.Duration(entry.fraction, target, entry.displacement.Magnitude, entry.config.openingSpeed)
    local tween = TweenService:Create(value, TweenInfo.new(math.max(0.01,duration),Enum.EasingStyle.Linear),{Value=target})
    local motion = {value=value,tween=tween,opening=opening}
    entry.motion = motion
    motion.changed = value.Changed:Connect(function(fraction)
        if entry.motion ~= motion then return end
        -- Check the next movement step, not just the end of the tween.
        if not opening and occupied(entry) then
            stop(entry)
            transition(entry,true)
            return
        end
        apply(entry,fraction)
    end)
    motion.completed = tween.Completed:Connect(function(state)
        if entry.motion ~= motion then return end
        stop(entry)
        if state ~= Enum.PlaybackState.Completed or (not opening and occupied(entry)) then
            transition(entry,true)
            return
        end
        apply(entry,target)
        if not opening then
            for player in pairs(entry.passes) do clearPass(entry,player) end
            for part, original in pairs(entry.original) do
                if part.Parent then part.CanCollide = original.collide end
            end
        end
        publish(entry,opening,false)
    end)
    tween:Play()
end

local function unbind(model)
    local entry = entries[model]
    if not entry then return end
    entries[model], active[entry] = nil,nil
    grid:Remove(entry)
    stop(entry)
    for player in pairs(entry.passes) do clearPass(entry, player) end
    if entry.door.Parent then apply(entry, 0) end
    for part, original in pairs(entry.original) do
        if part.Parent then part.Anchored=original.anchored; part.CanCollide=original.collide end
    end
    entry.blocker:Destroy()
    if model.Parent then
        model.ModelStreamingMode=entry.streamingMode
        model:SetAttribute("Game1EntranceOpen",nil)
        model:SetAttribute("Game1EntranceMoving",nil)
        model:SetAttribute("Game1EntranceMinimumLevel",nil)
    end
end

local function bind(model, config)
    local door = model:FindFirstChild("SlidingDoor")
    if not door or not door:IsA("Model") then return warn("[game1][entrance] missing SlidingDoor: "..model:GetFullName()) end
    local rootFrame = model:GetPivot()
    local low, high = bounds(door,rootFrame)
    if not low then return warn("[game1][entrance] empty SlidingDoor: "..model:GetFullName()) end
    local size = high-low
    if size.X < 1 or size.Y < 1 then return warn("[game1][entrance] invalid door bounds: "..model:GetFullName()) end
    local center = (low+high)*0.5
    local direction = model:GetAttribute("Game1EntranceSlideDirection")
    if typeof(direction) ~= "Vector3" then direction = rootFrame.RightVector end
    direction = Vector3.new(direction.X,0,direction.Z)
    if direction.Magnitude < 0.01 or math.abs(direction.Unit:Dot(rootFrame.RightVector)) < 0.9 then
        return warn("[game1][entrance] slide direction must be parallel to doorway: "..model:GetFullName())
    end
    local distance = model:GetAttribute("Game1EntranceSlideDistance")
    if type(distance) ~= "number" then distance = size.X+1 end
    if distance ~= distance or distance < size.X or distance > 256 then
        return warn("[game1][entrance] slide distance must clear doorway: "..model:GetFullName())
    end
    local displacement = direction.Unit*distance
    local openingFrame = rootFrame*CFrame.new(center)
    local localDisplacement = rootFrame:VectorToObjectSpace(displacement)
    local sweepSize = size+Vector3.new(math.abs(localDisplacement.X)+4,4,math.abs(localDisplacement.Z)+4)
    local blocker = Instance.new("Part")
    blocker.Name = "EntranceLevelBarrier"
    blocker.Size = Vector3.new(size.X,size.Y,math.max(1,size.Z))
    blocker.CFrame = openingFrame
    blocker.Anchored=true
    blocker.CanCollide=true
    blocker.CanQuery=true
    blocker.CanTouch=false
    blocker.Transparency=1
    blocker.CastShadow=false
    local entry = {model=model,door=door,config=config,closedPivot=door:GetPivot(),fraction=0,
        displacement=displacement, openingFrame=openingFrame, openingSize=size,
        sweepFrame=openingFrame+displacement*0.5,sweepSize=sweepSize,
        original={},passes={},blocker=blocker,streamingMode=model.ModelStreamingMode}
    for _, part in ipairs(door:GetDescendants()) do
        if part:IsA("BasePart") then
            entry.original[part]={anchored=part.Anchored,collide=part.CanCollide}
            part.Anchored=true
        end
    end
    model.ModelStreamingMode=Enum.ModelStreamingMode.Atomic
    blocker.Parent=model
    entries[model]=entry
    grid:Set(entry,openingFrame.X,openingFrame.Z,Proximity.EnvelopeRadius(entry,Policy.CloseDistance))
    model:SetAttribute("Game1EntranceMinimumLevel",config.minimumLevel)
    publish(entry,false,false)
end

local function refresh()
    local seen, duplicates = {}, {}
    for _, model in CollectionService:GetTagged(TAG) do
        if not model:IsA("Model") or not model:IsDescendantOf(workspace) then continue end
        local id = model:GetAttribute("Game1EntranceId")
        if type(id) ~= "string" or not Registry[id] then continue end
        if seen[id] then duplicates[id]=true else seen[id]=model end
    end
    local desired={}
    for id, model in pairs(seen) do
        if duplicates[id] then warn("[game1][entrance] duplicate ID: "..id)
        else desired[model]=Registry[id] end
    end
    for model in pairs(entries) do
        if not desired[model] then unbind(model) end
    end
    for model, config in pairs(desired) do
        if not entries[model] then bind(model,config) end
    end
end

local function tick()
    local held, near, allowed = {}, {}, {}
    local openSquared,closeSquared=Policy.OpenDistance^2,Policy.CloseDistance^2
    for _, player in Players:GetPlayers() do
        local root, character = Root.Get(player),player.Character
        if not root or not character then previous[player]=nil; continue end
        local position=root.Position
        local revision=character:GetAttribute(Warp.Attribute)
        local old=previous[player]
        local level=character:GetAttribute("Level")
        if old and old.character==character and old.revision==revision then
            local middle=(old.position+position)*0.5
            local radius=math.max((old.position-position).Magnitude*0.5,0.1)
            for entry in pairs(grid:QueryRadius(middle.X,middle.Z,radius)) do
                if Policy.Eligible(level,entry.config.minimumLevel) then continue end
                local a=entry.openingFrame:PointToObjectSpace(old.position)
                local b=entry.openingFrame:PointToObjectSpace(position)
                if Policy.CrossesInward(a,b,entry.openingSize.X*0.5+2,entry.openingSize.Y*0.5+2) then
                    Transfer.Apply(player,character,root,character:GetPivot()+(old.position-position),"entrance-level")
                    position=root.Position
                    revision=character:GetAttribute(Warp.Attribute)
                    clearPass(entry,player)
                    break
                end
            end
        end
        previous[player]={position=position,character=character,revision=revision}
        for entry in pairs(grid:Query(position.X,position.Z) or {}) do
            local d=Proximity.DistanceSquared(entry,position)
            if d>closeSquared then continue end
            local localPoint=entry.openingFrame:PointToObjectSpace(position)
            local eligible=Policy.Eligible(level,entry.config.minimumLevel)
            local pass=entry.passes[player]
            local clearance=root.Size.Magnitude*0.5+entry.blocker.Size.Z*0.5+0.5
            local outbound=not eligible and (Policy.FromInside(localPoint) or (pass and pass.outbound==true and localPoint.Z<=clearance))
            if Policy.CanEnter(localPoint,level,entry.config.minimumLevel,outbound,clearance) then
                held[entry]=true
                if d<=openSquared then near[entry]=true end
                if entry.open then
                    allowed[entry]=allowed[entry] or {}
                    allowed[entry][player]={root=root,outbound=outbound}
                end
            end
        end
    end
    for entry in pairs(near) do
        if entry.motion and not entry.motion.opening then stop(entry);transition(entry,true)
        elseif not entry.open and not entry.motion then transition(entry,true) end
    end
    for entry in pairs(active) do
        local grants=allowed[entry] or {}
        for player, pass in pairs(entry.passes) do
            if not grants[player] then
                -- If closing was interrupted, preserve an exiting root's pass
                -- only while it is actually within the passage sweep.
                local root=Root.Get(player)
                if not root or root~=pass.root or Proximity.DistanceSquared(entry,root.Position)>closeSquared
                    or not Policy.CanEnter(entry.openingFrame:PointToObjectSpace(root.Position),player.Character:GetAttribute("Level"),
                        entry.config.minimumLevel,pass.outbound,root.Size.Magnitude*0.5+entry.blocker.Size.Z*0.5+0.5) then
                    clearPass(entry,player)
                end
            end
        end
        for player, grant in pairs(grants) do setPass(entry,player,grant.root,true,grant.outbound) end
        if entry.open and not held[entry] then transition(entry,false) end
    end
end

function Service.Start()
    if started then return end
    started=true
    refresh()
    CollectionService:GetInstanceAddedSignal(TAG):Connect(refresh)
    CollectionService:GetInstanceRemovedSignal(TAG):Connect(refresh)
    Players.PlayerRemoving:Connect(function(player)
        previous[player]=nil
        for _, entry in pairs(entries) do clearPass(entry,player) end
    end)
    task.spawn(function()
        while true do
            if next(entries) then tick() end
            task.wait(Policy.SampleSeconds)
        end
    end)
end

return table.freeze(Service)
