-- Studio owns the draft and map gesture. The host owns saved records and projection.
local Authoring = {}

-- List-only keys: never reorder or mutate the Database catalog itself.
local function speciesName(species)
    return species.nameEn ~= "" and species.nameEn or species.key
end

local function minimumLevel(species)
    local minimum
    for _, row in ipairs(species.levels) do
        if not minimum or row.level < minimum then minimum = row.level end
    end
    return minimum
end

local function matchesName(name, query)
    return string.find(string.lower(name), query, 1, true) ~= nil
end

local function sortEntries(entries, key, descending)
    table.sort(entries, function(a, b)
        if key == "level" and a.level ~= b.level then
            if a.level == nil then return false end
            if b.level == nil then return true end
            if descending then return a.level > b.level end
            return a.level < b.level
        end
        if a.name ~= b.name then
            if key == "name" and descending then return a.name > b.name end
            return a.name < b.name
        end
        return a.id < b.id
    end)
end

local function speciesCaption(species)
    local name = species.nameEn ~= "" and species.nameEn or species.key
    local levels, seen = {}, {}
    for _, row in ipairs(species.levels) do
        if not seen[row.level] then
            seen[row.level] = true
            table.insert(levels, row.level)
        end
    end
    table.sort(levels)
    if #levels == 0 then return name end
    return name .. " Lvl " .. table.concat(levels, "/")
end

