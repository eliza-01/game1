--!strict
-- One compact, consistent prompt for every authored house interaction.
-- The server owns prompt/action state; client groups E/F into one badge.
local PerformanceProbe = require(script.Parent.Parent:WaitForChild("PerformanceProbe"))
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local TextService = game:GetService("TextService")
local GuiService = game:GetService("GuiService")
local UiInputGuard = require(script.Parent.Parent:WaitForChild("UiInputGuard"))
local CameraController = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("CameraController"))

local MobileLayout = require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileHudLayout"))
local UiSettings = require(script.Parent:WaitForChild("UiPresentationSettings"))
local Dock = require(script.Parent:WaitForChild("WorldButtonDockLayout"))
local InfoDock = require(script.Parent:WaitForChild("InformativeWindowDock"))
local FireInfoState = require(script.Parent:WaitForChild("FireplaceInfoState"))
local DesktopView = require(script.Parent:WaitForChild("DesktopWorldActionView"))
local Modal = require(script.Parent.Parent:WaitForChild("npc"):WaitForChild("NpcModal"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local ProgressionToast = require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("ProgressionToastView"))

local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Contract = require(Shared:WaitForChild("world"):WaitForChild("HouseSocketContract"))
local CampfireContract = require(Shared:WaitForChild("world"):WaitForChild("CampfireSocketContract"))
local Theme = require(script.Parent.Parent:WaitForChild("HudButtonTheme"))
local Icons = require(script.Parent.Parent:WaitForChild("HudIcons"))
local Controls = require(script.Parent.Parent:WaitForChild("HudControlView"))
local SpatialRoot = require(Shared:WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))
local player = Players.LocalPlayer
local Controller = {}
local started = false
local Registry = require(script.Parent:WaitForChild("SocketSpatialRegistry"))
-- One panel per selected socket: desktop action row / mobile thumb dock.
local visible: {[Attachment]: LayerCollector} = {}
local visibleSignature: {[Attachment]: string} = {}
local routedInfoSocket: Attachment? = nil
local routedInfoGui: ScreenGui? = nil

-- Campfire interaction is a separate Location-domain contract; the House
-- registry must never treat fire_socket as a House socket.
local CAMPFIRE_DEFINITION = CampfireContract.Fire
local WINDMILL_DEFINITION = table.freeze({
    name = "windmill_door_handle_socket", role = "windmill_door", interact = true,
})
local function definitionFor(prompt: ProximityPrompt): any?
    if prompt:GetAttribute("Game1SocketDomain") == "campfire" then
        return if prompt:GetAttribute("Game1SocketName") == "fire_socket" then CAMPFIRE_DEFINITION else nil
    end
    if prompt:GetAttribute("Game1SocketDomain") == "windmill" then
        return if prompt:GetAttribute("Game1SocketName") == WINDMILL_DEFINITION.name
            then WINDMILL_DEFINITION else nil
    end
    local name = prompt:GetAttribute("Game1HouseSocketName")
    return if typeof(name) == "string" then Contract.Get(name) else nil
end

local function configurePrompt(prompt: ProximityPrompt): any?
    local definition = definitionFor(prompt)
    if not definition then return nil end
    prompt.MaxActivationDistance = 0
    return definition
end

local function removePromptView(_prompt: ProximityPrompt, socket: Attachment)
    local gui = visible[socket]
    if gui then gui:Destroy(); visible[socket] = nil; visibleSignature[socket] = nil end
end

local function rounded(parent: Instance, radiusPixels: number)
    local item = Instance.new("UICorner")
    item.CornerRadius = UDim.new(0, radiusPixels)
    item.Parent = parent
end

-- E and F at the same socket are represented as ONE panel. Both actions
-- remain individual server-authored action descriptors.
local function availableActions(socket: Attachment, selected: ProximityPrompt): {ProximityPrompt}
    local actions: {ProximityPrompt} = {}
    local root = SpatialRoot.Get(player)
    if not root then return actions end
    for _, name in {"Game1HouseInteraction", "Game1HouseInteractionAlternate"} do
        local prompt = socket:FindFirstChild(name)
        if prompt and prompt:IsA("ProximityPrompt") and prompt.Enabled then
            table.insert(actions, prompt)
        end
    end
    -- Only mobile keeps its historical lock-first thumb ordering. Desktop lays out E, then F.
    if #actions == 2 and UiSettings.ActiveDevice()=="mobile" then
        local first = actions[1]:GetAttribute("Game1InteractionIcon")
        local second = actions[2]:GetAttribute("Game1InteractionIcon")
        if first ~= "LockOpen" and first ~= "LockClosed" and (second == "LockOpen" or second == "LockClosed") then
            actions[1], actions[2] = actions[2], actions[1]
        end
    end
    return actions
