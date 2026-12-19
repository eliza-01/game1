--!strict
-- Character Creation coordination: authoritative server assembly, local previews,
-- right-side editor, one shared camera controller. No gameplay body/armor editing.
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local SavedColors = require(Shared:WaitForChild("character"):WaitForChild("CharacterCreationSavedColors"))
local FaceMaterials = require(Shared:WaitForChild("character"):WaitForChild("CharacterCreationMaterials"))
local GameOptions = require(Shared:WaitForChild("GameOptions"))
local CharacterRegistry = require(Shared:WaitForChild("character"):WaitForChild("CharacterRegistry"))
local SelectionScene = require(Shared:WaitForChild("character"):WaitForChild("CharacterSelectionScene"))
local EyeColors = require(Shared:WaitForChild("character"):WaitForChild("CharacterCreationEyeColors"))
local Catalog = require(Shared:WaitForChild("character"):WaitForChild("CharacterCreationAppearanceRegistry"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local CameraController = require(script.Parent:WaitForChild("CameraController"))
local Mounts = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("rig"):WaitForChild("RigidEquipmentMount"))
local AnimationRoot = script.Parent:WaitForChild("animation")
local AnimationController = require(AnimationRoot:WaitForChild("CharacterAnimationController"))
local MeshPreloader = require(script.Parent.Parent:WaitForChild("AssetMeshPreloader"))
local Preview = require(script.Parent:WaitForChild("CharacterCreationPreviewController"))
local Request = require(script.Parent:WaitForChild("CharacterCreationRequest"))
local AssetPrewarm = require(script.Parent:WaitForChild("CharacterCreationAssetPrewarm"))
local Editor = require(script.Parent:WaitForChild("CharacterCreationAppearanceView"))
local EyeEdit = require(script.Parent:WaitForChild("CharacterCreationEyeEdit"))
local FullScreenLayer = require(script.Parent.Parent:WaitForChild("FullScreenLayer"))
local Panel = require(script.Parent:WaitForChild("CharacterCreationPanel"))
local RosterView = require(script.Parent:WaitForChild("CharacterRosterView"))
local PlotSelectionView = require(script.Parent:WaitForChild("PlotSelectionView"))
local Controller = {}
local started = false

local function archetype(id: string): any?
    for _, row in ipairs(CharacterRegistry.archetypes or {}) do
        if row.id == id then return row end
    end
    return nil
end

local function defaults(id: string): any
    local row = archetype(id)
    local parts = (row and row.assembly and row.assembly.parts) or {}
    local options = (Catalog.archetypes or {})[id] or {}
    local selected = {materials = {},
        colors = {hair = table.clone((parts.hair or {}).colors or {}),
        eyes = EyeColors.Defaults(parts), eyebrows = (parts.eyebrow_l or {}).color or "#000000"}}
    for _, group in ipairs({"hair", "head", "eyes", "eyebrows"}) do
        local part = if group == "eyes" then "eye_l" elseif group == "eyebrows" then "eyebrow_l" else group
        local value = (parts[part] or {}).id or ""
        if group == "eyes" or group == "eyebrows" then value = string.gsub(value, "_[lr]$", "") end
        selected[group] = value
        if selected[group] == "" and options[group] and options[group][1] then
            selected[group] = options[group][1].id
        end
    end
    local allowed = GameOptions.CharacterCreationSettings().materialChoices or {}
    for _, group in ipairs(FaceMaterials.Groups) do
        local slot = FaceMaterials.Slot(group) :: string
        selected.materials[group] = (parts[slot] or {}).material or "Plastic"
        if not table.find(allowed[group] or {"Plastic"}, selected.materials[group]) then
            selected.materials[group] = "Plastic"
        end
    end
    return selected
end

function Controller.Start()
    if started then return end
    started = true
    local player = Players.LocalPlayer
    local settings = GameOptions.CharacterCreationSettings()
    local plotSettings = GameOptions.StartPlotSettings()
    if settings.enabled ~= true and not plotSettings.selectionEnabled then return end
    local gui = Instance.new("ScreenGui")
    gui.Name = "Game1CharacterCreation"
    gui.DisplayOrder = 240
    gui.IgnoreGuiInset = false
    gui.ResetOnSpawn = false
    gui.Enabled = true
    local playerGui = player:WaitForChild("PlayerGui")
    playerGui:SetAttribute("Game1CharacterSceneInputBlocked", true)
    gui.Parent = playerGui
    local curtain = Instance.new("Frame")
    curtain.Name = "SceneTransition"
    curtain.Size = UDim2.fromScale(1, 1)
    curtain.BackgroundColor3 = Color3.fromRGB(12, 17, 21)
    curtain.BorderSizePixel = 0
    curtain.Active = true
    curtain:SetAttribute("WorldInputPassthrough", true)
    curtain.ZIndex = 1
    curtain.Parent = FullScreenLayer.Create(gui, "Game1CreationCurtain", gui.DisplayOrder - 1)
    local curtainTween: Tween? = nil
    local function cover(opaque: boolean)
        if curtainTween then curtainTween:Cancel(); curtainTween = nil end
        curtain.Active = opaque
        if opaque then
            curtain.BackgroundTransparency = 0
        else
            curtainTween = TweenService:Create(curtain, TweenInfo.new(0.24), {BackgroundTransparency = 1})
            curtainTween:Play()
        end
    end
    local function remoteFor(name: string): RemoteFunction?
        local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 15)
        local item = remotes and remotes:WaitForChild(name, 15)
        return if item and item:IsA("RemoteFunction") then item else nil
    end
    if settings.enabled ~= true then
        PlotSelectionView.StartStandalone(gui,player,playerGui,remoteFor,cover)
        return
    end
    -- All presentation geometry is owned by the responsive panel module.
    local controls = Panel.Create(gui, settings, FullScreenLayer.Create(gui, "Game1CreationOverlay", 302))
    local title = controls.title
    local subtitle = controls.subtitle
    local editor = controls.editor
    local Palette = require(script.Parent:WaitForChild("CharacterCreationColorPalette"))
    local palette = Palette.new(controls.panel)
    local selected: string? = nil
    local selectedId: string? = nil
    local characters: {any} = {}
    local slotLimit = 0
    local confirmingDelete = false
    local stage = "loading"
    local lastStage = ""
    local pending = false
    local choices: {[string]: any} = {human_male = defaults("human_male"), human_female = defaults("human_female")}
    local eyeLocks: {[string]: EyeEdit.State} = {
        human_male = EyeEdit.New(choices.human_male.colors.eyes),
        human_female = EyeEdit.New(choices.human_female.colors.eyes),
    }
    local revisions: {[string]: number} = {human_male = 0, human_female = 0}
    local currentPreview: any? = nil
    local previewRequestBusy = false
    local epoch = 0
    local ready: {[string]: boolean} = {}
    local previewError: {[string]: boolean} = {}
    local readFailed = false
    local readFailureReason: string? = nil
    local sceneReady = false
    local leaving = false
    local activeScene: boolean? = nil
    local selectionAnchors: SelectionScene.Anchors? = nil
    local bootstrapPending: {[string]: boolean} = {}
    local bootstrapProgress: {[string]: number} = {}
    local reactionPending: {[string]: boolean} = {}
    local worldProgress: number? = nil
    local worldRecovery = false
    local recoveryBusy = false
    local plotSelection = if plotSettings.selectionEnabled then PlotSelectionView.Create(gui,remoteFor,cover,true) else nil
    local activeTab: string? = nil
    local submitting = false
    local male = controls.male :: TextButton
    local female = controls.female :: TextButton
    local enter = controls.enter :: TextButton
    local status = controls.status :: TextLabel

    local function bootstrapTotals(): (number, number)
        local total, completed = 0, 0
        for _, id in ipairs({"human_male", "human_female"}) do
            total += 1
            if bootstrapPending[id] ~= true then completed += 1 end
        end
        return total, completed
    end

    local function refreshBootstrapOverlay()
        local total, completed = bootstrapTotals()
        local busy = stage == "creation" and total > 0 and completed < total
        if not busy then
            bootstrapProgress = {}
            Panel.SetLoading(controls, false, "", 1)
            return
        end
        local partial = 0
        for id in pairs(bootstrapPending) do partial += bootstrapProgress[id] or 0 end
        local progress = math.clamp((completed + partial) / total, 0, 1)
        Panel.SetLoading(controls, true, Language.Translate("creation.loading_appearance_assets"), progress)
    end

    local function markBootstrapDone(id: string)
        if bootstrapPending[id] ~= true then return end
        bootstrapPending[id] = nil
        bootstrapProgress[id] = nil
        refreshBootstrapOverlay()
    end

    local function showStage(snap: boolean?)
        if stage == "selection" then
            return CameraController.ShowCharacterSelectionView(selected, if snap then 0 else settings.transitionSeconds, selectionAnchors)
        end
        local face = activeTab ~= nil
        local name = if not selected then "SelectionOverview"
            else if selected == "human_male" then (if face then "MaleFace" else "MaleFullBody")
            else (if face then "FemaleFace" else "FemaleFullBody")
        local seconds = if face then settings.faceTransitionSeconds else settings.transitionSeconds
        if not CameraController.ShowCreationView(name, if snap then 0 else seconds) then
            warn("[game1][character-creation] camera view unavailable: " .. name)
            return false
        end
        return true
    end

    local refresh: () -> ()
    local savedColors: {string} = {}
    local savedBusy = false
    local function paletteRequest(action: string, value: string?)
        if savedBusy then return end
        savedBusy = true
        palette:SetSaving(true, if action == "save" then "creation.palette_saving" else nil)
        task.spawn(function()
            local remote = remoteFor("CharacterCreationSavedColors")
            local ok, result = false, nil
            if remote then
                ok, result = Request.Invoke(remote, function() return player.Parent == Players end, 20, action, value)
            end
            savedBusy = false
            if ok and type(result) == "table" and result.ok == true then
                savedColors = SavedColors.Normalize(result.colors)
                palette:SetSavedColors(savedColors)
                palette:SetSaving(false, if not result.persisted then "creation.palette_session_only"
                    elseif action == "save" then "creation.palette_saved" else nil)
                if stage == "creation" then refresh() end
            else
                palette:SetSaving(false, "creation.palette_save_failed")
            end
        end)
    end
    local function requestPreview(id: string)
        local current = table.clone(choices[id])
        -- Geometry request is independent of live color/material edits.
        current.colors = nil; current.materials = nil
        ready[id] = false
        previewError[id] = nil
        refresh()
        revisions[id] = (revisions[id] or 0) + 1
        local version = revisions[id]
        task.spawn(function()
            -- PreviewService permits one in-flight request per player. Serialise
            -- Male/Female on first load and rapid hairstyle changes instead of
            -- racing RemoteFunction calls into preview_busy.
            while previewRequestBusy do
                if not gui.Enabled or revisions[id] ~= version then return end
                task.wait(0.04)
            end
            if not gui.Enabled or revisions[id] ~= version then return end
            previewRequestBusy = true
            local previewRemote = remoteFor("CharacterCreationPreview")
            if not gui.Enabled or revisions[id] ~= version then previewRequestBusy = false; return end
            local ok, response = false, nil
            if previewRemote then
                for attempt = 1, 3 do
                    ok, response = Request.Invoke(previewRemote, function()
                        return gui.Enabled and revisions[id] == version and not leaving
                    end, 30, id, current)
                    if not ok or type(response) ~= "table" or response.error ~= "preview_busy" then break end
                    if not gui.Enabled or revisions[id] ~= version then break end
                    task.wait(0.4 * attempt)
                end
            end
            previewRequestBusy = false
            if not gui.Enabled or revisions[id] ~= version then return end
            if not ok or type(response) ~= "table" or response.ok ~= true then
                local reason = if ok and type(response) == "table" then response.error else tostring(response or "network")
                warn("[game1][character-creation] preview failed: " .. tostring(reason))
                previewError[id] = true
                markBootstrapDone(id)
                refresh()
                return
            end
            if not currentPreview then return end
            local preview = currentPreview
            local function isCurrent(): boolean
                return gui.Enabled and revisions[id] == version and currentPreview == preview and not leaving
            end
            if stage == "selection" then
                -- The server declares whether the optional scene exists. A
                -- temporarily unstreamed scene must not choose a different camera.
                local deadline = os.clock() + 10
                while isCurrent() do
                    local expected = player:GetAttribute("Game1CharacterSelectionScene")
                    if expected == false then selectionAnchors = nil; break end
                    if expected == true then
                        selectionAnchors = SelectionScene.Resolve()
                        if selectionAnchors then break end
                    end
                    if os.clock() >= deadline then
                        previewError[id] = true
                        warn("[game1][character-creation] selection scene not replicated")
                        refresh()
                        return
                    end
                    task.wait(0.1)
                end
                if not isCurrent() then return end
            end
            -- The server's stream request is a bounded hint, not a guarantee
            -- that every decorative descendant has reached the client.
            if workspace.StreamingEnabled and not sceneReady then
                local deadline = os.clock() + 8
                while isCurrent() and player:GetAttribute("Game1CharacterSceneStreamReady") ~= stage
                    and os.clock() < deadline do task.wait(0.1) end
                if not isCurrent() then return end
            end
            if bootstrapPending[id] == true then bootstrapProgress[id] = 0; refreshBootstrapOverlay() end
            -- Preserve the shared selection-scene contract: preview.Set(..., stage, isCurrent, selectionAnchors)
            local preloadProgress = if bootstrapPending[id] == true then function(progress: number)
                if bootstrapPending[id] ~= true or not isCurrent() then return end
                bootstrapProgress[id] = progress
                refreshBootstrapOverlay()
            end else nil
            local called, created = pcall(preview.Set, preview, id, response.template, choices[id], stage, isCurrent, selectionAnchors,
                preloadProgress)
            if not isCurrent() then return end
            ready[id] = called and created == true
            previewError[id] = not ready[id]
            if not ready[id] then warn("[game1][character-creation] preview placement failed: " .. tostring(created)) end
            markBootstrapDone(id)
            if ready[id] and not sceneReady then
                sceneReady = showStage(true) == true
                if sceneReady then cover(false) else ready[id] = false; previewError[id] = true end
            end
            if ready[id] and reactionPending[id] then
                reactionPending[id] = nil
                if stage == "creation" and selected == id then preview:React(id) end
            end
            refresh()
        end)
    end

    local function react(id: string)
        if ready[id] and currentPreview then currentPreview:React(id)
        else reactionPending[id] = true end
    end
    local function pick(group: string, id: string)
        if stage ~= "creation" or not selected or pending or leaving then return end
        local values = choices[selected]
        if values[group] == id then return end
        values[group] = id
        if group == "hair" then
            -- Reset channels on hairstyle changes; extras may differ across styles.
            values.colors.hair = {}
        end
        reactionPending[selected] = true
        refresh()
        requestPreview(selected)
    end
    local function paint(group: string, value: string, channel: string?)
        if stage ~= "creation" or not selected or pending or leaving then return end
        local values = choices[selected]
        local previous = if channel then values.colors[group][channel] else values.colors[group]
        if group == "eyes" and channel then
            local pair = EyeEdit.Paint(values.colors.eyes, channel, value, eyeLocks[selected].locked)
            if pair.l == values.colors.eyes.l and pair.r == values.colors.eyes.r then return end
            values.colors.eyes = pair
        elseif previous == value then return
        elseif channel then values.colors[group][channel] = value
        else values.colors[group] = value end
        refresh()
        if currentPreview then currentPreview:Colors(selected, values.colors) end
        react(selected)
    end
    local function material(group: string, value: string)
        if stage ~= "creation" or not selected or pending or leaving then return end
        local allowed = (settings.materialChoices or {})[group] or {}
        if not table.find(allowed, value) or choices[selected].materials[group] == value then return end
        choices[selected].materials[group] = value
        refresh()
        if currentPreview then currentPreview:Materials(selected, choices[selected].materials) end
        react(selected)
    end
    local function customColor(group: string, channel: string?, value: string?, titleText: string)
        if stage ~= "creation" or not selected or pending or leaving then return end
        local id = selected
        local function preview(hex: string)
            if not id or not currentPreview then return end
            local temporary = table.clone(choices[id].colors)
            if group == "eyes" and channel then
                temporary.eyes = EyeEdit.Paint(temporary.eyes, channel, hex, eyeLocks[id].locked)
            elseif channel then
                temporary[group] = table.clone(temporary[group] or {})
                temporary[group][channel] = hex
            else temporary[group] = hex end
            currentPreview:Colors(id, temporary)
        end
        palette:Open(value, preview, function(hex)
            paint(group, hex, channel)
        end, function()
            if id and currentPreview then currentPreview:Colors(id, choices[id].colors) end
        end, titleText, function(hex) paletteRequest("save", hex) end)
    end
    local function visibleCategories(id: string?): {[string]: boolean}
        local catalog = if id then (Catalog.archetypes or {})[id] else nil
        local visible = {}
        for _, category in ipairs(Panel.Categories) do
            local entries = (catalog and catalog[category]) or {}
            visible[category] = #entries > 0
        end
        return visible
    end
    local function firstCategory(id: string): string?
        local visible = visibleCategories(id)
        for _, category in ipairs(Panel.Categories) do
            if visible[category] then return category end
        end
        return nil
    end
    refresh = function()
        title.Text = Language.Translate("creation.title")
        subtitle.Text = Language.Translate("creation.subtitle")
        male.Text = Language.Translate("creation.male")
        female.Text = Language.Translate("creation.female")
        enter.Text = Language.Translate(if stage == "creation" then "creation.create" else "creation.enter")
        male.BackgroundColor3 = if selected == "human_male" then Color3.fromRGB(81, 107, 98) else Color3.fromRGB(39, 51, 58)
        female.BackgroundColor3 = if selected == "human_female" then Color3.fromRGB(81, 107, 98) else Color3.fromRGB(39, 51, 58)
        local visible = visibleCategories(selected)
        if activeTab and not visible[activeTab] then activeTab = nil end
        Panel.UpdateTabs(controls, stage == "creation" and selected ~= nil and not pending, activeTab, visible)
        local selectedReady = selected ~= nil and ready[selected] == true
        local retry = (selected ~= nil and previewError[selected] == true) or (stage == "selection" and readFailed)
        local busy = pending or leaving or next(bootstrapPending) ~= nil
        male.Active = not busy
        female.Active = not busy
        enter.Active = not busy and not confirmingDelete and (retry or (selectedReady and sceneReady))
            and (stage == "creation" or stage == "selection")
        if retry then enter.Text = Language.Translate("creation.retry") end
        if busy then enter.Text = Language.Translate(if stage == "selection" and selected then "creation.entering_world" else if stage == "selection" then "creation.loading_profile" else "creation.working") end
        enter.AutoButtonColor = enter.Active
        enter.BackgroundColor3 = if enter.Active then Color3.fromRGB(215, 179, 115) else Color3.fromRGB(55, 65, 69)
        enter.TextColor3 = if enter.Active then Color3.fromRGB(17, 24, 30) else Color3.fromRGB(198, 207, 210)
        if stage == "creation" then
            Editor.Render(editor, if selected then (Catalog.archetypes or {})[selected] else nil,
                if selected then choices[selected] else nil, pick, paint, activeTab,
                settings, material, customColor, if selected then eyeLocks[selected].locked else true,
                function(side: string)
                    if stage ~= "creation" or not selected or pending or leaving then return end
                    palette:Close()
                    local values = choices[selected]
                    values.colors.eyes = EyeEdit.Toggle(eyeLocks[selected], values.colors.eyes, side)
                    refresh()
                    if currentPreview then currentPreview:Colors(selected, values.colors) end
                    react(selected)
                end, savedColors)
            controls.invalidateCanvas()
        end
        RosterView.Render(controls, stage, characters, selectedId, slotLimit, busy, confirmingDelete,
            (tonumber(player:GetAttribute("CharacterRosterCount")) or 0) > 0)
        Panel.SetMode(controls, stage)
        if worldRecovery then
            Panel.SetRecovery(controls, Language.Translate("creation.unavailable"))
        elseif submitting then
            Panel.SetSubmitting(controls, true, Language.Translate(
                if leaving or (submitting and stage == "selection") then "creation.entering_world" else "creation.working"), worldProgress)
        elseif next(bootstrapPending) then
            refreshBootstrapOverlay()
        elseif stage == "selection" and pending and not retry and not selectedReady then
            Panel.SetSubmitting(controls, true, Language.Translate("creation.loading_profile"))
        else
            Panel.SetSubmitting(controls, false, "")
        end
        if stage == "selection" then
            local index = RosterView.Index(characters, selectedId)
            Panel.SetSelection(controls, selected, if index then characters[index].level else nil)
            title.Text = Language.Translate("creation.selection_title")
            subtitle.Text = ""
        elseif stage == "loading" then
            title.Text = Language.Translate("creation.loading_profile")
            subtitle.Text = ""
        elseif stage == "storage_unavailable" then
            title.Text = Language.Translate("creation.selection_title")
            subtitle.Text = Language.Translate("creation.storage_unavailable")
        end
        if confirmingDelete then status.Text = Language.Translate("creation.delete_warning")
        elseif retry then status.Text = Language.Translate(if readFailureReason == "profile_reload_required" then "creation.profile_reload" elseif readFailed then "creation.unavailable" else "creation.preview_failed")
        elseif selected and not selectedReady and not pending then status.Text = Language.Translate("creation.loading_profile")
        elseif selectedReady and not pending and status.Text == Language.Translate("creation.loading_profile") then status.Text = "" end
    end

    male.Activated:Connect(function()
        if pending or leaving or next(bootstrapPending) ~= nil or stage ~= "creation" then return end
        palette:Close()
        local changed = selected ~= "human_male" or activeTab ~= firstCategory("human_male")
        if selected and selected ~= "human_male" then reactionPending[selected] = nil end
        selected = "human_male"; activeTab = firstCategory("human_male")
        status.Text = ""
        controls.content.CanvasPosition = Vector2.zero
        refresh(); showStage()
        if changed then react("human_male") end
    end)
    female.Activated:Connect(function()
        if pending or leaving or next(bootstrapPending) ~= nil or stage ~= "creation" then return end
        palette:Close()
        local changed = selected ~= "human_female" or activeTab ~= firstCategory("human_female")
        if selected and selected ~= "human_female" then reactionPending[selected] = nil end
        selected = "human_female"; activeTab = firstCategory("human_female")
        status.Text = ""
        controls.content.CanvasPosition = Vector2.zero
        refresh(); showStage()
        if changed then react("human_female") end
    end)
    for _, key in ipairs(Panel.Categories) do
        local category = key
        controls.tabs[category].Activated:Connect(function()
            if stage ~= "creation" or not selected or pending or leaving then return end
            if not controls.tabs[category].Visible then return end
            palette:Close()
            activeTab = if activeTab == category then nil else category
            controls.content.CanvasPosition = Vector2.zero
            refresh(); showStage()
            react(selected)
        end)
    end
    local function readSelection(id: string?, previousError: string?)
        local token = epoch
        readFailed = false; readFailureReason = nil
        confirmingDelete = false
        pending = true
        status.Text = Language.Translate("creation.loading_profile")
        refresh()
        task.spawn(function()
            local ok, response = false, nil
            local readRemote = remoteFor("CharacterCreationRead")
            if epoch ~= token or leaving then return end
            if readRemote then
                ok, response = Request.Invoke(readRemote, function() return epoch == token and not leaving end, 25, id)
            end
            if epoch ~= token or stage ~= "selection" or leaving then return end
            pending = false
            if not ok or type(response) ~= "table" or response.ok ~= true
                or (response.archetype ~= "human_male" and response.archetype ~= "human_female")
                or type(response.characters) ~= "table" or type(response.selectedId) ~= "string" then
                revisions.human_male += 1; revisions.human_female += 1
                if currentPreview then currentPreview:KeepOnly(nil) end
                selectedId = nil; characters = {}; selected = nil
                readFailed = true
                readFailureReason = if ok and type(response) == "table" then response.error else nil
                refresh()
                return
            end
            local changedSlot = selectedId ~= response.selectedId
            selectedId = response.selectedId
            characters = response.characters
            slotLimit = response.limit
            selected = response.archetype
            revisions.human_male += 1; revisions.human_female += 1
            ready = {}; previewError = {}; sceneReady = false
            if currentPreview then
                if changedSlot then currentPreview:KeepOnly(nil) else currentPreview:KeepOnly(selected) end
            end
            if type(response.appearance) ~= "table" then
                readFailed = true -- management stays available even for invalid appearance
                refresh()
                return
            end
            choices[selected] = response.appearance
            status.Text = previousError or ""
            requestPreview(selected)
        end)
    end
    local function rosterAction(action: string, id: string?)
        if pending or leaving or submitting then return end
        confirmingDelete = false
        pending = true; submitting = true
        refresh()
        local token = epoch
        task.spawn(function()
            local remote = remoteFor("CharacterCreationRoster")
            if epoch ~= token or leaving then return end
            local ok, response = false, nil
            if remote then
                ok, response = Request.Invoke(remote, function() return epoch == token and not leaving end, 35, action, id)
            end
            if epoch ~= token or leaving then return end
            pending = false; submitting = false
            if not ok or type(response) ~= "table" or response.ok ~= true then
                status.Text = Language.Translate("creation.unavailable") .. " (" .. tostring(if ok and type(response) == "table" then response.error else response or "network") .. ")"
                refresh()
                -- A transport failure may hide a committed delete. Reload the
                -- authoritative list before allowing another destructive action.
                if action == "delete" and stage == "selection" then readSelection(nil, status.Text) end
                return
            end
            if action == "delete" and stage == "selection" then readSelection() else refresh() end
        end)
    end
    controls.previousCharacter.Activated:Connect(function()
        if stage ~= "selection" or pending or leaving or confirmingDelete then return end
        local id = RosterView.Adjacent(characters, selectedId, -1)
        if id then readSelection(id) end
    end)
    controls.nextCharacter.Activated:Connect(function()
        if stage ~= "selection" or pending or leaving or confirmingDelete then return end
        local id = RosterView.Adjacent(characters, selectedId, 1)
        if id then readSelection(id) end
    end)
    controls.newCharacter.Activated:Connect(function()
        if pending or leaving or submitting then return end
        if confirmingDelete then confirmingDelete = false; status.Text = ""; refresh(); return end
        if stage == "selection" and selectedId and #characters < slotLimit then rosterAction("new", nil)
        elseif stage == "creation" and (tonumber(player:GetAttribute("CharacterRosterCount")) or 0) > 0 then rosterAction("cancel", nil) end
    end)
    controls.deleteCharacter.Activated:Connect(function()
        if stage ~= "selection" or pending or leaving or not selectedId then return end
        if confirmingDelete then rosterAction("delete", selectedId)
        else confirmingDelete = true; refresh() end
    end)
    enter.Activated:Connect(function()
        if pending or leaving or (stage ~= "creation" and stage ~= "selection") then return end
        if confirmingDelete then return end
        if next(bootstrapPending) ~= nil then return end
        if stage == "selection" and readFailed then readSelection(); return end
        if not selected then return end
        if previewError[selected] then requestPreview(selected); return end
        if not ready[selected] or not sceneReady then return end
        palette:Close()
        pending = true
        submitting = true
        worldProgress = nil
        status.Text = ""
        refresh()
        local chosen = selected
        local requestedStage = stage
        local token = epoch
        task.spawn(function()
            local remote: RemoteFunction? = nil
            local reason = "network"
            local attempts = if requestedStage == "creation" then 4 else 1
            for attempt = 1, attempts do
                if epoch ~= token or leaving then return end
                if not remote then
                    remote = remoteFor(if requestedStage == "creation" then "CharacterCreationSelect" else "CharacterCreationEnter")
                end
                if epoch ~= token or leaving then return end
                local ok, response = false, nil
                if remote then
                    if requestedStage == "creation" then
                        ok, response = Request.Invoke(remote, function() return epoch == token and not leaving end, 35, chosen, choices[chosen])
                    else
                        ok, response = Request.Invoke(remote, function() return epoch == token and not leaving end, 35, selectedId)
                    end
                end
                if epoch ~= token or leaving then return end
                if ok and type(response) == "table" and response.ok == true then
                    -- Stage attributes, not the RPC response, own the scene transition.
                    local deadline = os.clock() + 8
                    while epoch == token and not leaving and os.clock() < deadline do task.wait(0.1) end
                    if epoch ~= token or leaving then return end
                    reason = "stage_timeout"
                else
                    reason = tostring(if ok and type(response) == "table" then response.error else response or "network")
                end
                warn("[game1][character-creation] " .. requestedStage .. " attempt " .. attempt .. ": " .. reason)
                if requestedStage ~= "creation" or not ({network = true, request_in_progress = true,
                    request_failed = true, rate_limited = true, assembly_not_ready = true,
                    character_save_failed = true, stage_timeout = true})[reason] then break end
                if attempt < attempts then task.wait(math.min(2 ^ attempt, 5)) end
            end
            if epoch ~= token or leaving then return end
            submitting = false
            status.Text = if reason == "profile_reload_required" then Language.Translate("creation.profile_reload") else Language.Translate("creation.unavailable") .. " (" .. reason .. ")"
            pending = false; refresh()
        end)
    end)
    controls.recovery.Activated:Connect(function()
        if not worldRecovery or recoveryBusy or not leaving then return end
        recoveryBusy = true
        local token = epoch
        task.spawn(function()
            local remote = remoteFor("CharacterCreationManage")
            if epoch ~= token or not worldRecovery then return end
            local ok, response = false, nil
            if remote then
                ok, response = Request.Invoke(remote, function() return epoch == token and worldRecovery end, 20)
            end
            if epoch ~= token or not worldRecovery then return end
            recoveryBusy = false
            if not ok or type(response) ~= "table" or response.ok ~= true then
                Panel.SetRecovery(controls, Language.Translate("creation.unavailable"))
            end
        end)
    end)
    local function sync()
        local nextStage = tostring(player:GetAttribute("CharacterCreationStatus") or "loading")
        -- Attributes can replicate in either order. Stage owns the transition;
        -- pending remains a server gate for existing consumers.
        local active = nextStage ~= "world"
        if active == activeScene and (not active or nextStage == lastStage) then return end
        epoch += 1
        local token = epoch
        activeScene = active
        revisions.human_male += 1
        revisions.human_female += 1
        palette:Close()
        submitting = not active
        worldProgress = nil
        worldRecovery = false; recoveryBusy = false
        Panel.SetSubmitting(controls, submitting, Language.Translate("creation.entering_world"))
        cover(true)
        if currentPreview then currentPreview:Destroy(); currentPreview = nil end
        if plotSelection then plotSelection.SetVisible(false) end
        if active then
            playerGui:SetAttribute("Game1CharacterSceneInputBlocked", true)
            gui.Enabled = true
            controls.panel.Visible = true
            leaving = false
            stage = nextStage
            lastStage = nextStage
            pending = false; activeTab = nil
            selected = nil; selectedId = nil; characters = {}; confirmingDelete = false
            ready = {}; previewError = {}; readFailed = false; readFailureReason = nil; sceneReady = false; selectionAnchors = nil
            status.Text = ""
            bootstrapPending = {}
            bootstrapProgress = {}
            reactionPending = {}
            Panel.SetLoading(controls, false, "", 1)
            if stage == "creation" or stage == "selection" then
                currentPreview = Preview.new(settings, function()
                    return gui.Enabled and sceneReady and not pending and not leaving and not submitting
                        and not controls.overlay.Visible and not palette.root.Visible
                        and next(bootstrapPending) == nil
                end, function() return selected, stage == "creation" end)
            end
            if stage == "creation" then
                paletteRequest("read", nil)
                choices.human_male = defaults("human_male")
                choices.human_female = defaults("human_female")
                for id, choice in pairs(choices) do
                    eyeLocks[id] = EyeEdit.New(choice.colors.eyes)
                end
                bootstrapPending = {human_male = true, human_female = true}
                bootstrapProgress = {}
                refresh(); showStage(true); refreshBootstrapOverlay()
                requestPreview("human_male")
                requestPreview("human_female")
                task.spawn(function()
                    local function current(): boolean return epoch == token and not leaving and not submitting end
                    local waitUntil = os.clock() + 60
                    while current() and next(bootstrapPending) ~= nil and os.clock() < waitUntil do task.wait(0.1) end
                    if next(bootstrapPending) ~= nil then return end
                    if not current() or not ready.human_male or not ready.human_female then return end
                    -- Once an actual geometry edit starts, retire optional warm;
                    -- any missing asset will use the original foreground path.
                    local maleRevision, femaleRevision = revisions.human_male, revisions.human_female
                    local function idle(): boolean
                        return current() and revisions.human_male == maleRevision and revisions.human_female == femaleRevision
                            and not previewRequestBusy and ready.human_male == true and ready.human_female == true
                    end
                    local remote = remoteFor("CharacterCreationWarmComponent")
                    if not remote or not idle() then return end
                    local ok, problem = pcall(AssetPrewarm.Run, remote, idle)
                    if not ok then warn("[game1][character-creation] optional component warm: " .. tostring(problem)) end
                end)
            elseif stage == "selection" then
                refresh()
                readSelection()
            elseif stage == "plot_selection" and plotSelection then
                controls.panel.Visible = false
                plotSelection.SetVisible(true)
            else
                refresh()
            end
        else
            lastStage = ""
            leaving = true
            controls.panel.Visible = false
            task.spawn(function()
                -- CharacterAdded/RootCollider replication may follow the world
                -- attribute. Keep the curtain until the gameplay camera owns a root.
                local began = os.clock()
                while epoch == token do
                    while epoch == token and not CameraController.ClearCreationView() do
                        if not worldRecovery and os.clock() - began > 20 then
                            worldRecovery = true
                            warn("[game1][character-creation] gameplay root timeout; waiting for replication or return to selection")
                            Panel.SetRecovery(controls, Language.Translate("creation.unavailable"))
                        end
                        RunService.RenderStepped:Wait()
                    end
                    if epoch ~= token then return end
                    worldRecovery = false; recoveryBusy = false
                    Panel.SetSubmitting(controls, true, Language.Translate("creation.entering_world"))
                    local model = player.Character
                    if model then
                        local function current(): boolean
                            return epoch == token and player.Character == model and leaving
                        end
                        local actor = archetype(tostring(model:GetAttribute("CharacterArchetype") or selected or ""))
                        if actor and actor.visualMode == "assembly" then
                            local deadline = os.clock() + 12
                            while current() and not Mounts.HairAssemblyReady(model) and os.clock() < deadline do
                                RunService.Heartbeat:Wait()
                            end
                            if current() and not Mounts.HairAssemblyReady(model) then
                                warn("[game1][character-creation] world hair constraint replication incomplete")
                            end
                        end
                        if current() then
                            local ok, loaded = pcall(MeshPreloader.PreloadModel, model, current, function(progress: number)
                                if not current() then return end
                                worldProgress = progress * 0.65
                                Panel.SetSubmitting(controls, true, Language.Translate("creation.entering_world"), worldProgress)
                            end)
                            if current() and CameraController.ClearCreationView() then
                                if not ok or not loaded then warn("[game1][character-creation] world preload incomplete; continue with engine streaming") end
                                worldProgress = math.max(worldProgress or 0, 0.65)
                                Panel.SetSubmitting(controls, true, Language.Translate("creation.entering_world"), worldProgress)
                                local deadline = os.clock() + 12
                                local playerReady = AnimationController.WaitForPrewarm(model, current, deadline)
                                if current() and CameraController.ClearCreationView() then
                                    if not playerReady then
                                        warn("[game1][character-creation] player animation preload incomplete; continue with on-demand playback")
                                    end
                                    worldProgress = 1
                                    Panel.SetSubmitting(controls, true, Language.Translate("creation.entering_world"), worldProgress)
                                    break
                                end
                            end
                        end
                    end
                    -- Character changed while preloading: retry against the new root.
                    began = os.clock(); worldProgress = nil
                    RunService.Heartbeat:Wait()
                end
                if epoch ~= token then return end
                controls.panel.Visible = false
                submitting = false
                Panel.SetSubmitting(controls, false, "")
                cover(false)
                task.wait(0.25)
                if epoch == token then
                    gui.Enabled = false; leaving = false
                    playerGui:SetAttribute("Game1CharacterSceneInputBlocked", false)
                end
            end)
        end
    end
    player:GetAttributeChangedSignal("CharacterCreationPending"):Connect(sync)
    player:GetAttributeChangedSignal("CharacterCreationStatus"):Connect(sync)
    player:GetAttributeChangedSignal("CharacterProfilePersisted"):Connect(refresh)
    player:GetAttributeChangedSignal("CharacterRosterCount"):Connect(refresh)
    player:GetAttributeChangedSignal("CharacterLevel"):Connect(refresh)
    Language.Changed:Connect(refresh)
    refresh()
    sync()
end
return Controller
