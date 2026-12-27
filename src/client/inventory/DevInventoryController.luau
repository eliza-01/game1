-- Input routing for inventory and shortcuts. Ownership and use stay server-authoritative.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Input = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local InputMode = require(script.Parent.Parent:WaitForChild("UiInputMode"))
local Actions = game:GetService("ContextActionService")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local inventoryFolder = Shared:WaitForChild("inventory", 10)
local Config = require(assert(inventoryFolder and inventoryFolder:WaitForChild("DevInventoryConfig", 10),
    "missing Game1Shared.inventory.DevInventoryConfig; stop Play and check Rojo Sync"))
local SelectionConfig = require(Shared:WaitForChild("weapon"):WaitForChild("WeaponSelectionConfig"))
local Access = require(Shared:WaitForChild("dev"):WaitForChild("PublishedDebugAccess"))
local Bindings = require(assert(script.Parent:WaitForChild("HotbarBindings", 10), "missing HotbarBindings; check Rojo Sync"))
local View = require(assert(script.Parent:WaitForChild("DevInventoryView", 10), "missing DevInventoryView; check Rojo Sync"))
local CharacterAnimations = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("animation"):WaitForChild("CharacterAnimationController"))
local SkillClient = require(script.Parent:WaitForChild("SkillClient"))
local MobileLayout = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileLayout"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Controller = {}
local ACTION = "Game1DevInventoryHotbar"
-- Only the transient full-screen navigation chooser suspends the world.
-- Inventory, skills, emotes and the upgrade card consume pointer input locally.
local BLOCK = "Game1InventoryInputBlocked"
local DOUBLE_CLICK_SECONDS = 0.28
local DOUBLE_CLICK_RADIUS = 12
local KEYS = {Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four,
    Enum.KeyCode.Five, Enum.KeyCode.Six, Enum.KeyCode.Seven, Enum.KeyCode.Eight, Enum.KeyCode.Nine, Enum.KeyCode.Zero}
local keySlots = {}
for i, key in ipairs(KEYS) do keySlots[key] = i end