end

local function keyOwned(): boolean
    return player:GetAttribute("Game1HouseTestKeyOwned") ~= false
end

local function actionLabel(action: string): string
    local localized = Language.FromSource(action)
    local escaped = localized:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
    local color = if keyOwned() then "#4DD8A8" else "#FF6E6E"
    local token = Language.Translate("hud.key")
    local first, last = nil, nil
    if token then first, last = string.find(escaped, token, 1, true) end
    if first and last then
        return string.sub(escaped, 1, first - 1) .. '<font color="' .. color .. '">' .. token .. '</font>'
            .. string.sub(escaped, last + 1)
    end
    return escaped
end

local function signature(actions: {ProximityPrompt}, showInfo: boolean, showCooking: boolean): string
    local parts = {if keyOwned() then "own" else "lost", if SpatialRoot.IsCustom(player) then "custom" else "native"}
    for _, prompt in actions do
        local stateArt=prompt:GetAttribute("Game1MobileInteractionIcon")
        local semantic=prompt:GetAttribute("Game1WorldInteractionAction")
        table.insert(parts, prompt.KeyboardKeyCode.Name .. "=" .. prompt.ActionText .. ":" .. tostring(prompt:GetAttribute("Game1InteractionIcon")) .. ":" .. tostring(stateArt) .. ":" .. tostring(semantic))
    end
    if showInfo then table.insert(parts,"campfire_info") end
    if showCooking then table.insert(parts,"campfire_cook_extra") end
    return table.concat(parts, "|")
end

-- Both keyboard shortcuts and mobile action buttons use the same server-owned
-- socket contract. The server checks distance, offered action and cooldown.
local nearestCustomPrompt
local function openCooking(socket: Attachment)
    local module = script.Parent:FindFirstChild("CampfireCookingController")
    if module and module:IsA("ModuleScript") then require(module).Open(socket) end
end

local function requestAction(prompt: ProximityPrompt)
    if Modal.IsOpen() or UiInputGuard.IsWorldSuspended() then return end
    if not prompt.Enabled or not prompt:IsDescendantOf(Workspace) then return end
    local root = SpatialRoot.Get(player)
    if not root then return end
    local socket = prompt.Parent
    if not socket or not socket:IsA("Attachment") then return end
    local selected = nearestCustomPrompt(root)
    if not selected or selected.Parent ~= socket then return end
    local camera = Workspace.CurrentCamera
    if not camera then return end
    local cursor, viewport = CameraController.CursorPoint(), camera.ViewportSize
    local ray = camera:ViewportPointToRay(viewport.X * cursor.X, viewport.Y * cursor.Y)
    local key = prompt.KeyboardKeyCode.Name
    if key ~= "E" and key ~= "F" then return end
    local domain = prompt:GetAttribute("Game1SocketDomain")
    if prompt:GetAttribute("Game1WorldInteractionAction") == "cook_menu" then
        local definition = definitionFor(prompt)
        local fireplace = definition and definition.role == "fireplace" and socket.Name == "fireplace_01_socket"
        local campfire = definition == CAMPFIRE_DEFINITION and domain == "campfire" and socket.Name == "fire_socket"
        local alive = not SpatialRoot.IsCustom(player)
            or (player.Character and player.Character:GetAttribute("LifeState") == "Alive")
        if key == "E" and visible[socket] and alive and (campfire or fireplace) then
            openCooking(socket)
        end
        -- A chooser is local only. Raw E/F cannot start cooking or debit items.
        return
    end
    local folder = ReplicatedStorage:FindFirstChild("Game1Remotes")
    local remoteName = if domain == "campfire" then "CampfireSocketInteract"
        else if domain == "windmill" then "WindmillSocketInteract" else "HouseSocketInteract"
    local remote = folder and folder:FindFirstChild(remoteName)
    if remote and remote:IsA("RemoteEvent") then
        remote:FireServer(socket, key, ray.Origin, ray.Direction)
    end
end

-- One exact USE/AIM path for both character types. No world occlusion ray.
nearestCustomPrompt = function(root: BasePart): ProximityPrompt?
    local candidates = Registry.Query(root.Position, "interaction")
    local camera = Workspace.CurrentCamera
    if not camera or #candidates == 0 then return nil end
    local cursor, viewport = CameraController.CursorPoint(), camera.ViewportSize
    local ray = camera:ViewportPointToRay(viewport.X * cursor.X, viewport.Y * cursor.Y)
    local selected, best = nil, math.huge
    for _, entry in ipairs(candidates) do
        if not Registry.Use(entry,root.Position) then continue end
        local hit=Registry.Aim(entry,ray.Origin,ray.Direction)
        if hit == nil then continue end
        for prompt, definition in pairs(entry.prompts) do
            if definition.interact and prompt.Enabled and prompt.Parent==entry.socket then
                if hit < best or (hit==best and selected and prompt.KeyboardKeyCode==Enum.KeyCode.E
                    and selected.KeyboardKeyCode~=Enum.KeyCode.E) then
                    selected,best=prompt,hit
                end
            end
        end
    end
    return selected
