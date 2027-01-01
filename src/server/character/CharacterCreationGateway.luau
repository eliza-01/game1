--!strict
-- Optional character roster and optional start-plot selection share one server entry boundary.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Roster = require(script.Parent:WaitForChild("CharacterRosterGateway"))
local SavedColors = require(script.Parent:WaitForChild("CharacterCreationSavedColorStore"))
local Arrival = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("ArrivalPlots"))
local Keys = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("HouseKeys"))
local Gateway = {}
Gateway.__index = Gateway

function Gateway.new(enabled: boolean, available: (string) -> boolean,
    spawn: (Player, string, any?, CFrame?) -> Model?,
    validate: (string, any, boolean?) -> (any?, string?), profiles: any, dismiss: (Player) -> (), startPlot: any, defaultArchetype: (() -> string?)?): any
    return setmetatable({enabled = enabled, automatic = not enabled and not RunService:IsStudio() and defaultArchetype ~= nil,
        defaultArchetype = defaultArchetype, startPlot = startPlot, available = available, spawn = spawn,
        validate = validate, profiles = profiles, dismiss = dismiss,
        busy = {} :: {[Player]: boolean}, pending = {} :: {[Player]: boolean}, nextRequest = {} :: {[Player]: number}}, Gateway)
end
function Gateway:Stage(player: Player, stage: string)
    if player.Parent ~= Players then return end
    self.pending[player] = true
    player:SetAttribute("CharacterCreationStatus", stage)
    player:SetAttribute("CharacterCreationPending", true)
end
function Gateway:Request(player: Player, operation: () -> any): any
    if self.busy[player] then return {ok = false, error = "request_in_progress"} end
    self.busy[player] = true
    local ok, result = pcall(operation)
    self.busy[player] = nil
    if not ok then
        warn("[game1][character-creation] lifecycle request failed: " .. tostring(result))
        return {ok = false, error = "request_failed"}
    end
    return result
end
function Gateway:FinishArrival(player: Player, archetype: string, appearance: any?, spawnFrame: CFrame?,
    plotIndex: number?, houseSlug: string?, starterOnly: boolean?): any
    if plotIndex and not Arrival.Reserve(player, plotIndex, houseSlug, starterOnly) then
        return {ok=false,error="plot_taken",plots=Arrival.List(houseSlug, starterOnly)}
    end
    local ok, model = pcall(self.spawn,player,archetype,appearance,spawnFrame)
    if not ok or not model or player.Parent ~= Players then
        if plotIndex then Arrival.Release(player) end
        if not ok then warn("[game1][arrival] spawn failed: " .. tostring(model)) end
        return {ok=false,error="spawn_failed"}
    end
    if plotIndex then Arrival.Confirm(player,houseSlug) end
    self.pending[player], self.nextRequest[player] = nil, nil
    player:SetAttribute("CharacterCreationPending",false)
    player:SetAttribute("CharacterCreationStatus","world")
    return {ok=true}
end

-- Auto-entry reuses the selected character, or the canonical default if it
-- has not been customized. Never create a second bag for a returning account.
function Gateway:AutomaticAppearance(player: Player, record: any): (any?, boolean)
    if type(record.appearance) == "table" and next(record.appearance) == nil then
        return nil, true -- the existing default rig path, not a forced makeover
    end
    local checked = self.validate(record.archetype, record.appearance, true)
    if not checked then return nil, false end
    self.profiles.SetValidatedAppearance(player, checked)
    return checked, true
end