function Controller.Attach(wallet, plate)
    local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 15)
    local get = remotes and remotes:WaitForChild("GetItemInventory", 12)
    if not get or not get:IsA("RemoteFunction") then
        wallet:SetAttribute("DevInventoryState", "remotes_unavailable")
        warn("[game1][dev-inventory] session remotes unavailable; check server Rojo Sync")
        return
    end
    local mode = get:GetAttribute("InventoryMode")
    local persistent = mode == "studio_owned"
    local sessionOwned = mode == "session_owned"
    local owned = persistent or sessionOwned
    local consume = not persistent and remotes:FindFirstChild("ConsumeInventoryItem")
    if not consume or not consume:IsA("RemoteFunction") then consume = nil end
    local upgrade = sessionOwned and remotes:FindFirstChild("UpgradeOwnedWeapon")
    if not upgrade or not upgrade:IsA("RemoteFunction") then upgrade=nil end
    local use, initialSnapshot
    if owned then
        local item = remotes:WaitForChild("UseOwnedInventoryItem", 5)
        if item and item:IsA("RemoteFunction") then use = item end
    elseif Config.Enabled and SelectionConfig.Enabled and Access.ClientAllowed() then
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
    local initialCharacter = player.Character
    local playerGui = wallet.Parent
    local bindings = Bindings.Create(Config,MobileLayout.ActionShortcutSlots)
    local equipmentRows = {}
    for _, row in ipairs(snapshot.items) do if row.weaponType then table.insert(equipmentRows, row) end end
    bindings.SetItems(snapshot.items)
    -- Abilities and emotes need neither an item-use remote nor a debug loadout.
    local shortcutsEnabled = true
    local keyLabels = {}
    if shortcutsEnabled then
        -- Display the same physical bindings used below, including non-QWERTY keyboards.
        for i, key in ipairs(KEYS) do
            local name = Input:GetStringForKeyCode(key)
            keyLabels[i] = if name ~= "" then name else string.char(key.Value)
        end
    end
    local touchLayout = InputMode.IsTouchLayout()
    local view = View.Create(wallet, plate, Config, shortcutsEnabled, owned, sessionOwned, keyLabels, touchLayout)
    local inventoryRevision = snapshot.revision
    local selected, selectedSlot, selectedSource, consumeBusy
    local open, available, busy = false, false, false
    local openSurface
    local menuOpen=false
    local watched, drag, inspectionClick = nil, nil, nil
    local characterConnections, connections = {}, {}
    local disposed = false
    local skillClient
    local function skillRows(state)
        local folder = Shared:FindFirstChild("skills")
        local module = folder and folder:FindFirstChild("SkillCatalog")
        local ok, catalog = false, nil
        if module and module:IsA("ModuleScript") then ok,catalog=pcall(require,module) end
        local allowed = {}
        for _,id in ipairs(state.skills or {}) do allowed[id]=true end
        local rows = {}
        if state.ready and ok and type(catalog)=="table" and type(catalog.skills)=="table" then
            for _,skill in ipairs(catalog.skills) do
                if type(skill)=="table" and allowed[skill.id] and type(skill.name)=="table" then
                    table.insert(rows,{slug=skill.id,skillId=skill.id,iconKey=skill.iconKey,
                        name=skill.name[Language.Current()] or skill.name["en-us"] or skill.id,cooldownMs=skill.cooldownMs})
                end
            end
        end
        view.RenderSkills(rows,state.ready and ok and type(catalog)=="table" and type(catalog.skills)=="table")
        view.SetSkillState(state)
    end
    skillClient = SkillClient.Create(remotes,skillRows)
    view.RenderKeys(if type(snapshot.keys) == "table" then snapshot.keys else {})
    local lastRequest = -math.huge
    local pending, scheduled = nil, false
    local requestGeneration = 0
    local cooldown = SelectionConfig.HotbarCooldownSeconds

    local function cancelPending()
        pending = nil
        requestGeneration = requestGeneration + 1
    end

    local render
    local function connect(signal, callback)
        local connection = signal:Connect(callback)
        table.insert(connections, connection)
    end
    connect(Language.Changed,function()
        skillRows(skillClient.State())
        if render then render() end
    end)
    local function clearDrag()
        drag = nil
        view.EndDrag()
    end
    local function cancelGesture()
        inspectionClick=nil
        clearDrag()
        view.ClearLeftSkillHint()
    end
    local viewGeneration, materialVersion = 0, 0
    local upgradeModal, upgradeScrollId, upgradeModalToken, upgradePresentation, upgradeGui
    local function closeUpgrade()
        if upgradeModal then upgradeModal.Hide() end
        if upgradeModalToken and not upgradeModalToken.sent then consumeBusy=false end
        upgradeScrollId=nil;upgradeModalToken=nil
        if upgradeGui then upgradeGui.Enabled=false end
        playerGui:SetAttribute(BLOCK,menuOpen and true or nil)
    end
    local function setOpen(value,surface)
        menuOpen=false
        view.SetMenuOpen(false)
        open = value and available
        local nextSurface=if open then surface or "inventory" else nil
        local changedSurface=nextSurface~=openSurface
        openSurface=nextSurface
        cancelGesture()
        view.SetOpen(open,openSurface)
        if not open or changedSurface then
            selected, selectedSlot, selectedSource = nil, nil, nil
            view.RenderPopup(nil, nil, false)
            view.SetActionStatus(nil)
        end
        playerGui:SetAttribute(BLOCK,nil)
        if render then render() end
        viewGeneration = viewGeneration + 1
        if openSurface=="inventory" then
            local character, generation, version = watched, viewGeneration, materialVersion
            task.spawn(function()
                local fetched, latest = pcall(get.InvokeServer,get)
                if disposed or not open or watched ~= character or generation ~= viewGeneration then return end
                local valid = fetched and type(latest) == "table" and latest.enabled
                if version == materialVersion and valid and type(latest.items) == "table" and (not owned or latest.ready) then
                    bindings.SetItems(latest.items)
                    inventoryRevision = latest.revision
                    if owned then view.SetOwnedStatus("ready") end
                    render()
                elseif owned and version == materialVersion then
                    -- A throttled refresh is not proof the previously confirmed inventory vanished.
                    view.SetOwnedStatus(if valid then latest.reason else "economy_unavailable")
                end
                if valid and type(latest.keys) == "table" then view.RenderKeys(latest.keys) end
            end)
        end
    end
    local equipmentKey = if owned then "EquippedItemInstanceId" else "EquippedWeaponSlug"
    local function equipped()
        local key = watched and watched:GetAttribute(equipmentKey)
        return if key == "" then nil else key
    end
    local function equippedArmor() return watched and watched:GetAttribute("EquippedArmorInstanceId") end
    local function equippedRow(row) return if row and row.kind=="armor" then equippedArmor() else equipped() end
    local identity = Bindings.Identity
    local function actionFor(row)
        if not row then return nil end
        if row.skillId then return "skill" end
        if row.socialSlot then return "social" end
        if use then
            local equipment = if owned then row.instanceId and row.equippable else row.weaponType
            if equipment then return if identity(row)==equippedRow(row) then "unequip" else "equip" end
        end
        return if (upgrade and row.upgradeScrollGrade) or (consume and row.consumable) then "use" else nil
    end
    render = function()
        local layout = watched and watched:GetAttribute("EquippedWeaponHands")
        view.Render(bindings, equipped(), layout, equippedArmor())
        view.RenderStats(watched)
        local row = selected and bindings.Find(selected,selectedSlot)
        if not row then selected,selectedSlot,selectedSource=nil,nil,nil end
        view.RenderPopup(row, actionFor(row), consumeBusy or busy, selectedSource)
        if upgradeModal and upgradeScrollId then
            local candidates, count = {},0
            local equippedId=equipped()
            for i=1,Config.InventorySlots do
                local item=bindings.Item(i)
                if item then
                    if item.itemId==upgradeScrollId then count+=item.quantity end
                    if item.upgradeScrollId==upgradeScrollId and item.instanceId then
                        if item.instanceId==equippedId then table.insert(candidates,1,item)
                        else table.insert(candidates,item) end
                    end
                end
            end
            upgradeModal.Update(candidates,count,equippedId)
        end
    end
    if owned then view.SetOwnedStatus(if snapshot.ready then "ready" else snapshot.reason) end
    local function applyMaterials(rows)
        local all = table.clone(equipmentRows)
        for _, row in ipairs(rows) do table.insert(all, row) end
        bindings.SetItems(all)
        render()
    end
    local changed = remotes:FindFirstChild("ItemInventoryChanged")
    if changed and changed:IsA("RemoteEvent") then
        connect(changed.OnClientEvent, function(payload)
            if type(payload) ~= "table" then return end
            if sessionOwned and type(payload.items) == "table" then
                materialVersion += 1
                inventoryRevision = payload.revision
                bindings.SetItems(payload.items)
                render()
            elseif not sessionOwned and type(payload.materials) == "table" then
                materialVersion += 1
                inventoryRevision = payload.revision
                applyMaterials(payload.materials)
            end
        end)
        -- Catch grants arriving between initial RPC and event subscription.
        local version = materialVersion
        task.spawn(function()
            local success, latest = pcall(function() return get:InvokeServer() end)
            if not disposed and player.Character == initialCharacter and version == materialVersion and success and type(latest) == "table"
                and latest.enabled and type(latest.items) == "table" and (not owned or latest.ready) then
                bindings.SetItems(latest.items)
                inventoryRevision = latest.revision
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
        if not available then cancelPending(); closeUpgrade(); setOpen(false) end
        view.SetAvailable(available)
        render()
    end
    -- At most one in-flight request and one latest pending intent. Audio is
    -- a separate observer of the committed equipment state, never an input lock.
    local function flushEquip()
        if not use or busy or not pending then return end
        if not canUse() or pending.character ~= watched or watched:GetAttribute("AttackEndsAt") ~= nil
            or (pending.expectedEquipped and (if pending.armor then equippedArmor() else equipped())~=pending.expectedEquipped) then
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
        local argument = request.argument
        lastRequest = os.clock()
        busy = true
        render()
        task.spawn(function()
            -- An owned request carries an instance id, not a mutable slot or model slug.
            local invoked, result = pcall(use.InvokeServer,use,argument,request.character,request.expectedEquipped)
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
            if not disposed and watched == request.character then
                view.SetActionStatus(if invoked and type(result)=="table" then (if result.ok then nil else result.error or "equip_failed") else "equip_failed")
                render()
            end
            -- Never predict equipment; the replicated server choice owns highlighting.
            flushEquip()
        end)
    end
    local function consumeRow(row)
        if not consume or consumeBusy or not row.consumable or type(inventoryRevision) ~= "number" then return end
        local character, itemId, revision = watched, row.itemId, inventoryRevision
        local version = materialVersion
        consumeBusy = true
        view.SetActionStatus(nil)
        render()
        task.spawn(function()
            local invoked, result = pcall(consume.InvokeServer, consume, itemId, revision, character)
            if disposed then return end
            consumeBusy = false
            if watched ~= character then render(); return end
            local problem = if invoked and type(result)=="table" then (if result.ok then nil else result.error or "item_unusable") else "inventory_busy"
            if open then view.SetActionStatus(problem) end
            if problem=="inventory_changed" and version==materialVersion then
                local fetched, refreshed = pcall(get.InvokeServer,get)
                if disposed or watched~=character then return end
                if version==materialVersion and fetched and type(refreshed)=="table"
                    and refreshed.enabled and type(refreshed.items)=="table" and (not owned or refreshed.ready) then
                    inventoryRevision=refreshed.revision
                    bindings.SetItems(refreshed.items)
                end
            end
            render()
        end)
    end
    local function showUpgrade(scrollId,grade,preferred)
        if not upgrade or not scrollId or not grade or consumeBusy or busy then return end
        if not available or upgradeScrollId then return end
        menuOpen=false;view.SetMenuOpen(false)
        cancelGesture();cancelPending();selected,selectedSlot,selectedSource=nil,nil,nil
        if not upgradeModal then
            local Modal=require(script.Parent:WaitForChild("WeaponUpgradeModal"))
            upgradePresentation=require(Shared:WaitForChild("weapon"):WaitForChild("EnchantPresetData")).presentation
            -- Independent foreground window; the HUD keeps its own layer and
            -- full-screen modal state. Only the visible upgrade card owns pointers.
            upgradeGui=Instance.new("ScreenGui")
            upgradeGui.Name="Game1WeaponUpgrade"
            upgradeGui.ResetOnSpawn=false
            upgradeGui.ZIndexBehavior=Enum.ZIndexBehavior.Global
            upgradeGui.DisplayOrder=1002
            upgradeGui.Enabled=false
            upgradeGui.Parent=playerGui
            upgradeModal=Modal.Create(upgradeGui,Config,upgradePresentation,function()
                closeUpgrade()
                render()
            end,function(target)
                if not upgradeScrollId or consumeBusy or busy or not canUse() or watched:GetAttribute("AttackEndsAt")~=nil then return end
                local fresh=bindings.Find(target.instanceId,target.slot)
                if not fresh or fresh.upgradeScrollId~=upgradeScrollId or fresh.upgradeScrollCount<1
                    or (fresh.upgradeRank or 0)>=fresh.upgradeMax or type(inventoryRevision)~="number" then return end
                local character,revision,guid,scroll=watched,inventoryRevision,fresh.instanceId,upgradeScrollId
                local token={};upgradeModalToken=token
                consumeBusy=true;upgradeModal.Begin()
                task.delay(upgradePresentation.progressSeconds,function()
                    -- Cancel invalidates this exact attempt. An obsolete delayed
                    -- callback must never release the busy lock of a newer attempt.
                    if upgradeModalToken~=token then return end
                    if disposed or watched~=character or not canUse() or character:GetAttribute("AttackEndsAt")~=nil then
                        consumeBusy=false;upgradeModalToken=nil
                        if not disposed then upgradeModal.Error("Upgrade cancelled");render() end
                        return
                    end
                    if inventoryRevision~=revision then
                        consumeBusy=false;upgradeModalToken=nil;upgradeModal.Error("Inventory changed. Try again.");render();return
                    end
                    token.sent=true
                    upgradeModal.Commit()
                    local invoked,result=pcall(upgrade.InvokeServer,upgrade,guid,revision,character,scroll)
                    consumeBusy=false
                    if disposed then return end
                    if watched==character and upgradeModalToken==token then
                        upgradeModalToken=nil
                        if invoked and type(result)=="table" and result.ok then
                            upgradeModal.Result(fresh,result)
                            require(script.Parent:WaitForChild("WeaponUpgradeCelebration")).Show(character,result.success,upgradePresentation)
                        else
                            upgradeModal.Error(if invoked and type(result)=="table" then result.error or "Upgrade unavailable" else "Upgrade unavailable")
                        end
                    end
                    if watched==character then
                        local version=materialVersion
                        local fetched,latest=pcall(get.InvokeServer,get)
                        if not disposed and watched==character and version==materialVersion and fetched and type(latest)=="table"
                            and latest.ready and type(latest.items)=="table" then
                            inventoryRevision=latest.revision;bindings.SetItems(latest.items)
                        end
                    end
                    if not disposed then render() end
                end)
            end,function()
                local token=upgradeModalToken
                if not token or token.sent then return end
                upgradeModalToken=nil;consumeBusy=false
                upgradeModal.Cancel();render()
            end)
        end
        upgradeGui.Enabled=true
        playerGui:SetAttribute(BLOCK,nil)
        upgradeScrollId=scrollId
        upgradeModalToken=nil
        upgradeModal.Open(grade,preferred)
        render()
    end
    local function useRow(row, allowUnequip)
        if not canUse() or watched:GetAttribute("AttackEndsAt")~=nil then return end
        local action = actionFor(row)
        if upgradeModalToken and (action=="equip" or action=="unequip") then return end
        if action=="skill" then
            if not skillClient.Cast(row.skillId) then view.SetActionStatus("skill_unavailable") end
            return
        end
        if action=="social" then
            if not CharacterAnimations.PlaySocial(row.socialSlot) then warn("[game1][inventory] social animation unavailable: "..row.socialSlot) end
            return
        end
        if action=="use" then
            if row.upgradeScrollGrade then showUpgrade(row.itemId,row.upgradeScrollGrade,nil)
            else consumeRow(row) end
            return
        end
        -- Unequip remains conditional on this exact committed GUID (or legacy
        -- slug); the server must not clear a replacement from a stale click.
        if action~="equip" and not (allowUnequip and action=="unequip") then return end
        view.SetActionStatus(nil)
        pending = {argument = if action=="unequip" then "" elseif owned then row.instanceId else row.slot,
            character=watched, expectedEquipped=if action=="unequip" then identity(row) else nil,
            generation=requestGeneration, retry=true, armor=row.kind=="armor"}
        flushEquip()
    end
    local function inspect(row,source)
        inspectionClick=nil
        selected,selectedSlot,selectedSource=identity(row),row and row.slot,row and source
        view.SetActionStatus(nil)
        render()
    end
    local function rowAt(kind, index)
        if kind=="hand" then return view.HandItem(index) end
        if kind=="inventory" then return view.InventoryItem(bindings,index) end
        if kind=="social" then return view.SocialRows[index] end
        if kind=="skill" then return view.SkillRows[index] end
        return bindings.BoundItem(index,kind=="dock")
    end

    local function primaryInventoryClick(state,row,position)
        if state.device~=Enum.UserInputType.MouseButton1 or actionFor(row)~="equip" then
            inspect(row,state.button)
            return
        end
        local now=os.clock()
        local previous=inspectionClick
        if previous and previous.id==state.id and previous.index==state.index and previous.character==watched
            and now-previous.time<=DOUBLE_CLICK_SECONDS and (position-previous.position).Magnitude<=DOUBLE_CLICK_RADIUS then
            inspect(nil)
            useRow(row,false)
            return
        end
        -- Defer only equippable mouse inspection: a compact floating card
        -- could otherwise intercept the second click above the same slot.
        local click={id=state.id,index=state.index,time=now,position=position,character=watched}
        inspectionClick=click
        task.delay(DOUBLE_CLICK_SECONDS,function()
            if inspectionClick~=click then return end
            inspectionClick=nil
            if not open or not canUse() or watched~=click.character then return end
            local current=rowAt("inventory",click.index)
            if identity(current)==click.id then inspect(current,state.button) end
        end)
    end

    -- One pointer state machine for all slot gestures. Only a release on the
    -- same visible slot is a click. A drag, cancellation or changed row never
    -- leaks through to an independent Activated handler.
    local function positionOf(input)
        return Vector2.new(input.Position.X,input.Position.Y)
    end
    local function press(kind,index,button,input)
        local device=input.UserInputType
        local shortcut=kind=="hotbar" or kind=="dock"
        if menuOpen or drag or not button.Visible or not canUse() or (not shortcut and not open)
            or (kind=="dock" and not view.DockVisible())
            or ((kind=="inventory" or kind=="hand") and openSurface~="inventory")
            or (device~=Enum.UserInputType.MouseButton1 and device~=Enum.UserInputType.MouseButton2
                and device~=Enum.UserInputType.Touch) then return end
        local position=positionOf(input)
        if view.Contains(view.PopupRoot,position) or (upgradeModal and upgradeModal.Contains(position)) then return end
        local row=rowAt(kind,index)
        local id=identity(row)
        local action=actionFor(row)
        if kind~="inventory" or device~=Enum.UserInputType.MouseButton1 or action~="equip"
            or (inspectionClick and (inspectionClick.id~=id or inspectionClick.index~=index)) then
            inspectionClick=nil
        end
        local assignable=row~=nil and (open or shortcut)
        drag={kind=kind,index=index,button=button,input=input,device=device,row=row,id=id,
            origin=position,moving=false,assignable=assignable,
            threshold=if device==Enum.UserInputType.Touch then 9 else 4}
    end
    local function closeMenu()
        if not menuOpen then return end
        menuOpen=false
        view.SetMenuOpen(false)
        playerGui:SetAttribute(BLOCK,nil)
    end
    connect(view.MenuToggle.Activated,function()
        if not touchLayout or not canUse() then return end
        if menuOpen then closeMenu();return end
        if open then setOpen(false) end
        cancelGesture()
        menuOpen=true
        view.SetMenuOpen(true)
        playerGui:SetAttribute(BLOCK,true)
    end)
    connect(view.MenuOverlay.Activated,closeMenu)
    connect(view.DebugToggle.Activated,function()
        if not menuOpen or not canUse() then return end
        closeMenu()
        view.TriggerDebug()
    end)
    connect(view.Toggle.Activated,function()
        if not canUse() or (touchLayout and not menuOpen) then return end
        if touchLayout then view.SetTab("all") end
        setOpen(openSurface~="inventory")
    end)
    for surface, button in pairs(view.LibraryToggles) do
        connect(button.Activated,function()
            if not canUse() or (touchLayout and not menuOpen) then return end
            setOpen(openSurface~=surface,surface)
            if openSurface=="skills" then skillClient.Refresh() end
        end)
    end
    connect(view.LibraryClose.Activated,function() setOpen(false) end)
    for _, button in ipairs(view.QuestButtons) do
        connect(button.Activated,function()
            if not canUse() then return end
            if menuOpen then closeMenu() end
            if not touchLayout and open then setOpen(false) else cancelGesture() end
            require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("QuestJournalController")).Open()
        end)
    end
    local hotbarPage = 1
    connect(view.PageButton.Activated,function()
        if not canUse() then return end
        cancelGesture()
        view.SwitchPage(not bindings.AnyShortcuts(), function()
            hotbarPage = if hotbarPage == 1 then 2 else 1
            bindings.SetPage(hotbarPage)
            render()
        end)
    end)
    connect(view.Close.Activated,function() setOpen(false) end)
    connect(view.PopupClose.Activated,function() inspect(nil) end)
    if upgrade then connect(view.PopupUpgrade.Activated,function()
        local row=selected and bindings.Find(selected,selectedSlot)
        if open and row and row.upgradeScrollId and row.instanceId and canUse() then
            showUpgrade(row.upgradeScrollId,row.upgradeGrade,row.instanceId)
        end
    end) end
    connect(view.PopupUse.Activated,function()
        if open and selected then useRow(bindings.Find(selected,selectedSlot),true) end
    end)
    for i, button in ipairs(view.Inventory) do
        connect(button.InputBegan,function(input) press("inventory",i,button,input) end)
    end
    for i, button in ipairs(view.SocialButtons) do
        connect(button.InputBegan,function(input) press("social",i,button,input) end)
    end
    for i, button in ipairs(view.SkillButtons) do
        connect(button.InputBegan,function(input) press("skill",i,button,input) end)
    end
    for i, button in ipairs(view.Hotbar) do
        connect(button.InputBegan,function(input) press("hotbar",i,button,input) end)
    end
    for i, button in ipairs(view.ActionDock) do
        connect(button.InputBegan,function(input) press("dock",i,button,input) end)
    end
    for hand, button in pairs(view.Hands) do
        connect(button.InputBegan,function(input) press("hand",hand,button,input) end)
    end
    connect(view.Hands.left.MouseEnter,function()
        if open and not touchLayout and canUse() then view.SetLeftSkillHover(true) end
    end)
    connect(view.Hands.left.MouseLeave,function() view.SetLeftSkillHover(false) end)
    connect(Input.InputChanged,function(input)
        if not drag or drag.device==Enum.UserInputType.MouseButton2 then return end
        if drag.device==Enum.UserInputType.Touch then
            if input~=drag.input then return end
        elseif input.UserInputType~=Enum.UserInputType.MouseMovement then return end
        if not canUse() or identity(rowAt(drag.kind,drag.index))~=drag.id then cancelGesture(); return end
        local position=positionOf(input)
        if not drag.moving and (position-drag.origin).Magnitude>=drag.threshold then
            drag.moving=true
            inspectionClick=nil
            if drag.assignable then
                if selected then inspect(nil) end
                view.Drag(drag.row,position,drag.button)
            end
        elseif drag.moving and drag.assignable then
            view.MoveGhost(position)
        end
    end)
    connect(Input.InputEnded,function(input)
        if not drag or input.UserInputType~=drag.device or (drag.device==Enum.UserInputType.Touch and input~=drag.input) then return end
        local state=drag
        local position=positionOf(input)
        clearDrag()
        if not canUse() or input.UserInputState==Enum.UserInputState.Cancel then inspectionClick=nil; return end
        local row=rowAt(state.kind,state.index)
        if identity(row)~=state.id then inspectionClick=nil; return end
        if state.moving or (position-state.origin).Magnitude>=state.threshold then
            inspectionClick=nil
            if state.assignable and state.device~=Enum.UserInputType.MouseButton2 then
                local target,toDock=view.ShortcutAt(position)
                if target then
                    -- A visible foreground shortcut owns drops over a hand
                    -- slot behind it, including authored HUD offsets.
                    if state.kind=="hotbar" or state.kind=="dock" then
                        bindings.Move(state.index,target,state.kind=="dock",toDock)
                    elseif row.socialSlot then bindings.AssignSocial(target,row,toDock)
                    elseif row.skillId then bindings.AssignSkill(target,row,toDock)
                    elseif not toDock then bindings.Assign(target,row.slot) end
                    render()
                elseif open and (if row.kind=="armor" then view.IsArmorTarget(position) else view.IsHandTarget(position)) and (actionFor(row)=="equip" or actionFor(row)=="unequip") then
                    -- Either slot requests the same main loadout. Its server-confirmed
                    -- weapon profile chooses the hands; a drop never toggles or consumes.
                    if state.kind~="hand" and actionFor(row)=="equip" then useRow(row,false) end
                elseif state.kind=="hotbar" or state.kind=="dock" then
                    -- A shortcut dragged away is only unbound; no inventory mutation.
                    bindings.Clear(state.index,state.kind=="dock")
                    render()
                end
            end
            return
        end
        if not view.Contains(state.button,position) or view.Contains(view.PopupRoot,position) then inspectionClick=nil; return end
        local secondary=state.device==Enum.UserInputType.MouseButton2
        if state.kind=="hotbar" or state.kind=="dock" then
            local inDock=state.kind=="dock"
            if secondary and open then bindings.Clear(state.index,inDock); render()
            elseif not secondary and (not inDock or not open) then
                if row and not actionFor(row) then inspect(row,state.button) else useRow(row,not inDock) end
            end
        elseif open then
            if secondary then useRow(row,state.kind=="hand")
            elseif state.kind=="social" or state.kind=="skill" then useRow(row,false)
            elseif state.kind=="inventory" then primaryInventoryClick(state,row,position)
            else
                inspect(row,state.button)
                if state.index=="left" and not row and state.device==Enum.UserInputType.Touch then
                    view.ShowLeftSkillHint()
                end
            end
        end
    end)
    connect(Input.WindowFocusReleased, function() cancelGesture(); cancelPending() end)
    -- Explicit key routing, no mobile touch buttons. Sink empty slots too, so
    -- the native Roblox tool hotkeys cannot compete with the custom hotbar.
    if shortcutsEnabled then Actions:BindActionAtPriority(ACTION, function(_, state, input)
        if menuOpen or not Input.KeyboardEnabled or not canUse() then return Enum.ContextActionResult.Pass end
        local index = keySlots[input.KeyCode]
        if not index then return Enum.ContextActionResult.Pass end
        if state == Enum.UserInputState.Begin then
            inspectionClick=nil
            local row=rowAt("hotbar",index)
            if row and not actionFor(row) then inspect(row,view.Hotbar[index]) else useRow(row,true) end
        end
        return Enum.ContextActionResult.Sink
    end, false, Enum.ContextActionPriority.High.Value + 1, table.unpack(KEYS)) end
    local function updateInputLayout()
        local touch=InputMode.IsTouchLayout()
        if touch~=touchLayout then
            closeMenu()
            touchLayout=touch
            cancelGesture()
            if openSurface and openSurface~="inventory" then setOpen(false) end
            view.SetTouchLayout(touch)
        end
    end
    table.insert(connections,InputMode.WatchLayout(updateInputLayout))

    local function bindCharacter(character)
        for _, connection in ipairs(characterConnections) do connection:Disconnect() end
        table.clear(characterConnections)
        cancelPending()
        closeUpgrade()
        setOpen(false)
        watched = character
        if character then skillClient.Refresh() end
        if persistent and character~=initialCharacter then
            bindings.SetItems({})
            view.SetOwnedStatus("persistent_profile_required")
        end
        if character then
            table.insert(characterConnections, character:GetAttributeChangedSignal("LifeState"):Connect(refresh))
            for _, attribute in ipairs({equipmentKey,"EquippedWeaponHands","EquippedArmorInstanceId"}) do
                table.insert(characterConnections, character:GetAttributeChangedSignal(attribute):Connect(render))
            end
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
        skillClient.Destroy()
        cancelPending()
        cancelGesture()
        playerGui:SetAttribute(BLOCK, nil)
        if shortcutsEnabled then Actions:UnbindAction(ACTION) end
        for _, connection in ipairs(connections) do connection:Disconnect() end
        for _, connection in ipairs(characterConnections) do connection:Disconnect() end
        if upgradeGui then upgradeGui:Destroy() end
        view.Gui:Destroy()
    end)
    bindCharacter(player.Character)
end
return table.freeze(Controller)