end

type ActionView = {prompt: ProximityPrompt, art: string?, control: string?, size: number, height: number, y: number, slot: number?, square: boolean}

local function controlFor(art: string): string
    if art == "DoorOpen" or art == "DoorClosed" then return "WorldDoors" end
    if art == "LockOpen" or art == "LockClosed" then return "WorldLocks" end
    return "WorldInteractions"
end

-- Older content registered these actions with text only. If the author opts
-- into generic icon styling, use the project's corresponding existing art;
-- never guess from localized labels or change the server action.
local function actionArt(prompt: ProximityPrompt, useGenericIcons: boolean, touch: boolean): string?
    local explicit=prompt:GetAttribute("Game1InteractionIcon")
    if typeof(explicit)=="string" then return explicit end
    -- Same authoritative state art on both devices; the attribute name is legacy.
    local stateArt=prompt:GetAttribute("Game1MobileInteractionIcon")
    if typeof(stateArt)=="string" then return if Icons.Has(stateArt) then stateArt else nil end
    local name=prompt:GetAttribute("Game1HouseSocketName")
    local key=prompt.KeyboardKeyCode
    if not touch and name=="chest_01_socket" and key==Enum.KeyCode.E and Icons.Has("ChestOpen") then return "ChestOpen" end
    if not useGenericIcons then return nil end
    return if name=="chest_01_socket" and key==Enum.KeyCode.E and Icons.Has("ChestOpen") then "ChestOpen" else nil
end

local function isFireplaceSocket(socket: Attachment): boolean
    local prompt=socket:FindFirstChild("Game1HouseInteraction")
    if not prompt or not prompt:IsA("ProximityPrompt") then return false end
    local definition=definitionFor(prompt)
    if socket.Name=="fire_socket" then return definition==CAMPFIRE_DEFINITION end
    return socket.Name=="fireplace_01_socket" and definition~=nil and definition.role=="fireplace"
end

local function hasServerF(actions: {ProximityPrompt}): boolean
    for _,prompt in ipairs(actions) do
        if prompt.KeyboardKeyCode==Enum.KeyCode.F then return true end
    end
    return false
end

local function toggleFireInfo(socket: Attachment, statusDock: any): boolean
    if routedInfoSocket~=socket or not routedInfoGui or routedInfoGui.Parent==nil
        or statusDock:ActiveSource("fireplace")~=socket
        or Modal.IsOpen() or UiInputGuard.IsWorldSuspended()
        or not socket:IsDescendantOf(Workspace) or not isFireplaceSocket(socket) then return false end
    if not FireInfoState.HasContent(socket) then
        statusDock:Forget(socket)
        return false
    end
    local root=SpatialRoot.Get(player)
    local alive=not SpatialRoot.IsCustom(player)
        or (player.Character and player.Character:GetAttribute("LifeState")=="Alive")
    local camera=Workspace.CurrentCamera
    if not root or not alive or not camera then return false end
    local selected=nearestCustomPrompt(root)
    if selected and (selected.Parent~=socket or hasServerF(availableActions(socket,selected))) then return false end
    local record=Registry.Get(socket)
    if not record or not Registry.Use(record,root.Position) then return false end
    local cursor,viewport=CameraController.CursorPoint(),camera.ViewportSize
    local ray=camera:ViewportPointToRay(viewport.X*cursor.X,viewport.Y*cursor.Y)
    if Registry.Aim(record,ray.Origin,ray.Direction)==nil then return false end
    return statusDock:Toggle("fireplace",socket)
end

local function paintIcon(action: TextButton,art: string,control: string,touch: boolean)
    local pct, optionalFrame, _, backgroundOnly=Controls.IconPresentation(control,touch)
    if pct>0 or optionalFrame~=nil or backgroundOnly then
        Controls.Apply(action,control,{artState=art,frame=false,keepIconPct=true,maxArtPct=100,
            touchOnly=touch,manualDevice=true})
    else
        Icons.Apply(action,art)
    end
end

