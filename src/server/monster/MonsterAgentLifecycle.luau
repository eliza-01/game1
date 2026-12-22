-- Owns Monster AI agent discovery, initialization, per-model signals and teardown.
-- Attack decisions, target policy, chase, and authored attack pursuit stay outside.
local Workspace = game:GetService("Workspace")
local PoseBinding = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("MnpcPoseBinding"))
local Scheduler = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorAIScheduler"))
local Activity = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorActivityPolicy"))
local Facing = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorFacingTracker"))
local CombatState = require(script.Parent:WaitForChild("MonsterCombatState"))
local Presentation = require(script.Parent:WaitForChild("MonsterCombatPresentation"))
local AttackExecutor = require(script.Parent:WaitForChild("MonsterAttackExecutor"))
local HomeRecall = require(script.Parent:WaitForChild("MonsterHomeRecall"))
local Navigation = require(script.Parent:WaitForChild("MonsterNavigationDispatch"))
local TargetPolicy = require(script.Parent:WaitForChild("MonsterTargetPolicy"))

local Retreat = require(script.Parent:WaitForChild("MonsterRangedRetreat"))
local MonsterAgentLifecycle = {}
local agents: {[Model]: any} = {}
local pending: {[Model]: boolean} = {}
local watchedFolders: {[Folder]: {RBXScriptConnection}} = {}
local started = false
local navigationRootOf = TargetPolicy.NavigationRootOf

local function releaseAgent(agent: any)
    local model = agent.model
    if agents[model] ~= agent then return end
    agents[model] = nil
    agent.active = false
    Scheduler.Remove(agent)
    HomeRecall.Cancel(agent)
    Retreat.Clear(agent)
    AttackExecutor.CancelPending(agent)
    AttackExecutor.CancelCast(agent)
    agent.attackSerial += 1 -- Invalidate delayed Hit and attack-finish callbacks.
    for _, connection in ipairs(agent.lifecycleConnections or {}) do
        connection:Disconnect()
    end
    agent.lifecycleConnections = nil
    CombatState.ClearTarget(agent)
    AttackExecutor.ClearPursuit(agent)
    Facing.Stop(model)
    Navigation.ClearPath(agent)
    Presentation.Stop(agent)
    agent.poseBinding:Close()
    Presentation.ReleaseBinding(agent)
end

local function stopOnDeath(agent: any)
    local model = agent.model
    if agents[model] ~= agent or tostring(model:GetAttribute("LifeState") or "") == "Alive" then return end
    HomeRecall.Cancel(agent)
    AttackExecutor.CancelPending(agent)
    AttackExecutor.CancelCast(agent)
    agent.attackSerial += 1
    Retreat.Clear(agent)
    Facing.Stop(model)
    agent.attacking = false
    CombatState.ClearTarget(agent)
    AttackExecutor.ClearPursuit(agent)
    Navigation.StopNavigation(agent)
    Presentation.Stop(agent)
    agent.poseBinding:Close()
    -- Preserve the existing death fade; final actor release destroys AI tracks.
    model:SetAttribute("MonsterCombatActive", false)
end

