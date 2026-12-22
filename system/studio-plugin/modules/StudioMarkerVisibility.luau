-- Studio-only presentation toggle. No movement of markers, no metadata edits.
-- Visibility is re-applied from authored marker defaults after Studio restart.
local Visibility = {}
Visibility.__index = Visibility

local SETTING_KEY = "Game1AuthoringMarkersVisible_v1"
local NPC_SETTING_KEY = "Game1NpcSpawnMarkersVisible_v1"
local MONSTER_SETTING_KEY = "Game1MonsterSpawnMarkersVisible_v1"
local MARKER_TAGS = {"Game1MonsterSpawnMarker", "Game1NpcSpawnMarker", "Game1LocationMarker"}

local function isMarker(instance: Instance): boolean
    if not instance:IsA("Model") then return false end
    for _, name in ipairs(MARKER_TAGS) do
        if instance:GetAttribute(name) == true then return true end
    end
    return false
end

function Visibility.new(plugin: Plugin, toolbar: PluginToolbar, workspace: Workspace)
    local self = setmetatable({
        plugin = plugin, workspace = workspace, connections = {},
        original = setmetatable({}, {__mode = "k"}),
        destroyed = false,
        visible = true,
        npcVisible = true,
        monsterVisible = true,
        monsterMarkers = setmetatable({}, {__mode = "k"}),
        monsterById = setmetatable({}, {__mode = "v"}),
        monsterOverrides = {},
        selectedMonsters = {},
        monsterChanged = Instance.new("BindableEvent"),
    }, Visibility)
    local ok, saved = pcall(function() return plugin:GetSetting(SETTING_KEY) end)
    if ok and type(saved) == "boolean" then self.visible = saved end
    self.npcVisible = self.visible
    self.monsterVisible = self.visible
    local monsterOk, savedMonsters = pcall(function() return plugin:GetSetting(MONSTER_SETTING_KEY) end)
    if monsterOk and type(savedMonsters) == "boolean" then self.monsterVisible = savedMonsters end
    local npcOk, savedNpc = pcall(function() return plugin:GetSetting(NPC_SETTING_KEY) end)
    if npcOk and type(savedNpc) == "boolean" then self.npcVisible = savedNpc end
    self.button = toolbar:CreateButton("Game1AuthoringMarkers", "Show / hide ALL Game1 authoring markers", "", "Markers")
    self.button.ClickableWhenViewportHidden = true
    table.insert(self.connections, self.button.Click:Connect(function()
        self:SetVisible(not (self.visible and self.npcVisible and self:GetMonsterVisibilityMode() == "On"))
    end))
    self.npcButton = toolbar:CreateButton("Game1NpcSpawnMarkers", "Show / hide only NPC spawn markers", "", "NPC Spawns")
    self.npcButton.ClickableWhenViewportHidden = true
    table.insert(self.connections, self.npcButton.Click:Connect(function()
        self:SetNpcVisible(not self.npcVisible)
    end))
    self:_updateButtons()
    table.insert(self.connections, plugin.Unloading:Connect(function()
        -- Undo temporary visual overrides before unloading, without replacing
        -- the user's saved show/hide preference for the next Studio session.
        self:Destroy()
    end))
    table.insert(self.connections, workspace.DescendantAdded:Connect(function(instance)
        -- Works for newly restored/reparented markers and parts created in them,
        -- including restoring overrides when a marker re-enters Workspace while visible.
        task.defer(function()
            if not self.destroyed and instance.Parent then self:_apply(instance) end
        end)
    end))
    local count = self:_apply(workspace)
    print(("[game1][studio-markers] toolbar ready · %s · %d marker(s)")
        :format(if self.visible then "shown" else "hidden", count))
    return self
end