local function makeGui(socket: Attachment, actions: {ProximityPrompt}, statusDock: any, wantInfo: boolean, showCooking: boolean): LayerCollector
    local touch = UiSettings.ActiveDevice() == "mobile"
    local cfg = UiSettings.Current().interaction
    -- One input layout for desktop and mobile. Unlike the old BillboardGui,
    -- this never overlaps the world reticle/camera at the socket position.
    local gui = Instance.new("ScreenGui")
    gui.Name = "Game1HousePrompt"
    gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
    gui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
    gui.DisplayOrder = 16
    gui.ResetOnSpawn = false
    local fireplace=isFireplaceSocket(socket)
    local mobileFireplace=touch and fireplace
    local nativeRowHeight = math.max(if touch then 52 else 44, cfg.fontPx + 19)
    local pct, framed, _, backing=Controls.IconPresentation("WorldInteractions",touch)
    local useGenericIcons=Controls.FramePx("WorldInteractions",touch)>0 or pct>0 or framed==true or backing
    local artByAction: {[ProximityPrompt]: string}= {}
    local iconOnly = true
    for _,prompt in actions do
        local art=actionArt(prompt,useGenericIcons,touch)
        if art then artByAction[prompt]=art else iconOnly=false end
    end
    local function requestedHeight(control: string): number
        local desired=Controls.FramePx(control,touch)
        return if desired>0 then math.clamp(desired,if touch then 44 else 32,112) else 0
    end
    local showInfo=wantInfo and fireplace and Icons.Has("Fire")
    -- Keep the F equivalent on touch even if an unassigned item icon uses text.
    if showInfo and touch then iconOnly=true end
    local requestedInfo=if showInfo then requestedHeight("WorldInteractions") else 0
    local infoSize=if not showInfo then 0 elseif requestedInfo>0 then requestedInfo else nativeRowHeight
    local cookingSize=if showCooking then infoSize else 0
    local cookingTitle=if showCooking then Language.FromSource("Готовить") else ""
    local playerGui=player:WaitForChild("PlayerGui")
    gui.Parent=playerGui
    local function toggleInfo()
        toggleFireInfo(socket,statusDock)
    end
    local function openColdCooking()
        if visible[socket]~=gui or gui.Parent==nil or Modal.IsOpen() or UiInputGuard.IsWorldSuspended()
            or statusDock:ActiveSource("fireplace")~=socket or not FireInfoState.HasColdCooking(socket)
            or not socket:IsDescendantOf(Workspace) or not isFireplaceSocket(socket) then return end
        local root=SpatialRoot.Get(player)
        local alive=not SpatialRoot.IsCustom(player)
            or (player.Character and player.Character:GetAttribute("LifeState")=="Alive")
        local selected=if root and alive then nearestCustomPrompt(root) else nil
        if not selected or selected.Parent~=socket or selected:GetAttribute("Game1WorldInteractionAction")=="cook_menu"
            or hasServerF(availableActions(socket,selected)) then return end
        openCooking(socket)
    end
    local function routeInfo(on: boolean)
        on=on and gui.Parent~=nil and FireInfoState.HasContent(socket) and statusDock:ActiveSource("fireplace")==socket
        if on then
            routedInfoSocket,routedInfoGui=socket,gui
            statusDock:SetToggleRouted("fireplace",socket,true)
        elseif routedInfoGui==gui then
            -- A deferred Destroying callback from a replaced view must not
            -- remove ownership from the next row at the same socket.
            routedInfoSocket,routedInfoGui=nil,nil
            statusDock:SetToggleRouted("fireplace",socket,false)
        end
    end
    if not touch then
        local rows = {}
        local reservedE,reservedF = nil,nil
        for _,prompt in ipairs(actions) do
            local art=artByAction[prompt]
            local control=if art then controlFor(art) else nil
            local preferred=if control then requestedHeight(control) else 0
            local height=if preferred>0 then preferred else nativeRowHeight
            local definition=definitionFor(prompt)
            if prompt.KeyboardKeyCode==Enum.KeyCode.E and definition
                and (definition.role=="door" or definition.role=="chest")
                and socket:FindFirstChild("Game1HouseInteractionAlternate") then
                local main=if definition.role=="door" then "WorldDoors" else "WorldInteractions"
                local lockSize=requestedHeight("WorldLocks")
                local mainSize=requestedHeight(main)
                reservedE=math.max(height,if lockSize>0 then lockSize else nativeRowHeight,
                    if mainSize>0 then mainSize else nativeRowHeight)
                reservedF=if lockSize>0 then lockSize else nativeRowHeight
            end
            table.insert(rows,{
                key=prompt.KeyboardKeyCode.Name, title=Language.FromSource(prompt.ActionText),
                text=if art then "" else actionLabel(prompt.ActionText),
                width=if art then height else math.clamp(cfg.widthPx,104,200), height=height,
                activate=function() requestAction(prompt) end,
                paint=if art and control then function(button) paintIcon(button,art,control,false) end else nil,
            })
        end
        local info=if showInfo then {
            key="F",name="InteractionAction_Info",title=Language.Translate(if socket.Name=="fire_socket" then "hud.campfire" else "action.fireplace"),
            text="",width=infoSize,height=infoSize,
            paint=function(button) paintIcon(button,"Fire","WorldInteractions",false) end,
            activate=toggleInfo,
            routed=routeInfo,
        } else nil
        local cooking=if showCooking then {
            name="InteractionAction_Cooking",title=cookingTitle,text="",width=cookingSize,height=cookingSize,
            paint=function(button) paintIcon(button,"Cooking","WorldInteractions",false) end,
            activate=openColdCooking,
        } else nil
        DesktopView.Mount(gui,rows,info,cooking,cfg,reservedE,reservedF)
        return gui
    end
    -- Independent touch row; semantic titles are metadata, not visible captions.
    local entries: {ActionView} = {}
    local occupied: {[number]: boolean} = {}
    local reserved: {[number]: number} = {}
    local panelWidth,panelHeight=cfg.widthPx,12
    for index,prompt in ipairs(actions) do
        local art=artByAction[prompt]
        local control=if art then controlFor(art) else nil
        local requested=if control then requestedHeight(control) else 0
        local size=if requested>0 then requested else nativeRowHeight
        -- A mixed panel retains its normal label width. Only the opted-in
        -- icon uses a square action target inside that panel.
        if not iconOnly and touch then size=math.min(size,72) end
        local square=requested>0 and not iconOnly
        local height=if square then size+6 else nativeRowHeight
        entries[index]={prompt=prompt,art=art,control=control,size=size,height=height,y=panelHeight-6,slot=nil,square=square}
        panelHeight+=height
    end
    local singleShutter=iconOnly and #entries==1 and entries[1].art=="ShutterOpen"
    -- Lock and door keep persistent left/right positions on both devices,
    -- even if opening/closing temporarily hides the lock action.
    if singleShutter then
        entries[1].slot=1
        reserved[1]=entries[1].size
    elseif iconOnly and mobileFireplace then
        for _,entry in ipairs(entries) do
            local slot=if showInfo or entry.prompt.KeyboardKeyCode==Enum.KeyCode.F then 0 else 1
            entry.slot=slot
            reserved[slot]=entry.size
        end
    elseif iconOnly then
        for index,entry in ipairs(entries) do
            if entry.control=="WorldDoors" or entry.control=="WorldLocks" then
                local slot=MobileLayout.InteractionIconSlot(entry.art,index)
                if not occupied[slot] then entry.slot=slot;occupied[slot]=true end
                local other=if slot==0 then "WorldDoors" else "WorldLocks"
                reserved[1-slot]=requestedHeight(other)
            end
        end
        for _,entry in ipairs(entries) do
            local slot=entry.slot
            if slot==nil then
                slot=if occupied[0] then 1 else 0
                entry.slot=slot;occupied[slot]=true
            end
            reserved[slot]=entry.size
        end
    end
    local background = Instance.new("Frame")
    background.Name = "Panel"
    background.BackgroundColor3 = Color3.fromRGB(18, 24, 31)
    background.BackgroundTransparency = if iconOnly then 1 else 0.06
    background.BorderSizePixel = 0
    background.Parent = gui
    local infoButton: TextButton?=nil
    local cookingButton: TextButton?=nil
    local function layPanel(anchor,base,width,height,w,h)
        background.AnchorPoint=anchor
        background.Size=UDim2.fromOffset(w,h)
        background.Position=Dock.Position(base,anchor,width,height,w,h,touch)
        background.Visible=true
    end
    local function safeSize()
        local area=GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
        return area.Max-area.Min,area.Min
    end
    local layout: () -> ()
    if iconOnly then
        layout=function()
            local safe,origin=safeSize()
            if safe.X<=0 or safe.Y<=0 then return end
            local function want(slot: number): number
                local size=reserved[slot]
                return if size and size>0 then size else nativeRowHeight
            end
            local left,right=if mobileFireplace then reserved[0] or 0 elseif singleShutter or #entries==0 then 0 else want(0),
                if mobileFireplace then reserved[1] or 0 elseif #entries==0 then 0 else want(1)
            local useInfo=infoButton~=nil
            local useCooking=cookingButton~=nil
            local second=if useInfo then infoSize else right
            local bounds=Dock.Icons(safe.X,safe.Y,left,second,touch,origin,if useCooking then cookingSize else 0)
            if not bounds and useCooking then
                -- Keep E/F reachable rather than forcing smaller or overlapping
                -- targets on a viewport that cannot contain all three.
                bounds=Dock.Icons(safe.X,safe.Y,left,second,touch,origin)
                useCooking=false
            end
            local soloFallback=false
            if not bounds and useInfo and #entries>0 then
                -- On an exceptionally cramped touch viewport, give the real E
                -- action the right slot rather than mounting a second restore control.
                bounds=Dock.Icons(safe.X,safe.Y,0,left,touch,origin)
                useInfo,soloFallback=false,true
            end
            if not bounds then
                background.Visible=false
                if infoButton then routeInfo(false) end
                return
            end
            local leftSize,rightSize=bounds.left,bounds.right
            local x,y=bounds.x,bounds.y
            local anchor=Vector2.new(1,1)
            local base=UDim2.new(1,-x+cfg.offsetXPx,1,-y+cfg.offsetYPx)
            layPanel(anchor,base,safe.X,safe.Y,bounds.width,bounds.height)
            local leftX=0
            local rightX=if leftSize>0 then leftSize+bounds.gap else 0
            if infoButton then
                infoButton.Visible=useInfo
                if useInfo then
                    infoButton.Size=UDim2.fromOffset(rightSize,rightSize)
                    infoButton.Position=UDim2.fromOffset(rightX,bounds.height-rightSize)
                end
                routeInfo(useInfo)
            end
            if cookingButton then
                cookingButton.Visible=useCooking
                if useCooking then
                    local size=bounds.info
                    cookingButton.Size=UDim2.fromOffset(size,size)
                    cookingButton.Position=UDim2.fromOffset(rightX+rightSize+bounds.gap,bounds.height-size)
                end
            end
            for _,entry in ipairs(entries) do
                local button = background:FindFirstChild("InteractionAction_" .. entry.prompt.KeyboardKeyCode.Name)
                if button and button:IsA("GuiObject") then
                    local leftSlot=entry.slot==0 and not soloFallback
                    local size=if leftSlot then leftSize else rightSize
                    button.Size = UDim2.fromOffset(size, size)
                    button.Position = UDim2.fromOffset(if leftSlot then leftX else rightX,bounds.height-size)
                end
            end
        end
    else
        layout=function()
            local safe,origin=safeSize()
            if safe.X<=0 or safe.Y<=0 then return end
            local bounds=Dock.Text(safe.X,safe.Y,panelWidth,panelHeight,origin)
            if not bounds then background.Visible=false;return end
            layPanel(Vector2.new(1,1),UDim2.new(1,-bounds.x+cfg.offsetXPx,1,-bounds.y+cfg.offsetYPx),
                safe.X,safe.Y,bounds.width,bounds.height)
        end
    end
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
    local insetConnection=GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(layout)
    local boundsConnection=if touch then Dock.Changed:Connect(layout) else nil
    gui.Destroying:Once(function()
        insetConnection:Disconnect()
        if boundsConnection then boundsConnection:Disconnect() end
        if infoButton then routeInfo(false) end
    end)
    if not iconOnly then
        rounded(background, 11)
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(75, 91, 104)
        stroke.Thickness = 1
        stroke.Transparency = 0.12
        stroke.Parent = background
    end
    for _,entry in ipairs(entries) do
        local prompt=entry.prompt
        local action = Instance.new("TextButton")
        action.Name = "InteractionAction_" .. prompt.KeyboardKeyCode.Name
        action.Position = UDim2.fromOffset(6,entry.y)
        action.Size = if entry.square then UDim2.fromOffset(entry.size,entry.height-6)
            else UDim2.new(1,-12,0,entry.height-6)
        if entry.square then
            action.AnchorPoint=Vector2.new(.5,0)
            action.Position=UDim2.new(.5,0,0,entry.y)
        end
        action.BackgroundColor3 = Color3.fromRGB(37, 51, 62)
        if touch then Theme.Apply(action) end
        action.TextColor3 = Color3.fromRGB(244, 246, 249)
        action.Font = Enum.Font.GothamSemibold
        action.TextSize = cfg.fontPx
        action.TextWrapped = true
        action.AutoButtonColor = true
        action.Active = true
        action.RichText = true
        if entry.art and entry.control then
            action.Text=""
            paintIcon(action,entry.art,entry.control,true)
        else
            action.Text = actionLabel(prompt.ActionText)
        end
        action:SetAttribute("Game1InteractionTitle",Language.FromSource(prompt.ActionText))
        action.Parent = background
        rounded(action, 8)
        action.Activated:Connect(function()
            if not prompt.Enabled or not prompt:IsDescendantOf(Workspace) then return end
            local root = SpatialRoot.Get(player)
            local selected = if root then nearestCustomPrompt(root) else nil
            if not selected or selected.Parent ~= socket then return end
            if not table.find(availableActions(socket, selected), prompt) then return end
            requestAction(prompt)
        end)
    end
    local function localIcon(name,art,title,activate)
        local button=Instance.new("TextButton")
        button.Name=name
        button.Text=""
        button.Active=true
        Theme.Apply(button)
        rounded(button,8)
        paintIcon(button,art,"WorldInteractions",true)
        button.Parent=background
        button:SetAttribute("Game1InteractionTitle",title)
        button.Activated:Connect(function()
            if background.Visible and button.Visible then activate() end
        end)
        return button
    end
    if showInfo then
        local title=Language.Translate(if socket.Name=="fire_socket" then "hud.campfire" else "action.fireplace")
        infoButton=localIcon("InteractionAction_Info","Fire",title,toggleInfo)
    end
    if showCooking then
        cookingButton=localIcon("InteractionAction_Cooking","Cooking",cookingTitle,openColdCooking)
    end
    layout()
    return gui
