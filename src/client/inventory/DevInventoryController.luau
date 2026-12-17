-- Desktop dev inventory. Only confirmed server equipment requests cross the
-- network; dragging, binding and the entire view stay local to the session.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Input = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Actions = game:GetService("ContextActionService")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local inventoryFolder = Shared:WaitForChild("inventory", 10)
local Config = require(assert(inventoryFolder and inventoryFolder:WaitForChild("DevInventoryConfig", 10),
    "missing Game1Shared.inventory.DevInventoryConfig; stop Play and check Rojo Sync"))
local SelectionConfig = require(Shared:WaitForChild("weapon"):WaitForChild("WeaponSelectionConfig"))
local Access = require(Shared:WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
local Bindings = require(assert(script.Parent:WaitForChild("HotbarBindings", 10), "missing HotbarBindings; check Rojo Sync"))
local View = require(assert(script.Parent:WaitForChild("DevInventoryView", 10), "missing DevInventoryView; check Rojo Sync"))
local Controller = {}
local ACTION = "Game1DevInventoryHotbar"
local BLOCK = "Game1InventoryInputBlocked"
local KEYS = {Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four,
    Enum.KeyCode.Five, Enum.KeyCode.Six, Enum.KeyCode.Seven, Enum.KeyCode.Eight, Enum.KeyCode.Nine, Enum.KeyCode.Zero}
local keySlots = {}
for i, key in ipairs(KEYS) do keySlots[key] = i end

function Controller.Attach(wallet, plate, coin)
    -- This is a desktop surface, even on a touch-capable PC with a keyboard.
    if Input.TouchEnabled and not Input.KeyboardEnabled then return end
    if not coin:IsA("Frame") then
        wallet:SetAttribute("DevInventoryState", "invalid_coin")
        warn("[game1][dev-inventory] wallet coin is not a Frame")
        return
    end
    local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 15)
    local get = remotes and remotes:WaitForChild("GetItemInventory", 12)
    if not get or not get:IsA("RemoteFunction") then
        wallet:SetAttribute("DevInventoryState", "remotes_unavailable")
        warn("[game1][dev-inventory] session remotes unavailable; check server Rojo Sync")
        return
    end
    local use, initialSnapshot
    if Config.Enabled and SelectionConfig.Enabled and Access.ClientAllowed() then
        local debugGet = remotes:WaitForChild("GetDevInventory", 3)
        local debugUse = remotes:FindFirstChild("UseDevInventoryItem")
        if debugGet and debugGet:IsA("RemoteFunction") and debugUse and debugUse:IsA("RemoteFunction") then
            local granted, debugSnapshot = pcall(debugGet.InvokeServer,debugGet)
            if granted and type(debugSnapshot) == "table" and debugSnapshot.enabled and type(debugSnapshot.items) == "table" then
                get,use,initialSnapshot = debugGet,debugUse,debugSnapshot
            end
        end
    end
    local ok, snapshot = true, initialSnapshot
    if not snapshot then ok, snapshot = pcall(get.InvokeServer,get) end
    if not ok or type(snapshot) ~= "table" or snapshot.enabled ~= true or type(snapshot.items) ~= "table" then
        wallet:SetAttribute("DevInventoryState", "snapshot_unavailable")
        warn("[game1][dev-inventory] inventory snapshot unavailable: " .. (ok and "invalid or denied" or tostring(snapshot)))
        return
    end
    if not wallet.Parent or wallet.Parent:FindFirstChild("Game1DevInventory") then return end
    local player = Players.LocalPlayer
    local playerGui = wallet.Parent
    local bindings = Bindings.Create(Config)
    local equipmentRows = {}
    for _, row in ipairs(snapshot.items) do if row.weaponType then table.insert(equipmentRows, row) end end
    bindings.SetItems(snapshot.items)
    local view = View.Create(wallet, plate, Config, use ~= nil)
    local open, available, busy = false, false, false
    local watched, drag = nil, nil
    local characterConnections, connections = {}, {}
    local disposed = false
    view.RenderKeys(if type(snapshot.keys) == "table" then snapshot.keys else {})
    local lastRequest = -math.huge
    local pending, scheduled = nil, false
    local requestGeneration = 0
    local cooldown = SelectionConfig.HotbarCooldownSeconds

    local function cancelPending()
        pending = nil
        requestGeneration = requestGeneration + 1
    end

    local function connect(signal, callback)
        local connection = signal:Connect(callback)
        table.insert(connections, connection)
    end
    local function clearDrag()
        drag = nil
        view.EndDrag()
    end
    local function setOpen(value)
        open = value and available
        clearDrag()
        view.SetOpen(open)
        playerGui:SetAttribute(BLOCK, open and true or nil)
        if open then
            local character = watched
            task.spawn(function()
                local okKeys, latest = pcall(get.InvokeServer,get)
                if not disposed and open and watched == character and okKeys and type(latest) == "table"
                    and latest.enabled and type(latest.keys) == "table" then
                    view.RenderKeys(latest.keys)
                end
            end)
        end
    end
    local function render()
        view.Render(bindings, watched and watched:GetAttribute("EquippedWeaponSlug"))
        view.RenderStats(watched)
    end
    local materialVersion = 0
    local function applyMaterials(rows)
        local all = table.clone(equipmentRows)
        for _, row in ipairs(rows) do table.insert(all, row) end
        bindings.SetItems(all)
        render()
    end
    local changed = remotes:FindFirstChild("ItemInventoryChanged")
    if changed and changed:IsA("RemoteEvent") then
        connect(changed.OnClientEvent, function(payload)
            if type(payload) == "table" and type(payload.materials) == "table" then
                materialVersion = materialVersion + 1
                applyMaterials(payload.materials)
            end
        end)
        -- Catch grants arriving between initial RPC and event subscription.
        local version = materialVersion
        task.spawn(function()
            local success, latest = pcall(function() return get:InvokeServer() end)
            if not disposed and version == materialVersion and success and type(latest) == "table"
                and latest.enabled and type(latest.items) == "table" then
                bindings.SetItems(latest.items)
                if type(latest.keys) == "table" then view.RenderKeys(latest.keys) end
                render()
            end
        end)
    end
    local function canUse()
        return available and not disposed and not GuiService.MenuIsOpen and Input:GetFocusedTextBox() == nil
            and player.Character == watched and watched ~= nil and watched:GetAttribute("LifeState") == "Alive"
    end
    local function refresh()
        local reason = "ready"
        if disposed or not wallet.Enabled or not watched or player.Character ~= watched
            or watched:GetAttribute("LifeState") ~= "Alive" then
            reason = "waiting_character"
        elseif player:GetAttribute("Game1GameplayTestActive") == true then
            reason = "gameplay_test"
        elseif playerGui:GetAttribute("Game1CharacterSceneInputBlocked") == true then
            reason = "character_scene"
        elseif playerGui:GetAttribute("Game1SettingsInputBlocked") == true then
            reason = "settings"
        elseif GuiService.MenuIsOpen then
            reason = "roblox_menu"
        end
        available = reason == "ready"
        wallet:SetAttribute("DevInventoryState", reason)
        if not available then cancelPending(); setOpen(false) end
        view.SetAvailable(available)
        render()
    end
    -- At most one in-flight request and one latest pending intent. Audio is
    -- a separate observer of the committed equipment state, never an input lock.
    local function flushEquip()
        if not use or busy or not pending then return end
        if not canUse() or pending.character ~= watched or watched:GetAttribute("AttackEndsAt") ~= nil then
            cancelPending()
            return
        end
        local remaining = cooldown - (os.clock() - lastRequest)
        if remaining > 0 then
            if not scheduled then
                scheduled = true
                task.delay(remaining, function()
                    scheduled = false
                    flushEquip()
                end)
            end
            return
        end
        local request = pending
        pending = nil
        local itemSlot = request.slot
        lastRequest = os.clock()
        busy = true
        task.spawn(function()
            -- The server validates the slot; client slugs/weapon types are never sent.
            local invoked, result = pcall(function() return use:InvokeServer(itemSlot) end)
            busy = false
            if not disposed and (not invoked or type(result) ~= "table") then
                warn("[game1][dev-inventory] equip request failed")
            elseif invoked and type(result) == "table" and not pending and request.retry
                and request.generation == requestGeneration and type(result.retryAfter) == "number"
                and result.retryAfter > 0 and result.retryAfter <= cooldown then
                -- Network jitter can make the server's interval shorter than
                -- the client's. Retry once, unless a newer intent superseded it.
                request.retry = false
                pending = request
                lastRequest = math.max(lastRequest, os.clock() + result.retryAfter - cooldown)
            end
            -- Never predict equipment; the replicated EquippedWeaponSlug owns highlighting.
            flushEquip()
        end)
    end
    local function equip(index)
        if not canUse() or watched:GetAttribute("AttackEndsAt") ~= nil then return end
        local itemSlot = bindings.Bound(index)
        local item = itemSlot and bindings.Item(itemSlot)
        if not item then return end
        pending = {slot = itemSlot, character = watched, generation = requestGeneration, retry = true}
        flushEquip()
    end
    -- InputObject.Position and GuiBase2d.AbsolutePosition share the CoreUI
    -- safe-inset coordinates, unlike GetMouseLocation (raw viewport pixels).
    local function pointerPosition(input)
        return Vector2.new(input.Position.X, input.Position.Y)
    end
    local function beginDrag(kind, index, input)
        if not canUse() or input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        if kind == "inventory" and not open then return end
        local itemSlot = kind == "inventory" and index or bindings.Bound(index)
        local item = if kind == "inventory" then view.InventoryItem(bindings, index)
            else itemSlot and bindings.Item(itemSlot)
        if not item or not item.weaponType then return end
        drag = {kind = kind, index = index, slot = itemSlot, item = item,
            origin = pointerPosition(input), moving = false}
    end
    connect(view.Toggle.Activated, function() if canUse() then setOpen(not open) end end)
    connect(view.Close.Activated, function() setOpen(false) end)
    connect(coin.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 and canUse() then
            setOpen(not open)
        end
    end)
    for i, button in ipairs(view.Inventory) do
        connect(button.InputBegan, function(input) beginDrag("inventory", i, input) end)
    end
    for i, button in ipairs(view.Hotbar) do
        connect(button.InputBegan, function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton2 and open and canUse() then
                bindings.Clear(i); render()
            else
                beginDrag("hotbar", i, input)
            end
        end)
    end
    connect(Input.InputChanged, function(input)
        if not drag or input.UserInputType ~= Enum.UserInputType.MouseMovement then return end
        if not canUse() then clearDrag(); return end
        local position = pointerPosition(input)
        if not drag.moving and (position - drag.origin).Magnitude >= 4 then
            drag.moving = true
            if open then
                local source = drag.kind == "inventory" and view.Inventory[drag.index] or view.Hotbar[drag.index]
                view.Drag(drag.item, position, source)
            end
        elseif drag.moving and open then
            view.MoveGhost(position)
        end
    end)
    connect(Input.InputEnded, function(input)
        if not drag or input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        local state = drag
        local position = pointerPosition(input)
        local moving = state.moving or (position - state.origin).Magnitude >= 4
        clearDrag()
        if not canUse() then return end
        local target = view.HotbarAt(position)
        if moving and open and target then
            if state.kind == "inventory" then bindings.Assign(target, state.slot)
            else bindings.Move(state.index, target) end
            render()
        elseif not moving and state.kind == "hotbar" and target == state.index then
            equip(target)
        end
    end)
    connect(Input.WindowFocusReleased, function() clearDrag(); cancelPending() end)
    -- Explicit key routing, no mobile touch buttons. Sink empty slots too, so
    -- the native Roblox tool hotkeys cannot compete with the custom hotbar.
    if use then Actions:BindActionAtPriority(ACTION, function(_, state, input)
        if not canUse() then return Enum.ContextActionResult.Pass end
        local index = keySlots[input.KeyCode]
        if not index then return Enum.ContextActionResult.Pass end
        if state == Enum.UserInputState.Begin then equip(index) end
        return Enum.ContextActionResult.Sink
    end, false, Enum.ContextActionPriority.High.Value + 1, table.unpack(KEYS)) end

    local function bindCharacter(character)
        for _, connection in ipairs(characterConnections) do connection:Disconnect() end
        table.clear(characterConnections)
        cancelPending()
        setOpen(false)
        watched = character
        if character then
            table.insert(characterConnections, character:GetAttributeChangedSignal("LifeState"):Connect(refresh))
            table.insert(characterConnections, character:GetAttributeChangedSignal("EquippedWeaponSlug"):Connect(render))
            for _, attribute in ipairs(view.StatAttributes) do
                table.insert(characterConnections,character:GetAttributeChangedSignal(attribute):Connect(function()
                    view.RenderStats(character)
                end))
            end
        end
        refresh()
    end
    connect(player.CharacterAdded, bindCharacter)
    connect(player.CharacterRemoving, function(character) if watched == character then bindCharacter(nil) end end)
    connect(wallet:GetPropertyChangedSignal("Enabled"), refresh)
    connect(player:GetAttributeChangedSignal("Game1GameplayTestActive"), refresh)
    connect(playerGui:GetAttributeChangedSignal("Game1CharacterSceneInputBlocked"), refresh)
    connect(playerGui:GetAttributeChangedSignal("Game1SettingsInputBlocked"), refresh)
    connect(GuiService:GetPropertyChangedSignal("MenuIsOpen"), refresh)
    connect(wallet.Destroying, function()
        disposed = true
        cancelPending()
        playerGui:SetAttribute(BLOCK, nil)
        if use then Actions:UnbindAction(ACTION) end
        for _, connection in ipairs(connections) do connection:Disconnect() end
        for _, connection in ipairs(characterConnections) do connection:Disconnect() end
        view.Gui:Destroy()
    end)
    bindCharacter(player.Character)
end
return table.freeze(Controller)