local function registerModel(model: Model, random: Random, stepAgent: (any) -> (), thinkInterval: number)
    if agents[model] or pending[model] then return end
    pending[model] = true
    task.spawn(function()
        local ok, err = xpcall(function()
            if not model:IsDescendantOf(Workspace) or model:GetAttribute("Game1MonsterRuntime") ~= true
                or model:GetAttribute("Game1MnpcKind") ~= "Monster" or agents[model] then
                return
            end
            local root = navigationRootOf(model)
            local humanoid = model:FindFirstChildOfClass("Humanoid")
            if not root or not root:IsA("BasePart") or not humanoid or not humanoid:IsA("Humanoid") or not model:IsDescendantOf(Workspace) then
                return
            end
            local slug = string.lower(tostring(model:GetAttribute("MonsterSlug") or ""))
            local walkRow = Presentation.PublishedRows(model, "walk")[1]
            local runRow = Presentation.PublishedRows(model, "run")[1] or walkRow
            local combatIdleRow = Presentation.PublishedRows(model, "combat_idle")[1] or Presentation.PublishedRows(model, "idle")[1]
            local attackRows = Presentation.PublishedRows(model, "attack")
            if #attackRows == 0 then
                warn("[game1][monster-ai] no published attack animation for " .. slug)
            end
            local agent = {
                model = model,
                root = root,
                home = model:GetAttribute("MonsterHomePosition") or root.Position,
                spawnCenter = model:GetAttribute("MonsterSpawnCenter") or root.Position,
                homeRadius = math.clamp(tonumber(model:GetAttribute("MonsterHomeRadiusStuds")) or 150, 1, 10000),
                lastDamageAt = 0,
                returning = false,
                humanoid = humanoid,
                poseBinding = PoseBinding.new(),
                attackRows = attackRows,
                attackTrack = nil,
                target = nil,
                retaliating = false,
                active = true,
                attacking = false,
                attackSerial = 0,
                attackEndsAt = 0,
                nextAttackAt = 0,
                nextTargetScanAt = 0,
                aggroRadiusOf = TargetPolicy.AggroRadius,
                attackPursuitActive = false,
                attackPursuit = AttackExecutor.NewPursuit(root, humanoid),
                state = "Idle",
            }
            Navigation.Initialize(agent)
            agents[model] = agent
            model:SetAttribute("MonsterAttackPursuitActive", false)
            model:SetAttribute("MonsterAIState", "Idle")
            -- Native track creation may yield. The AI/navigation owner is already
            -- registered independently; only pose-dependent actions wait for it.
            local function ready()
                if not agent.active or model:GetAttribute("LifeState") ~= "Alive" or model:GetAttribute("Game1MnpcRigReady") ~= true then return end
                local ticket = agent.poseBinding:Begin()
                if not ticket then return end
                task.spawn(function()
                    local animator = Presentation.AnimatorOf(model)
                    if not animator then
                        agent.poseBinding:Abort(ticket)
                        warn("[game1][monster-ai] rig ready without Animator: " .. model.Name)
                        return
                    end
                    local ok, tracks = pcall(Presentation.PrepareBinding, animator, runRow, combatIdleRow,
                        if model:GetAttribute("Game1MnpcVisualKind") == "NPC" then attackRows else nil, walkRow)
                    if not ok then
                        agent.poseBinding:Abort(ticket)
                        warn("[game1][monster-ai] pose preparation failed: " .. tostring(tracks))
                        return
                    end
                    if not agent.active or not model:IsDescendantOf(Workspace) or model:GetAttribute("LifeState") ~= "Alive"
                        or model:GetAttribute("Game1MnpcRigReady") ~= true or not animator:IsDescendantOf(model) then
                        agent.poseBinding:Abort(ticket)
                        Presentation.DestroyBinding(tracks)
                        return
                    end
                    if not agent.poseBinding:Commit(ticket, tracks) then
                        Presentation.DestroyBinding(tracks)
                        return
                    end
                    Presentation.ApplyBinding(agent, tracks)
                    Presentation.Initialize(agent, runRow, random, AttackExecutor.PursuitSpeedMultiplier)
                    if agent.state == "Chase" or agent.state == "Return" then
                        Presentation.PlayNavigation(agent, Navigation.PresentationMultiplier(agent))
                    elseif agent.target then
                        Presentation.PlayCombatIdle(agent)
                    end
                    Scheduler.Wake(agent)
                end)
            end
            agent.lifecycleConnections = {
                model:GetAttributeChangedSignal("Game1MnpcRigReady"):Connect(ready),
                model:GetAttributeChangedSignal("LifeState"):Connect(function()
                    stopOnDeath(agent)
                end),
                model:GetAttributeChangedSignal("SkillStunned"):Connect(function()
                    if model:GetAttribute("SkillStunned") == true then AttackExecutor.CancelPending(agent); AttackExecutor.CancelCast(agent) end
                end),
                model:GetAttributeChangedSignal("SkillSilenced"):Connect(function()
                    if model:GetAttribute("SkillSilenced") == true then AttackExecutor.CancelCast(agent) end
                end),
                model.Destroying:Connect(function()
                    releaseAgent(agent)
                end),
                model.AncestryChanged:Connect(function()
                    if not model:IsDescendantOf(Workspace) then releaseAgent(agent) end
                end),
            }
            if Activity.Enabled then
                -- Signals only change the deadline; existing damage handling
                -- and state transitions remain the sole gameplay owners.
                for _, attribute in ipairs({"MonsterCombatActive", "MonsterAggressive", "MonsterAggroRadius", "MonsterSpawning", "LifeState"}) do
                    table.insert(agent.lifecycleConnections, model:GetAttributeChangedSignal(attribute):Connect(function()
                        Scheduler.Wake(agent)
                    end))
                end
                table.insert(agent.lifecycleConnections, root:GetPropertyChangedSignal("CFrame"):Connect(function()
                    Scheduler.Wake(agent)
                end))
                table.insert(agent.lifecycleConnections, root:GetPropertyChangedSignal("Anchored"):Connect(function()
                    if not agent.physicalSleep or not root.Anchored then Scheduler.Wake(agent) end
                end))
            end
            Scheduler.Register(agent, thinkInterval, thinkInterval + random:NextNumber(0, thinkInterval), stepAgent, releaseAgent, nil, if Activity.Enabled then Activity.MonsterDelay else nil)
            ready()
        end, debug.traceback)
        pending[model] = nil
        if not ok then
            local agent = agents[model]
            if agent then releaseAgent(agent) end
            warn("[game1][monster-ai] agent registration failed: " .. tostring(err))
        end
    end)