end

local function hideSocket(socket: Attachment)
    local gui = visible[socket]
    if gui then gui:Destroy(); visible[socket] = nil end
    visibleSignature[socket] = nil
end

local function renderSocket(socket: Attachment, selected: ProximityPrompt?, statusDock: any, showInfo: boolean)
    local actions = if selected then availableActions(socket, selected) else {}
    if #actions == 0 and not showInfo then hideSocket(socket); return end
    showInfo=showInfo and not hasServerF(actions)
    local primary=actions[1]
    local showCooking=showInfo and primary~=nil and primary.KeyboardKeyCode==Enum.KeyCode.E
        and primary:GetAttribute("Game1WorldInteractionAction")~="cook_menu"
        and FireInfoState.HasColdCooking(socket) and Icons.Has("Fire") and Icons.Has("Cooking")
    local state = signature(actions,showInfo,showCooking)
    if visible[socket] and visibleSignature[socket] == state then return end
    hideSocket(socket)
    visible[socket] = makeGui(socket,actions,statusDock,showInfo,showCooking)
    visibleSignature[socket] = state
end

local function updateCustomPrompt(statusDock: any)
    local custom = SpatialRoot.IsCustom(player)
    local root = SpatialRoot.Get(player)
    local alive = not custom or (player.Character and player.Character:GetAttribute("LifeState") == "Alive")
    local worldOpen=root~=nil and alive and not Modal.IsOpen() and not UiInputGuard.IsWorldSuspended()
    local nextPrompt = if worldOpen and root then nearestCustomPrompt(root) else nil
    if not root or not alive then Registry.Query(nil, "interaction") end
    local anchor = if nextPrompt then nextPrompt.Parent else nil
    local source=if worldOpen then statusDock:ActiveSource("fireplace") else nil
    local infoSocket: Attachment? = nil
    if source and source:IsA("Attachment") and isFireplaceSocket(source) then
        if source:IsDescendantOf(Workspace) and FireInfoState.HasContent(source) then
            infoSocket=source
        else
            -- Drop an empty/unloaded source without waiting for the status presenter.
            statusDock:Forget(source)
        end
    end
    local selectedSocket = if anchor and anchor:IsA("Attachment") then anchor :: Attachment else infoSocket
    for socket in pairs(visible) do
        if socket ~= selectedSocket then hideSocket(socket) end
    end
    if selectedSocket then renderSocket(selectedSocket,nextPrompt,statusDock,selectedSocket==infoSocket) end