-- Markers are created by StudioActorSpawnCommands and LocationCommands.
-- Their visual defaults are LocalTransparencyModifier=0 and Enabled/Visible=true.
-- That fallback is essential: an older plugin instance could save a hidden
-- marker, then forget its in-memory `original` snapshot on Studio restart.
local function visualProperty(instance: Instance): (string?, any, any)
    if instance:IsA("BasePart") then
        return "LocalTransparencyModifier", 1, 0
    elseif instance:IsA("BillboardGui") or instance:IsA("SurfaceGui") then
        return "Enabled", false, true
    elseif instance:IsA("Highlight") then
        return "Enabled", false, true
    elseif instance:IsA("SelectionBox") or instance:IsA("SphereHandleAdornment") or instance:IsA("BoxHandleAdornment") or instance:IsA("CylinderHandleAdornment") then
        return "Visible", false, true
    end
    return nil, nil, nil
end

function Visibility:_updateButtons()
    self.button:SetActive(self.visible and self.npcVisible and self:GetMonsterVisibilityMode() == "On")
    self.npcButton:SetActive(self.npcVisible)
end

function Visibility:_setItem(instance: Instance, marker: Instance)
    local property, hiddenValue, defaultVisible = visualProperty(instance)
    if not property then return end
    local shown = if marker:GetAttribute("Game1NpcSpawnMarker") == true
        then self.npcVisible else self.visible
    if marker:GetAttribute("Game1MonsterSpawnMarker") == true then
        shown = marker:GetAttribute("SpawnState") == "preview" or self:IsMonsterMarkerVisible(marker:GetAttribute("SpawnId"))
    end
    if not shown then
        if self.original[instance] == nil then
            local ok, old = pcall(function() return (instance :: any)[property] end)
            if ok then
                -- Hidden property values cannot be trusted as an original on
                -- startup; normalize them to authored marker defaults.
                self.original[instance] = {
                    property = property,
                    value = if old == hiddenValue then defaultVisible else old,
                }
            end
        end
        pcall(function() (instance :: any)[property] = hiddenValue end)
    else
        local record = self.original[instance]
        local value = if record then record.value else defaultVisible
        pcall(function() (instance :: any)[property] = value end)
        self.original[instance] = nil
    end
end

function Visibility:_rememberMonster(marker: Instance)
    if marker:GetAttribute("Game1MonsterSpawnMarker") ~= true then return end
    self.monsterMarkers[marker] = true
    local id = marker:GetAttribute("SpawnId")
    if type(id) == "string" and id ~= "" then self.monsterById[id] = marker end
end

function Visibility:_apply(instance: Instance): number
    local marker: Instance? = instance
    while marker and marker ~= self.workspace and not isMarker(marker) do
        marker = marker.Parent
    end
    if marker ~= nil and isMarker(marker) then
        self:_rememberMonster(marker)
        self:_setItem(instance, marker)
        for _, child in ipairs(instance:GetDescendants()) do self:_setItem(child, marker) end
        return 1
    elseif instance == self.workspace then
        local count = 0
        for _, child in ipairs(self.workspace:GetDescendants()) do
            if isMarker(child) then
                count += 1
                self:_rememberMonster(child)
                self:_setItem(child, child)
                for _, descendant in ipairs(child:GetDescendants()) do self:_setItem(descendant, child) end
            end
        end
        return count
    end
    return 0
end

function Visibility:SetVisible(value: boolean)
    if self.destroyed then return end
    self.visible = value
    self.npcVisible = value
    self.monsterVisible = value
    table.clear(self.monsterOverrides)
    self:_updateButtons()
    pcall(function() self.plugin:SetSetting(MONSTER_SETTING_KEY, value) end)
    self.monsterChanged:Fire()
    pcall(function() self.plugin:SetSetting(SETTING_KEY, value) end)
    pcall(function() self.plugin:SetSetting(NPC_SETTING_KEY, value) end)
    local count = self:_apply(self.workspace)
    print(("[game1][studio-markers] %s · %d marker(s)")
        :format(if value then "shown" else "hidden", count))
    if count == 0 then
        warn("[game1][studio-markers] no authored marker models in Workspace; "
            .. "check Workspace.system.Game1Authoring or use Restore markers in Asset Manager "
            .. "(Monster/NPC Population and Locations). In Play, the complete Game1Authoring folder is removed by runtime.")
    end
end