end

local function unwatchFolder(folder: Folder)
    local connections = watchedFolders[folder]
    if not connections then return end
    watchedFolders[folder] = nil
    for _, connection in ipairs(connections) do connection:Disconnect() end
    -- Folder may be detached without destroying its children.
    local toRelease = {}
    for model, agent in pairs(agents) do
        if model:IsDescendantOf(folder) then table.insert(toRelease, agent) end
    end
    for _, agent in ipairs(toRelease) do releaseAgent(agent) end
end

local function watchFolder(folder: Folder, random: Random, stepAgent: (any) -> (), thinkInterval: number)
    if watchedFolders[folder] then return end
    watchedFolders[folder] = {
        folder.ChildAdded:Connect(function(child)
            if child:IsA("Model") then task.defer(registerModel, child, random, stepAgent, thinkInterval) end
        end),
        folder.AncestryChanged:Connect(function()
            if folder.Parent ~= Workspace then unwatchFolder(folder) end
        end),
        folder.Destroying:Connect(function()
            unwatchFolder(folder)
        end),
    }
    for _, child in ipairs(folder:GetChildren()) do
        if child:IsA("Model") then registerModel(child, random, stepAgent, thinkInterval) end
    end
end

-- Detach only the pose; do not deregister the navigation/AI agent.
function MonsterAgentLifecycle.DetachPose(model: Model)
    local agent = agents[model]
    if not agent then return end
    agent.poseBinding:Release()
    Presentation.Stop(agent)
    Presentation.ReleaseBinding(agent)
end

function MonsterAgentLifecycle.HasPose(model: Model): boolean
    local agent = agents[model]
    return agent ~= nil and agent.poseBinding:IsReady()
end

function MonsterAgentLifecycle.Unbind(model: Model)
    local agent = agents[model]
    if agent then releaseAgent(agent) end
end

function MonsterAgentLifecycle.Find(model: Model): any?
    return agents[model]
end

function MonsterAgentLifecycle.Start(stepAgent: (any) -> (), random: Random, thinkInterval: number)
    if started then return end
    started = true
    local folder = Workspace:FindFirstChild("Monsters")
    if folder and folder:IsA("Folder") then watchFolder(folder, random, stepAgent, thinkInterval) end
    Workspace.ChildAdded:Connect(function(child)
        if child.Name == "Monsters" and child:IsA("Folder") then
            watchFolder(child, random, stepAgent, thinkInterval)
        end
    end)
end

return table.freeze(MonsterAgentLifecycle)