function Gateway:Bind(remotes: Folder)
    Arrival.Start()
    local studio = RunService:IsStudio()
    local debugRequested = studio and self.startPlot.selectionEnabled == true and self.startPlot.debugEnabled == true
    local configuredHouse = self.startPlot.debugHouseSlug
    local debugHouse = if debugRequested and configuredHouse and Arrival.SupportsDebugHouse(configuredHouse)
        then configuredHouse else nil
    local debugHouseUnavailable = debugRequested and debugHouse == nil
    local starterOnly = debugHouse ~= nil
    if self.enabled then SavedColors.Bind(remotes); Roster.Bind(self, remotes) end
    local create = remotes:FindFirstChild("CharacterCreationSelect") or Instance.new("RemoteFunction")
    assert(create:IsA("RemoteFunction"), "CharacterCreationSelect must be RemoteFunction")
    create.Name = "CharacterCreationSelect"
    create.Parent = remotes
    create.OnServerInvoke = function(player: Player, archetypeId: any, appearance: any)
        return self:Request(player, function()
            if not self.enabled or not self.pending[player] then
                return {ok = false, error = "creation_not_pending"}
            end
            if not self.profiles.Ready(player) then return {ok = false, error = "profile_reload_required"} end
            local stage = player:GetAttribute("CharacterCreationStatus")
            local existing = self.profiles.Get(player)
            if stage == "selection" and existing then
                -- A retry after commit must acknowledge the existing character,
                -- never create a second one or overwrite its appearance.
                local checked, problem = self.validate(existing.archetype, existing.appearance, true)
                if not checked then return {ok = false, error = problem or "saved_appearance_invalid"} end
                self.profiles.SetValidatedAppearance(player, checked)
                return {ok = true, mode = "selection", archetype = existing.archetype,
                    appearance = checked, persisted = player:GetAttribute("CharacterProfilePersisted")}
            end
            if stage ~= "creation" then return {ok = false, error = "creation_not_pending"} end
            local list = self.profiles.List(player)
            if #list >= self.profiles.Limit then return {ok = false, error = "character_slots_full"} end
            if archetypeId ~= "human_male" and archetypeId ~= "human_female" then
                return {ok = false, error = "invalid_archetype"}
            end
            if not self.available(archetypeId) then return {ok = false, error = "assembly_not_ready"} end
            if os.clock() < (self.nextRequest[player] or 0) then return {ok = false, error = "rate_limited"} end
            self.nextRequest[player] = os.clock() + 1.5
            local checked, problem = self.validate(archetypeId, appearance)
            if not checked then return {ok = false, error = problem or "invalid_appearance"} end
            local created, persisted = self.profiles.Create(player, archetypeId, checked)
            if not created then return {ok = false, error = "character_save_failed"} end
            local record = self.profiles.Get(player)
            if not record then return {ok = false, error = "character_save_failed"} end
            -- Create committed the already validated appearance. Publish the
            -- selection stage before any preview/read validation can fail.
            player:SetAttribute("CharacterProfilePersisted", persisted)
            Roster.Publish(self, player)
            self:Stage(player, "selection")
            self.nextRequest[player] = nil
            return {ok = true, archetype = record.archetype, appearance = record.appearance,
                persisted = persisted, mode = "selection"}
        end)
    end
    local read = remotes:FindFirstChild("CharacterCreationRead") or Instance.new("RemoteFunction")
    assert(read:IsA("RemoteFunction"), "CharacterCreationRead must be RemoteFunction")
    read.Name = "CharacterCreationRead"
    read.Parent = remotes
    read.OnServerInvoke = function(player: Player, id: any)
        return self:Request(player, function() return Roster.Read(self, player, id) end)
    end
    local enter = remotes:FindFirstChild("CharacterCreationEnter") or Instance.new("RemoteFunction")
    assert(enter:IsA("RemoteFunction"), "CharacterCreationEnter must be RemoteFunction")
    enter.Name = "CharacterCreationEnter"
    enter.Parent = remotes
    enter.OnServerInvoke = function(player: Player, selectedId: any)
        return self:Request(player, function()
            if not self.enabled or not self.pending[player] or player:GetAttribute("CharacterCreationStatus") ~= "selection" then
                return {ok = false, error = "selection_not_pending"}
            end
            if not self.profiles.Ready(player) then return {ok = false, error = "profile_reload_required"} end
            if os.clock() < (self.nextRequest[player] or 0) then return {ok = false, error = "rate_limited"} end
            self.nextRequest[player] = os.clock() + 1
            local record = self.profiles.Get(player)
            if not record or record.id ~= selectedId or not self.available(record.archetype) then return {ok = false, error = "character_unavailable"} end
            local checked, problem = self.validate(record.archetype, record.appearance, true)
            if not checked then return {ok = false, error = problem or "saved_appearance_invalid"} end
            self.profiles.SetValidatedAppearance(player, checked)
            if self.startPlot.selectionEnabled ~= true then
                return self:FinishArrival(player,record.archetype,checked,self.profiles.SpawnFrame(player),nil,nil)
            end
            self:Stage(player, "plot_selection")
            self.nextRequest[player] = nil
            return {ok = true}
        end)
    end
    local plot = remotes:FindFirstChild("CharacterArrivalPlot") or Instance.new("RemoteFunction")
    assert(plot:IsA("RemoteFunction"), "CharacterArrivalPlot must be RemoteFunction")
    plot.Name = "CharacterArrivalPlot"
    plot.Parent = remotes
    plot.OnServerInvoke = function(player: Player, action: any, index: any)
        return self:Request(player, function()
            if self.startPlot.selectionEnabled ~= true or not self.pending[player] or player.Parent ~= Players
                or player:GetAttribute("CharacterCreationStatus") ~= "plot_selection" then
                return {ok = false, error = "plot_selection_not_pending"}
            end
            if action == "back" then
                if not self.enabled then return {ok=false,error="no_character_selection"} end
                Arrival.ClearView(player)
                self:Stage(player, "selection")
                return {ok = true}
            end
            local profile = if self.enabled or self.automatic then self.profiles.Get(player) else nil
            local house = profile and profile.houseSlug
            local slug = debugHouse or (if type(house) == "string" and house ~= "" then house else nil)
            if action == "list" then
                local plots = Arrival.List(slug, starterOnly)
                local preferred = self.startPlot.debugPlotIndex
                return {ok=true,plots=plots,preferredPlot=if studio and table.find(plots,preferred) then preferred else nil,
                    debugHouseUnavailable=if debugHouseUnavailable then true else nil}
            end
            if type(index) ~= "number" or index < 1 or index > 50 or index % 1 ~= 0 then
                return {ok = false, error = "invalid_plot"}
            end
            if action == "view" then
                if os.clock() < (self.nextRequest[player] or 0) then return {ok = false, error = "rate_limited"} end
                self.nextRequest[player] = os.clock() + 0.15
                local volume = Arrival.View(player, index, slug, starterOnly)
                if not volume then return {ok = false, error = "plot_taken", plots = Arrival.List(slug, starterOnly)} end
                return {ok = true, frame = volume.CFrame, size = volume.Size, hasHouse = slug ~= nil, debugHouseSlug = debugHouse}
            end
            if action ~= "claim" then return {ok = false, error = "invalid_action"} end
            if not self.enabled and not self.automatic then return self:FinishArrival(player,"",nil,nil,index,slug,starterOnly) end
            if not self.profiles.Ready(player) then return {ok = false, error = "profile_reload_required"} end
            local record = self.profiles.Get(player)
            if not record or not self.available(record.archetype) then return {ok = false, error = "character_unavailable"} end
            if self.automatic then
                local appearance, ok = self:AutomaticAppearance(player, record)
                if not ok then return {ok=false,error="saved_appearance_invalid"} end
                return self:FinishArrival(player,record.archetype,appearance,self.profiles.SpawnFrame(player),index,slug,starterOnly)
            end
            local checked, problem = self.validate(record.archetype, record.appearance, true)
            if not checked then return {ok = false, error = problem or "saved_appearance_invalid"} end
            return self:FinishArrival(player,record.archetype,checked,self.profiles.SpawnFrame(player),index,slug,starterOnly)
        end)
    end
    local switch = remotes:FindFirstChild("CharacterCreationManage") or Instance.new("RemoteFunction")
    assert(switch:IsA("RemoteFunction"), "CharacterCreationManage must be RemoteFunction")
    switch.Name = "CharacterCreationManage"
    switch.Parent = remotes
    switch.OnServerInvoke = function(player: Player)
        return self:Request(player, function()
            if player:GetAttribute("Game1GameplayTestActive") == true then return {ok=false,error="leave_gameplay_test_first"} end
            if not self.enabled or self.pending[player] or player:GetAttribute("CharacterCreationStatus") ~= "world" then
                return {ok = false, error = "not_in_world"}
            end
            local record = self.profiles.Get(player)
            if not record then return {ok = false, error = "character_unavailable"} end
            local character = player.Character
            if not character or character:GetAttribute("LifeState") ~= "Alive"
                or character:GetAttribute("InCombat") == true
                or character:GetAttribute("AttackEndsAt") ~= nil or character:GetAttribute("SkillCastMovementSerial") ~= nil
                or character:GetAttribute("Game1FishingPhase") ~= nil
                or (tonumber(character:GetAttribute("CombatUntilServerTime")) or 0) > workspace:GetServerTimeNow() then
                return {ok = false, error = "cannot_switch_while_fighting"}
            end
            -- Freeze world mutations before the profile checkpoint can yield.
            player:SetAttribute("CharacterCreationPending",true)
            local saved = self.profiles.RememberPosition(player, character)
            if not saved and not game:GetService("RunService"):IsStudio() then
                player:SetAttribute("CharacterCreationPending",false)
                return {ok = false, error = "position_save_failed"}
            end
            self:Stage(player, "selection")
            self.dismiss(player)
            Arrival.Release(player)
            self.nextRequest[player] = nil
            return {ok = true}
        end)
    end