function Visibility:SetNpcVisible(value: boolean)
    if self.destroyed then return end
    self.npcVisible = value
    self:_updateButtons()
    pcall(function() self.plugin:SetSetting(NPC_SETTING_KEY, value) end)
    local count = self:_apply(self.workspace)
    print(("[game1][studio-markers] NPC %s · %d total authoring markers")
        :format(if value then "shown" else "hidden", count))
end

function Visibility:GetMonsterVisibilityMode(): string
    return if next(self.monsterOverrides) then "Mixed" elseif self.monsterVisible then "On" else "Off"
end

function Visibility:IsMonsterMarkerVisible(id: any): boolean
    if type(id) ~= "string" or id == "" then return self.monsterVisible end
    local override = self.monsterOverrides[id]
    if override ~= nil then return override end
    local marker = self.monsterById[id]
    return self.monsterVisible or (marker ~= nil and self.selectedMonsters[marker] == true)
end

function Visibility:SetMonsterMarkerVisible(id: string, value: boolean)
    if self.destroyed or type(id) ~= "string" or id == "" then return end
    local marker = self.monsterById[id]
    local selected = marker ~= nil and self.selectedMonsters[marker] == true
    if value == self.monsterVisible and not (selected and not value) then
        self.monsterOverrides[id] = nil
    else
        self.monsterOverrides[id] = value
    end
    self:_updateButtons()
    if marker and marker:IsDescendantOf(self.workspace) then self:_apply(marker) end
    self.monsterChanged:Fire(id)
end

function Visibility:ForgetMonsterMarker(id: string)
    if self.monsterOverrides[id] ~= nil then
        self.monsterOverrides[id] = nil
        self:_updateButtons()
        self.monsterChanged:Fire(id)
    end
end

function Visibility:OnMonsterVisibilityChanged(callback)
    return self.monsterChanged.Event:Connect(callback)
end

function Visibility:SetMonsterVisible(value: boolean)
    if self.destroyed or (self.monsterVisible == value and next(self.monsterOverrides) == nil) then return end
    self.monsterVisible = value
    table.clear(self.monsterOverrides)
    self:_updateButtons()
    pcall(function() self.plugin:SetSetting(MONSTER_SETTING_KEY, value) end)
    -- Only touch indexed monster markers, not all descendants of the map.
    for marker in pairs(self.monsterMarkers) do
        if marker:IsDescendantOf(self.workspace) then self:_apply(marker) end
    end
    self.monsterChanged:Fire()
end

function Visibility:BindMonsterSelection(selection: Selection)
    local queued = false
    local function update()
        if self.destroyed then return end
        local selected = {}
        for _, instance in ipairs(selection:Get()) do
            local marker: Instance? = instance
            while marker and marker ~= self.workspace and not isMarker(marker) do
                marker = marker.Parent
            end
            if marker and marker:GetAttribute("Game1MonsterSpawnMarker") == true and marker:IsDescendantOf(self.workspace) then
                selected[marker] = true
            end
        end
        local previous = self.selectedMonsters
        self.selectedMonsters = selected
        if self.monsterVisible then return end
        local changed = false
        for marker in pairs(previous) do
            if not selected[marker] and marker:IsDescendantOf(self.workspace) then self:_apply(marker); changed = true end
        end
        for marker in pairs(selected) do
            if not previous[marker] then self:_apply(marker); changed = true end
        end
        if changed then self.monsterChanged:Fire() end
    end
    table.insert(self.connections, selection.SelectionChanged:Connect(function()
        if queued then return end
        queued = true
        -- Restore can select a burst of markers; apply only the final selection.
        task.defer(function() queued = false; update() end)
    end))
    update()
end

function Visibility:Destroy()
    if self.destroyed then return end
    self.destroyed = true
    -- Do not persist 'shown' to plugin settings: the preference survives reload,
    -- but editor-owned marker properties must not remain hidden after unloading.
    self.visible = true
    self.npcVisible = true
    self.monsterVisible = true
    table.clear(self.monsterOverrides)
    pcall(function() self:_apply(self.workspace) end)
    for _, connection in ipairs(self.connections) do connection:Disconnect() end
    table.clear(self.connections)
    self.monsterChanged:Destroy()
end

return table.freeze(Visibility)