end

function Controller.Start()
    if started then return end
    started = true
    local statusDock=InfoDock.Get()
    Language.Changed:Connect(function()
        for socket in pairs(visible) do hideSocket(socket) end
    end)
    UiSettings.Changed:Connect(function()
        -- Recreate only visible panels; keyboard/gameplay authority is unaffected.
        for socket in pairs(visible) do
            hideSocket(socket)
        end
    end)
    local function refreshVisibility()
        updateCustomPrompt(statusDock)
    end
    local playerGui=player:WaitForChild("PlayerGui")
    playerGui:GetAttributeChangedSignal("Game1InventoryInputBlocked"):Connect(refreshVisibility)
    Modal.OnChanged(refreshVisibility)
    Registry.Start(configurePrompt, removePromptView)
    task.spawn(function()
        local remotes = ReplicatedStorage:WaitForChild("Game1Remotes", 15)
        local feedbackRemote = remotes and remotes:WaitForChild("HouseSocketFeedback", 15)
        if not feedbackRemote or not feedbackRemote:IsA("RemoteEvent") then return end
        local gui = Instance.new("ScreenGui")
        gui.Name = "Game1HouseFeedback"
        -- Decorative notification surface. UiInputGuard must not treat its
        -- full-screen transparent host as a world-input blocker (RMB orbit).
        gui:SetAttribute("WorldInputPassthrough", true)
        gui.DisplayOrder = 35
        gui.ResetOnSpawn = false
        gui.Parent = player:WaitForChild("PlayerGui")
        local notification = Instance.new("Frame")
        notification.Name = "NotificationBox"
        notification.AnchorPoint = Vector2.new(0.5, 1)
        notification.BackgroundColor3 = Color3.fromRGB(22, 30, 39)
        notification.BackgroundTransparency = 0.05
        notification.BorderSizePixel = 0
        notification.Visible = false
        notification.Parent = gui
        rounded(notification, 8)
        local message = Instance.new("TextLabel")
        message.Name = "Message"
        message.BackgroundTransparency = 1
        message.TextColor3 = Color3.fromRGB(239, 245, 248)
        message.Font = Enum.Font.GothamMedium
        message.TextWrapped = true
        message.TextXAlignment = Enum.TextXAlignment.Center
        message.Parent = notification
        local revision = 0
        local currentText = ""
        local function applyFeedbackSettings()
            local config = UiSettings.Current().notification
            local padding = tonumber(config.paddingPx) or 5
            local fontPx = tonumber(config.fontPx) or 13
            -- Measure at the configured font so only the content + padding is
            -- painted, not the old permanent 280×42 rectangle.
            local bounds = TextService:GetTextSize(currentText, fontPx, Enum.Font.GothamMedium,
                Vector2.new(430 - 2 * padding, 400))
            notification.Position = UDim2.new(0.5, config.offsetXPx, 0.83, config.offsetYPx)
            notification.Size = UDim2.fromOffset(bounds.X + 2 * padding, bounds.Y + 2 * padding)
            message.Position = UDim2.fromOffset(padding, padding)
            message.Size = UDim2.fromOffset(bounds.X, bounds.Y)
            message.TextSize = fontPx
        end
        applyFeedbackSettings()
        UiSettings.Changed:Connect(applyFeedbackSettings)
        local function showMessage(text: string)
            revision += 1
            local thisRevision = revision
            local floor = string.match(text, "^Лифт · этаж (%d+)$")
            currentText = if floor then Language.Translate("hud.elevator_floor", {floor = floor})
                else Language.FromSource(text)
            message.Text = currentText
            applyFeedbackSettings()
            notification.Visible = true
            task.delay(UiSettings.Current().notification.durationSeconds, function()
                if revision == thisRevision then notification.Visible = false end
            end)
        end
        feedbackRemote.OnClientEvent:Connect(function(payload)
            if typeof(payload) == "string" then
                showMessage(payload)
                return
            end
            if typeof(payload) ~= "table" then return end
            if payload.kind == "meal_ready" then
                ProgressionToast.Show(Language.Translate("hud.meal_ready"),UiSettings.Current().notification.durationSeconds,payload.itemId)
            elseif payload.kind == "all_meals_ready" then
                local text = if Language.Has("hud.all_meals_ready") then Language.Translate("hud.all_meals_ready")
                    elseif Language.Current()=="ru-ru" then "Все блюда готовы!" else "All meals are ready!"
                ProgressionToast.ShowAllMealsReady(text)
            elseif payload.kind == "toast" and typeof(payload.text) == "string" then
                showMessage(payload.text)
            end
        end)
    end)
    -- Ten hertz is sufficient for range/visibility UI. The server still
    -- authoritatively validates E/F actions and player life state.
    local elapsed = 0
    RunService.Heartbeat:Connect(PerformanceProbe.Wrap("World.HouseSockets", function(dt)
        elapsed += dt
        if elapsed < 0.1 then return end
        elapsed = 0
        updateCustomPrompt(statusDock)
    end))
    UserInputService.InputBegan:Connect(function(input, processed)
        if processed or Modal.IsOpen() or UiInputGuard.IsWorldSuspended() or UserInputService:GetFocusedTextBox() then return end
        local key = input.KeyCode.Name
        if key ~= "E" and key ~= "F" then return end
        local fireSource=routedInfoSocket
        if key=="F" and fireSource and toggleFireInfo(fireSource,statusDock) then return end
        local root = SpatialRoot.Get(player)
        if not root then return end
        -- Re-evaluate AIM at key press: a stale 10 Hz badge must not activate
        -- an interaction after the camera turns away.
        local selected = nearestCustomPrompt(root)
        if not selected or not selected:IsDescendantOf(Workspace) then return end
        local definition = definitionFor(selected)
        if not definition then return end
        local socket = selected.Parent
        if not socket or not socket:IsA("Attachment") then return end
        local matching: ProximityPrompt? = nil
        for _, name in {"Game1HouseInteraction", "Game1HouseInteractionAlternate"} do
            local prompt = socket:FindFirstChild(name)
            if prompt and prompt:IsA("ProximityPrompt") and prompt.Parent == selected.Parent
                and prompt.Enabled and prompt.KeyboardKeyCode == input.KeyCode then
                matching = prompt; break
            end
        end
        if not matching or not table.find(availableActions(socket, selected), matching) then return end
        requestAction(matching)
    end)
    -- Both keyboard and touch use the same validated custom action path.

end

return table.freeze(Controller)