function Authoring.new(services)
    local plugin, runService, http = services.plugin, services.RunService, services.HttpService
    local markers, visibility = services.markers, services.markerVisibility
    local info = DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 360, 590, 310, 330)
    local dock = plugin:CreateDockWidgetPluginGui("Game1MonsterSpawnAuthoring_v1", info)
    dock.Title = "game1 · Monster Spawns"
    local toolbarButton = services.toolbar:CreateButton("Game1MonsterSpawnAuthoring", "Author monster spawn zones in Studio", "", "Monster Spawns")
    toolbarButton.ClickableWhenViewportHidden = true
    local tabs = Instance.new("Frame")
    tabs.Name = "MonsterSpawnTabs"
    tabs.Size = UDim2.new(1, 0, 0, 38)
    tabs.BackgroundColor3 = Color3.fromRGB(26, 31, 39)
    tabs.BorderSizePixel = 0
    tabs.Parent = dock
    local tabButtons = {}
    local function tab(key, caption, index)
        local item = Instance.new("TextButton")
        item.Name = caption .. "Tab"
        item.Position = UDim2.new(index * 0.5, 9, 0, 5)
        item.Size = UDim2.new(0.5, -12, 0, 28)
        item.Text = caption; item.TextSize = 16; item.Font = Enum.Font.SourceSansSemibold
        item.BorderSizePixel = 0; item.Parent = tabs
        tabButtons[key] = item
        return item
    end
    tab("spawns", "Spawns", 0)
    tab("monsters", "Monsters", 1)
    local canvas = Instance.new("ScrollingFrame")
    canvas.BackgroundColor3 = Color3.fromRGB(26, 31, 39)
    canvas.BorderSizePixel = 0
    canvas.Position = UDim2.fromOffset(0, 38)
    canvas.Size = UDim2.new(1, 0, 1, -38)
    canvas.CanvasSize = UDim2.new()
    canvas.AutomaticCanvasSize = Enum.AutomaticSize.Y
    canvas.ScrollBarThickness = 6
    canvas.Parent = dock
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = canvas
    local pad = Instance.new("UIPadding")
    pad.PaddingTop = UDim.new(0, 9); pad.PaddingBottom = UDim.new(0, 9)
    pad.PaddingLeft = UDim.new(0, 9); pad.PaddingRight = UDim.new(0, 15)
    pad.Parent = canvas
    local order = 0
    local status = Instance.new("TextLabel")
    status.Size = UDim2.new(1, 0, 0, 52); status.TextWrapped = true; status.BackgroundTransparency = 1
    status.TextColor3 = Color3.fromRGB(187, 219, 211); status.TextSize = 15; status.Font = Enum.Font.SourceSans
    status.Text = "Open Control Center to load Database."
    status.LayoutOrder = 0; status.Parent = canvas
    local content = Instance.new("Frame")
    content.BackgroundTransparency = 1; content.Size = UDim2.new(1, 0, 0, 0)
    content.AutomaticSize = Enum.AutomaticSize.Y; content.LayoutOrder = 1; content.Parent = canvas
    local catalog, draft, group, selected = nil, nil, nil, nil
    local page, rebindRecord, copyRecord, copying = "spawns", nil, nil, false
    local pagePreferences = {}
    local showAllButton
    local eyes = {}
    local busy = false
    local searchText, sortKey, descending = "", "name", false
    local placement = nil
    local function redrawPreview()
        if not draft then return end
        if placement then placement.Update(draft)
        elseif draft.position then markers.UpdatePreview(draft) end
    end
    local renderList, renderForm, refreshMonsterControls, switchPage, beginPlacement
    local function escape(input)
        if placement and input.KeyCode == Enum.KeyCode.Escape then placement.Cancel() end
    end
    canvas.InputBegan:Connect(escape)
    local function setStatus(text) status.Text = tostring(text) end
    local function guard()
        assert(not runService:IsRunning(), "Stop Play before editing monster spawn zones")
    end
    local function request(path, payload)
        guard()
        local options = {Url = services.agentBaseUrl .. path, Method = if payload then "POST" else "GET",
            Headers = {["X-Control-Token"] = services.agentToken, ["Content-Type"] = "application/json"}}
        if payload then options.Body = http:JSONEncode(payload) end
        local response = http:RequestAsync(options)
        local result = http:JSONDecode(response.Body)
        if not response.Success then error(result.error or tostring(response.StatusCode)) end
        return result
    end
    local function run(action)
        if busy then return end
        busy = true
        local ok, err = pcall(action)
        busy = false
        if not ok then setStatus(err) end
    end
    local function clear()
        showAllButton = nil
        table.clear(eyes)
        content:ClearAllChildren()
        canvas.CanvasPosition = Vector2.zero
        local list = Instance.new("UIListLayout")
        list.SortOrder = Enum.SortOrder.LayoutOrder; list.Padding = UDim.new(0, 6); list.Parent = content
        order = 0
    end
    local function line(parent, class, text, height)
        local item = Instance.new(class)
        order += 1
        item.LayoutOrder = order; item.Size = UDim2.new(1, 0, 0, height or 30)
        item.BackgroundColor3 = Color3.fromRGB(43, 52, 63); item.BorderSizePixel = 0
        item.Text = text; item.TextColor3 = Color3.fromRGB(231, 238, 243); item.TextSize = 15
        item.Font = Enum.Font.SourceSans; item.Parent = parent
        if item:IsA("GuiButton") or item:IsA("TextBox") then item.InputBegan:Connect(escape) end
        return item
    end
    local function label(text, height)
        local item = line(content, "TextLabel", text, height or 24)
        item.BackgroundTransparency = 1; item.TextXAlignment = Enum.TextXAlignment.Left; item.TextWrapped = true
        return item
    end
    local function button(text, callback)
        local item = line(content, "TextButton", text, 32)
        item.Activated:Connect(function()
            if runService:IsRunning() then setStatus("Stop Play before editing spawn zones"); return end
            if not busy then callback() end
        end)
        return item
    end
    local function updateTabs()
        for key, item in pairs(tabButtons) do
            item.BackgroundColor3 = if key == page then Color3.fromRGB(55, 102, 97) else Color3.fromRGB(43, 52, 63)
            item.TextColor3 = if key == page then Color3.fromRGB(243, 250, 247) else Color3.fromRGB(187, 204, 211)
            item.AutoButtonColor = key ~= page
        end
    end
    local function eyeState(item, id)
        local shown = visibility:IsMonsterMarkerVisible(id)
        item.Name = if shown then "HideSpawnMarker" else "ShowSpawnMarker"
        item.Text = if shown then "\u{1F441}" else "\u{2298}"
        item.TextColor3 = if shown then Color3.fromRGB(128, 232, 199) else Color3.fromRGB(165, 176, 190)
    end
    refreshMonsterControls = function(id)
        if showAllButton then showAllButton.Text = "Show all: " .. visibility:GetMonsterVisibilityMode() end
        if id then
            if eyes[id] then eyeState(eyes[id], id) end
        else
            for key, item in pairs(eyes) do eyeState(item, key) end
        end
    end
    local function spawnControls()
        showAllButton = button("", function()
            visibility:SetMonsterVisible(visibility:GetMonsterVisibilityMode() ~= "On")
        end)
        showAllButton.Name = "ShowAllMonsterMarkers"
        refreshMonsterControls()
    end
    local function spawnRow(record, caption, selectRecord, copy)
        local row = Instance.new("Frame")
        order += 1
        row.LayoutOrder = order; row.Size = UDim2.new(1, 0, 0, 32)
        row.BackgroundTransparency = 1; row.Parent = content
        local eye = line(row, "TextButton", "", 32)
        eye.Size = UDim2.fromOffset(34, 32); eye.TextSize = 17
        eyes[record.spawnId] = eye; eyeState(eye, record.spawnId)
        eye.Activated:Connect(function()
            if busy or runService:IsRunning() then return end
            visibility:SetMonsterMarkerVisible(record.spawnId, not visibility:IsMonsterMarkerVisible(record.spawnId))
        end)
        local title = line(row, "TextButton", caption, 32)
        title.Name = "EditSpawn"; title.Size = UDim2.new(1, -86, 1, 0)
        title.Position = UDim2.fromOffset(38, 0); title.TextTruncate = Enum.TextTruncate.AtEnd
        title.Activated:Connect(function() if not busy and not runService:IsRunning() then selectRecord() end end)
        local duplicate = line(row, "TextButton", "Copy", 32)
        duplicate.Name = "CopySpawn"; duplicate.Size = UDim2.fromOffset(44, 32)
        duplicate.Position = UDim2.new(1, -44, 0, 0)
        duplicate.Activated:Connect(function() if not busy and not runService:IsRunning() then copy() end end)
        return row
    end
    -- Reuse the list rows: typing only toggles visibility; sorting only changes LayoutOrder.
    -- The search field is never rebuilt while it has keyboard focus.
    local function pickerControls()
        local search = line(content, "TextBox", searchText, 32)
        search.PlaceholderText = "Search monster name…"
        search.ClearTextOnFocus = false
        local row = Instance.new("Frame")
        order += 1; row.LayoutOrder = order; row.Size = UDim2.new(1,0,0,30)
        row.BackgroundTransparency = 1; row.Parent = content
        local nameButton = line(row, "TextButton", "", 30)
        nameButton.Size = UDim2.new(0.5,-3,1,0)
        local levelButton = line(row, "TextButton", "", 30)
        levelButton.Size = UDim2.new(0.5,-3,1,0); levelButton.Position = UDim2.new(0.5,3,0,0)
        local sections = {}
        local function applySort()
            local arrow = descending and " ↓" or " ↑"
            nameButton.Text = "Name" .. (sortKey == "name" and arrow or "")
            levelButton.Text = "Level (min)" .. (sortKey == "level" and arrow or "")
            for _, section in ipairs(sections) do
                sortEntries(section.entries, sortKey, descending)
                for i, entry in ipairs(section.entries) do
                    entry.button.LayoutOrder = section.start + i
                end
            end
        end
        local function applySearch()
            local query = string.lower(searchText):match("^%s*(.-)%s*$")
            for _, section in ipairs(sections) do
                local visible = 0
                for _, entry in ipairs(section.entries) do
                    local show = matchesName(entry.name, query)
                    entry.button.Visible = show
                    if show then visible += 1 end
                end
                section.empty.Visible = visible == 0
            end
        end
        local function selectSort(key)
            if busy or runService:IsRunning() then return end
            descending = sortKey == key and not descending
            sortKey = key
            applySort()
        end
        nameButton.Activated:Connect(function() selectSort("name") end)
        levelButton.Activated:Connect(function() selectSort("level") end)
        search:GetPropertyChangedSignal("Text"):Connect(function()
            if not search.Parent then return end
            searchText = search.Text
            applySearch()
        end)
        local function section(title)
            label(title, 28)
            local section = {start = order, entries = {}}
            table.insert(sections, section)
            return section
        end
        local function add(section, item, name, level, id)
            table.insert(section.entries, {button = item, name = string.lower(name), level = level, id = id})
        end
        local function finish(section)
            section.empty = label("No matching monsters", 24)
        end
        return section, add, finish, function() applySort(); applySearch() end
    end
    local function numberField(title, key, step, lo, hi, integer)
        local fieldDraft = draft
        label(title)
        local row = Instance.new("Frame")
        order += 1; row.LayoutOrder = order; row.Size = UDim2.new(1,0,0,30); row.BackgroundTransparency = 1; row.Parent = content
        local minus = line(row, "TextButton", "−", 30); minus.Size = UDim2.fromOffset(36,30)
        local input = line(row, "TextBox", tostring(draft[key]), 30); input.ClearTextOnFocus = false
        input.Size = UDim2.new(1,-84,0,30); input.Position = UDim2.fromOffset(42,0)
        local plus = line(row,"TextButton","+",30); plus.Size = UDim2.fromOffset(36,30); plus.Position = UDim2.new(1,-36,0,0)
        local function set(v)
            if draft ~= fieldDraft or not input.Parent then return end
            if busy or runService:IsRunning() then input.Text = tostring(draft[key]); return end
            local n = tonumber(v)
            if n and n == n and n ~= math.huge and n ~= -math.huge then
                n = math.clamp(n, lo, hi); if integer then n = math.floor(n) end
                draft[key] = n
            end
            input.Text = tostring(draft[key])
            redrawPreview()
        end
        minus.Activated:Connect(function() if draft == fieldDraft then set(draft[key]-step) end end)
        plus.Activated:Connect(function() if draft == fieldDraft then set(draft[key]+step) end end)
        -- Preview valid typed values immediately; do not rewrite a partial number.
        input:GetPropertyChangedSignal("Text"):Connect(function()
            if draft ~= fieldDraft or not input.Parent or busy or runService:IsRunning() then return end
            local n = tonumber(input.Text)
            if n and n == n and n >= lo and n <= hi and (not integer or n == math.floor(n)) and draft[key] ~= n then
                draft[key] = n
                redrawPreview()
            end
        end)
        input.FocusLost:Connect(function() set(input.Text) end)
    end
    local function toggle(title, key)
        local b
        local function caption() return (if draft[key] then "☑  " else "☐  ") .. title end
        b = button(caption(), function() draft[key] = not draft[key]; b.Text = caption(); redrawPreview() end)
    end
    local function rarityField()
        local fieldDraft = draft
        local offsets = catalog.monsterRarityOffsets
        local effective = label("", 30)
        local buttons = {}
        local function update()
            effective.Text = ("Rarity · Base Lv.%d → Effective Lv.%d"):format(selected.level, selected.level + offsets[fieldDraft.rarity])
            for tier, item in pairs(buttons) do
                item.Text = (if fieldDraft.rarity == tier then "● " else "○ ") .. tier:sub(1,1):upper() .. tier:sub(2)
            end
        end
        local row
        for i, tier in ipairs(catalog.monsterRarityLimits.tiers) do
            if (i-1)%3 == 0 then
                row = Instance.new("Frame")
                order += 1; row.LayoutOrder = order; row.Size = UDim2.new(1,0,0,30)
                row.BackgroundTransparency = 1; row.Parent = content
            end
            local item = line(row, "TextButton", "", 30)
            item.Size = UDim2.new(1/3,-4,1,0); item.Position = UDim2.new(((i-1)%3)/3,0,0,0)
            buttons[tier] = item
            item.Activated:Connect(function()
                if draft ~= fieldDraft or not item.Parent or busy or runService:IsRunning() then return end
                fieldDraft.rarity = tier
                update()
            end)
        end
        update()
    end
    local function cancelDraft()
        if placement then
            local old = placement
            placement = nil -- suppress the finish callback for a discarded draft
            old.Cancel()
        end
        if draft then markers.ClearPreview(draft.spawnId) end
        draft, selected, copying = nil, nil, false
    end
    local function here(record) return tonumber(record.placeId) == game.PlaceId end
    local function refresh(restore)
        local loaded = request("/api/monster-spawns/catalog")
        assert(loaded.monsterRarityLimits and loaded.monsterRarityOffsets, "Update Control Center to M794 and refresh Database")
        catalog = loaded
        if restore then
            local records = {}
            for _, record in ipairs(catalog.records) do if here(record) then table.insert(records, record) end end
            markers.Restore(records)
        end
        setStatus("Database loaded · " .. #catalog.species .. " identities")
    end
    local function choose(row, existing, doCopy)
        if draft then
            switchPage("spawns")
            setStatus("Finish or cancel the current draft first.")
            return
        end
        selected = row; copying = doCopy == true
        local d = catalog.defaults
        draft = if existing then table.clone(existing) else {
            spawnId = "spawn-" .. http:GenerateGUID(false):lower(), placeId = game.PlaceId,
            mapKey = d.mapKey, spawnRadius = d.spawnRadius, maxAlive = d.maxAlive,
            respawnSeconds = d.respawnSeconds, homeRadiusStuds = d.homeRadiusStuds, enabled = d.enabled,
        }
        if copying then
            draft.spawnId = "spawn-" .. http:GenerateGUID(false):lower()
            draft.position, draft.createdAtUtc, draft.updatedAtUtc = nil, nil, nil
        end
        draft.rarity = if existing then (existing.rarity or "origin") else "origin"
        draft.balanceId = row.id; draft.level = row.level; draft.monsterName = if row.nameEn ~= "" then row.nameEn else row.id
        draft.monsterSlug = ""; draft.aggressive = if existing and type(existing.aggressive) == "boolean" then existing.aggressive else row.aggressive
        draft.deathChase = if existing and type(existing.deathChase) == "boolean" then existing.deathChase else row.deathChase
        draft.expectedUpdatedAtUtc = if existing and not copying then existing.updatedAtUtc else nil
        rebindRecord, copyRecord = nil, nil
        redrawPreview()
        if page ~= "spawns" then switchPage("spawns") else renderForm() end
        if copying then beginPlacement() end
    end
    local function levels(species)
        group = species; clear()
        button("< Monsters", function() group = nil; renderList() end)
        label(speciesName(species) .. "  " .. species.nameRu)
        for _, row in ipairs(species.levels) do
            local state = if row.ready then (if row.stub then "STUB" else "READY") else "MODEL PENDING"
            button(("Lv.%d  %s  %s"):format(row.level, row.combatMode or row.type, state), function()
                choose(row, rebindRecord or copyRecord, copyRecord ~= nil)
            end)
        end
    end
    beginPlacement = function()
        local current = draft
        local ok, err = pcall(function()
            guard()
            placement = markers.Place(current, function(point, reason)
                if not placement or draft ~= current then return end
                placement = nil
                if point then
                    draft.position, draft.yawDegrees = point.position, point.yawDegrees
                end
                if not dock.Enabled or runService:IsRunning() then cancelDraft(); return end
                redrawPreview()
                renderForm()
                setStatus(if point then "Position selected. Apply to save to Database." else (reason or "Placement cancelled") .. ". Parameters retained.")
            end, copying)
            renderForm()
            setStatus("Click a world surface. Esc or Cancel stops placement.")
        end)
        if not ok then setStatus(err) end
    end
    renderForm = function()
        clear(); spawnControls()
        button(if copying then "< Cancel copy" else "< Cancel draft", function() cancelDraft(); renderList(); setStatus("Draft cancelled.") end)
        label((if copying then "Copy: " else "") .. draft.monsterName .. "  Lv." .. selected.level .. "  " .. (selected.combatMode or selected.type))
        rarityField()
        if placement then
            button("Cancel placement · Esc", function() placement.Cancel() end)
            label("Click terrain to confirm position. All parameters remain editable.", 38)
        else
            button(if draft.position then "Move spawn zone" else "Place spawn zone", beginPlacement)
        end
        label(if selected.ready then (if selected.stub then "Stub · " .. tostring(selected.effectiveModelSlug) else "Published model and clips ready") else "Planning only · runtime waits for published model and clips", 40)
        local spawnLabel = label("Spawn radius · turquoise ring")
        spawnLabel.TextColor3 = Color3.fromRGB(66, 214, 177)
        numberField("Spawn radius · studs", "spawnRadius", 5, 0, 10000, false)
        numberField("Monsters in zone", "maxAlive", 1, 1, 1000, true)
        toggle("Aggressive", "aggressive")
        label("Pursuit mode · choose one")
        button((if draft.deathChase then "●  " else "○  ") .. "Death Chase", function()
            draft.deathChase = true; redrawPreview(); renderForm()
        end)
        button((if not draft.deathChase then "●  " else "○  ") .. "Home Leash", function()
            draft.deathChase = false; redrawPreview(); renderForm()
        end)
        if draft.deathChase then
            label("No home radius or damage timeout. Territory boundary if authored.", 40)
        else
            local leashLabel = label("Home Leash · amber ring")
            leashLabel.TextColor3 = Color3.fromRGB(255, 180, 65)
            numberField("Home Leash · studs", "homeRadiusStuds", 10, 1, 10000, false)
        end
        numberField("Respawn · sec", "respawnSeconds", 1, 0, 86400, false)
        toggle("Enabled", "enabled")
        if draft.position and not placement then
            label(("Position: %.1f / %.1f / %.1f"):format(draft.position.x,draft.position.y,draft.position.z))
            button("Apply · Save to Database", function()
                run(function()
                    draft.action = "apply"
                    local result = request("/api/monster-spawns/studio-apply", draft)
                    -- HTTP success is authoritative; a marker failure must not lose the saved record.
                    local saved = result.record
                    draft.expectedUpdatedAtUtc = saved.updatedAtUtc
                    markers.Draw(saved, false)
                    cancelDraft(); refresh(false); renderList(); setStatus("Saved · Database updated · Rojo Sync before Play")
                end)
            end)
        end
        if draft.expectedUpdatedAtUtc and not placement then
            button("Delete saved zone", function()
                -- Separate confirm action, never delete just by opening a form.
                clear(); spawnControls(); label("Delete this spawn zone?", 32)
                button("Confirm delete", function() run(function()
                    request("/api/monster-spawns/studio-apply", {action="delete", spawnId=draft.spawnId,
                        placeId=draft.placeId, expectedUpdatedAtUtc=draft.expectedUpdatedAtUtc})
                    markers.Delete(draft.spawnId); visibility:ForgetMonsterMarker(draft.spawnId)
                    cancelDraft(); refresh(false); renderList(); setStatus("Deleted from Database")
                end) end)
                button("Cancel", renderForm)
            end)
        end
    end
    local function renderMonsters()
        if group then levels(group); return end
        clear()
        if not catalog then label("Refresh Database in Spawns to load monsters.", 38); return end
        if rebindRecord or copyRecord then
            label("Legacy spawn: choose its Database monster profile.", 38)
            button("Cancel", function() rebindRecord, copyRecord = nil, nil; switchPage("spawns") end)
        end
        local section, add, finish, update = pickerControls()
        local speciesSection = section("MONSTERS / choose species")
        for _, species in ipairs(catalog.species) do
            add(speciesSection, button(speciesCaption(species), function() levels(species) end),
                speciesName(species), minimumLevel(species), species.key)
        end
        finish(speciesSection); update()
    end
    local function selectSaved(record, doCopy)
        for _, species in ipairs(catalog.species) do
            for _, row in ipairs(species.levels) do
                if row.id == record.balanceId then choose(row, record, doCopy); return end
            end
        end
        -- Legacy records retain their model/binding until explicitly re-authored.
        group = nil
        if doCopy then copyRecord, rebindRecord = record, nil else rebindRecord, copyRecord = record, nil end
        switchPage("monsters")
    end
    local function renderSpawns()
        if draft then renderForm(); return end
        clear(); spawnControls()
        button("Refresh Database / restore markers", function() run(function() guard(); refresh(true); renderList() end) end)
        if not catalog then return end
        local section, add, finish, update = pickerControls()
        local savedSection = section("SAVED ZONES / current Place")
        for _, record in ipairs(catalog.records) do
            if here(record) then
                local rarity = record.rarity or "origin"
                local status = if record.readiness and record.readiness.ready then (if record.stub then "STUB" else "READY") else "PENDING"
                local caption = ("%s  Lv.%s  %s  %s  %s"):format(
                    record.monsterName or "Monster", tostring(record.level or "?"), rarity:sub(1,1):upper() .. rarity:sub(2), status, record.spawnId:sub(-8))
                local item = spawnRow(record, caption, function() selectSaved(record, false) end, function() selectSaved(record, true) end)
                add(savedSection, item, record.monsterName or "Monster", tonumber(record.level), record.spawnId)
            end
        end
        finish(savedSection); update()
    end
    renderList = function()
        updateTabs()
        if page == "monsters" then renderMonsters() else renderSpawns() end
    end
    switchPage = function(nextPage)
        if page == nextPage then return end
        if placement then
            local old = placement
            placement = nil -- cancel the gesture, not the draft, before leaving Spawns
            old.Cancel()
            redrawPreview()
            setStatus("Placement paused. Draft retained in Spawns.")
        end
        pagePreferences[page] = {searchText, sortKey, descending}
        page = nextPage
        local preferences = pagePreferences[page] or {"", "name", false}
        searchText, sortKey, descending = preferences[1], preferences[2], preferences[3]
        renderList()
    end
    for key, item in pairs(tabButtons) do
        item.Activated:Connect(function() if not busy then switchPage(key) end end)
    end
    local visibilityListener = visibility:OnMonsterVisibilityChanged(refreshMonsterControls)
    local function open()
        if runService:IsRunning() then setStatus("Stop Play before editing spawn zones"); return end
        run(function()
            cancelDraft(); group, rebindRecord, copyRecord = nil, nil, nil
            refresh(true); renderList()
        end)
    end
    toolbarButton.Click:Connect(function() dock.Enabled = not dock.Enabled end)
    dock:GetPropertyChangedSignal("Enabled"):Connect(function()
        toolbarButton:SetActive(dock.Enabled)
        if dock.Enabled then open() elseif not busy then cancelDraft() end
    end)
    runService:GetPropertyChangedSignal("RunState"):Connect(function()
        if runService:IsRunning() and not busy then cancelDraft(); renderList() end
    end)
    plugin.Unloading:Connect(function()
        visibilityListener:Disconnect()
        cancelDraft()
    end)
    renderList()
    if dock.Enabled then task.defer(open) end
    return function(id)
        visibility:ForgetMonsterMarker(id)
        if catalog then
            for i = #catalog.records, 1, -1 do
                if catalog.records[i].spawnId == id then table.remove(catalog.records, i) end
            end
        end
        if busy then return end -- in-flight edits still carry the revision guard
        if draft and draft.spawnId == id then cancelDraft() end
        if not draft and dock.Enabled then renderList() end
        setStatus("Zone deleted from Database and Studio")
    end
end
return table.freeze(Authoring)