end
function Gateway:Join(player: Player)
    if not self.enabled and not self.automatic then
        if self.startPlot.selectionEnabled == true then
            if player.Character then self.dismiss(player) end
            self:Stage(player,"plot_selection")
        else
            player:SetAttribute("CharacterCreationPending",false)
            task.defer(self.spawn,player,"",nil,nil)
        end
        return
    end
    -- Fail closed even while DataStore is yielding: no avatar appears during load.
    -- Defensive cleanup for Studio sessions where a default Roblox character
    -- may have been created before our earliest bootstrap hook ran.
    if player.Character then self.dismiss(player) end
    self:Stage(player, "loading")
    task.spawn(function()
        local record, persisted, usable = self.profiles.Load(player)
        if player.Parent ~= Players or not self.pending[player] then return end
        if not usable or (not persisted and not game:GetService("RunService"):IsStudio()) then
            self:Stage(player, "storage_unavailable")
            player:SetAttribute("CharacterProfilePersisted", false)
            return
        end
        if self.automatic then
            if not record then
                local archetype = self.defaultArchetype()
                if not archetype or not self.available(archetype) then
                    self:Stage(player, "storage_unavailable")
                    player:SetAttribute("CharacterLoadError", "default_archetype_unavailable")
                    return
                end
                local created, saved = self.profiles.Create(player, archetype, {})
                if not created or not saved or player.Parent ~= Players then
                    self:Stage(player, "storage_unavailable")
                    return
                end
                record = self.profiles.Get(player)
            end
            if not record or not self.available(record.archetype) then
                self:Stage(player, "storage_unavailable")
                return
            end
            Roster.Publish(self, player)
            player:SetAttribute("CharacterProfilePersisted", true)
            if self.startPlot.selectionEnabled == true then
                self:Stage(player, "plot_selection")
            else
                local appearance, ok = self:AutomaticAppearance(player, record)
                if not ok then self:Stage(player, "storage_unavailable"); return end
                local result = self:FinishArrival(player,record.archetype,appearance,self.profiles.SpawnFrame(player),nil,nil)
                if not result.ok then self:Stage(player, "storage_unavailable") end
            end
            return
        end
        Roster.Publish(self, player)
        if record then
            self:Stage(player, "selection")
        else
            self:Stage(player, "creation")
        end
        player:SetAttribute("CharacterProfilePersisted", persisted)
    end)
end
function Gateway:Leave(player: Player)
    Arrival.Release(player)
    Keys.Forget(player)
    SavedColors.Forget(player)
    self.pending[player] = nil
    self.nextRequest[player] = nil
end
return Gateway
