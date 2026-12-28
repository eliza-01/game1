-- Gesture routing only. Custom physics, camera orbit and attacks retain their owners.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local UiInputGuard = require(script.Parent.Parent:WaitForChild("UiInputGuard"))
local GameOptions = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared"):WaitForChild("GameOptions"))
local Workspace = game:GetService("Workspace")
local Mobile = script.Parent:WaitForChild("mobile")
local View = require(Mobile:WaitForChild("MobileControlsView"))
local ActionTouches = require(Mobile:WaitForChild("MobileActionTouches"))
local ActionRegistry = require(Mobile:WaitForChild("MobileActionRegistry"))

local MobileInputController = {}
local started = false
local DEADZONE = 0.12
local LOOK_INTENT_PIXELS = 8

local function getTouchPosition(input: InputObject): Vector2
    return Vector2.new(input.Position.X, input.Position.Y)
end

function MobileInputController.Start(movementController: any, cameraController: any, attackController: any)
    if started or not UserInputService.TouchEnabled then return end
    started = true
    local player = Players.LocalPlayer
    local playerGui = player:WaitForChild("PlayerGui")
    local view = View.Create(playerGui)
    local gui = view.gui
    local actions = ActionTouches.New()
    local automatic = false
    local left = {input = nil :: InputObject?, center = Vector2.zero, axis = Vector2.zero, committed = false}
    local lookFingers: {InputObject} = {}
    local lookPositions: {[InputObject]: Vector2} = {}
    local lookTravel: {[InputObject]: number} = {}
    local pinchExcluded: {[InputObject]: boolean} = {}
    local pinchZone = GameOptions.MobilePinchZoneRightPercent()
    local function inPinchZone(position: Vector2): boolean
        if pinchZone <= 0 then return false end
        local camera = Workspace.CurrentCamera
        local width = camera and camera.ViewportSize.X or gui.AbsoluteSize.X
        local x = if camera then position.X else position.X - gui.AbsolutePosition.X
        return width > 0 and x >= width * (100 - pinchZone) / 100 and x <= width
    end
    local cancellation: {[InputObject]: RBXScriptConnection} = {}
    local pinchGap: number? = nil
    local nativePinchScale: number? = nil
    local pinchLocked = false
    local menuOpen = GuiService.MenuIsOpen
    local character: Model? = nil
    local characterConnections: {RBXScriptConnection} = {}

    local function disconnectTouch(input: InputObject)
        local connection = cancellation[input]
        if connection then connection:Disconnect(); cancellation[input] = nil end
    end

    local function releaseStick()
        left.input = nil
        left.axis = Vector2.zero
        left.committed = false
        view.RestStick()
        movementController.SetTouchMovement(Vector2.zero, false)
    end

    local function setAutomatic(enabled: boolean)
        -- User tap starts/stops the combat target and repeat intent together.
        -- Manual movement leaves the intent enabled; it only owns locomotion.
        if enabled ~= (cameraController.AutoAimTarget() ~= nil) then
            cameraController.ToggleAutoAim()
        end
        automatic = attackController.SetAutomaticAttack(enabled)
        view.SetAutomatic(automatic)
    end
    attackController.AutomaticAttackChanged(function(enabled)
        automatic = enabled
        view.SetAutomatic(enabled)
    end)

    local function resetTouch()
        for input, connection in cancellation do
            connection:Disconnect()
            cancellation[input] = nil
        end
        releaseStick()
        actions.Clear()
        attackController.SetAttackHeld("touch", false)
        movementController.SetTouchJumpHeld(false)
        setAutomatic(false)
        table.clear(lookFingers)
        table.clear(lookPositions)
        table.clear(lookTravel)
        table.clear(pinchExcluded)
        pinchGap = nil
        nativePinchScale = nil
        pinchLocked = false
    end

    local function inputAvailable(): boolean
        return character ~= nil and character.Parent ~= nil
            and not menuOpen and not UiInputGuard.IsWorldSuspended() and UserInputService:GetFocusedTextBox() == nil
    end

    local function active(): boolean
        return inputAvailable() and character:GetAttribute("LifeState") == "Alive"
    end

    -- Death disables gameplay, not free-look around the corpse.
    local function cameraActive(): boolean
        if not inputAvailable() then return false end
        local life = character:GetAttribute("LifeState")
        return life == "Alive" or life == "Dying" or life == "DeathIdle" or life == "Dead"
    end

    local function refreshVisibility()
        local enabled = active()
        -- Cancel held gameplay on the death edge, but preserve a new camera
        -- gesture across Dying -> DeathIdle. Modal UI still cancels everything.
        if (gui.Enabled and not enabled) or not cameraActive() then resetTouch() end
        gui.Enabled = enabled
    end

    local function bindCharacter(model: Model?)
        resetTouch()
        for _, connection in characterConnections do connection:Disconnect() end
        table.clear(characterConnections)
        character = model
        if model then
            table.insert(characterConnections, model:GetAttributeChangedSignal("LifeState"):Connect(refreshVisibility))
        end
        refreshVisibility()
    end

    local function relayout()
        -- Insets or rotation can invalidate a finger's original coordinate system.
        resetTouch()
        view.Layout()
    end
    playerGui:GetAttributeChangedSignal("Game1CharacterSceneInputBlocked"):Connect(refreshVisibility)
    playerGui:GetAttributeChangedSignal("Game1SettingsInputBlocked"):Connect(refreshVisibility)
    playerGui:GetAttributeChangedSignal("Game1InventoryInputBlocked"):Connect(refreshVisibility)
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)
    gui:GetPropertyChangedSignal("AbsolutePosition"):Connect(relayout)
    player.CharacterAdded:Connect(bindCharacter)
    player.CharacterRemoving:Connect(function(model)
        if model == character then bindCharacter(nil) end
    end)
    bindCharacter(player.Character)

    local function gapBetweenLookFingers(): number?
        if #lookFingers ~= 2 then return nil end
        return (lookPositions[lookFingers[1]] - lookPositions[lookFingers[2]]).Magnitude
    end

    local function moveStick(input: InputObject)
        local delta = getTouchPosition(input) - left.center
        local magnitude = delta.Magnitude
        local normalized = if magnitude > view.radius then delta.Unit else delta / view.radius
        local strength = math.clamp((normalized.Magnitude - DEADZONE) / (1 - DEADZONE), 0, 1)
        local axis = if strength > 0 then Vector2.new(normalized.X, -normalized.Y).Unit * strength else Vector2.zero
        local thumbTravel = view.left.pad.Size.X.Offset * 0.27
        view.left.thumb.Position = UDim2.new(0.5, normalized.X * thumbTravel, 0.5, normalized.Y * thumbTravel)
        if strength > 0 then left.committed = true end
        if axis ~= left.axis then
            left.axis = axis
            movementController.SetTouchMovement(left.axis, true)
        end
    end

    local function endTouch(input: InputObject, cancelled: boolean?)
        disconnectTouch(input)
        pinchExcluded[input] = nil
        local kind, tap, onTap = actions.Finish(input)
        if kind then
            if kind == "Attack" then attackController.SetAttackHeld("touch", actions.Held(kind)) end
            if kind == "Jump" then movementController.SetTouchJumpHeld(actions.Held(kind)) end
            if onTap and tap and not cancelled and active() then onTap() end
            return
        end
        if input == left.input then releaseStick(); return end
        if not lookPositions[input] then return end
        lookPositions[input] = nil
        lookTravel[input] = nil
        local index = table.find(lookFingers, input)
        if index then table.remove(lookFingers, index) end
        -- The survivor of a pinch is not a new drag gesture.
        if #lookFingers == 0 then
            pinchLocked = false
            pinchGap = nil
            nativePinchScale = nil
        elseif #lookFingers < 2 then
            pinchGap = nil
        end
    end

    local function watchCancellation(input: InputObject)
        if cancellation[input] then return end
        cancellation[input] = input:GetPropertyChangedSignal("UserInputState"):Connect(function()
            if input.UserInputState == Enum.UserInputState.Cancel then endTouch(input, true) end
        end)
    end

    local function addLookFinger(input: InputObject, position: Vector2)
        table.insert(lookFingers, input)
        lookPositions[input] = position
        lookTravel[input] = 0
        if not cancellation[input] then watchCancellation(input) end
        if #lookFingers == 2 then
            pinchLocked = true
            nativePinchScale = nil -- raw pair wins over native gesture events
            pinchGap = gapBetweenLookFingers()
        end
    end

    UserInputService.TouchStarted:Connect(function(input: InputObject, gameProcessed: boolean)
        if actions.Has(input) or not cameraActive() or UiInputGuard.BlocksWorldInput(input, gameProcessed) then return end
        local position = getTouchPosition(input)
        local gameplay = active()
        local point = position - gui.AbsolutePosition
        local size = gui.AbsoluteSize
        if gameplay and (point.X < 0 or point.Y < 0 or point.X > size.X or point.Y > size.Y) then return end
        if input == left.input or lookPositions[input] or pinchExcluded[input] then return end
        local moveZone = gameplay and view.IsMoveZone(point.X, point.Y, size.X, size.Y)
        local eligible = inPinchZone(position)
        if not eligible then
            pinchExcluded[input] = true
            watchCancellation(input)
        end
        -- Both contacts must originate in the configured region. A provisional
        -- stick there can become pinch, but a reserved left contact never can.
        if eligible and not pinchLocked and left.input and not left.committed and #lookFingers == 0
            and inPinchZone(left.center) then
            local first = left.input
            local firstPosition = getTouchPosition(first)
            releaseStick()
            addLookFinger(first, firstPosition)
            addLookFinger(input, position)
            return
        end
        if eligible and not pinchLocked and #lookFingers == 1 and not left.input
            and not pinchExcluded[lookFingers[1]]
            and (not moveZone or (lookTravel[lookFingers[1]] or 0) <= LOOK_INTENT_PIXELS) then
            addLookFinger(input, position)
            return
        end
        -- The hidden gameplay GUI must not reserve a movement zone after death.
        if moveZone then
            if left.input or pinchLocked then return end
            left.input = input
            left.center = position
            left.committed = false
            view.BeginStick(position)
            movementController.SetTouchMovement(left.axis, true)
            watchCancellation(input)
        elseif not pinchLocked and #lookFingers == 0 then
            addLookFinger(input, position)
        end
    end)

    UserInputService.TouchMoved:Connect(function(input: InputObject)
        if input == left.input then moveStick(input); return end
        if actions.Has(input) then
            local delta = actions.Move(input, getTouchPosition(input))
            -- An independent free-look finger wins; held action fingers never pinch.
            if delta and #lookFingers == 0 and delta.Magnitude > 0 then cameraController.RotateTouch(delta) end
            return
        end
        local previous = lookPositions[input]
        if not previous then return end
        local current = getTouchPosition(input)
        if current == previous then return end
        lookPositions[input] = current
        lookTravel[input] = (lookTravel[input] or 0) + (current - previous).Magnitude
        if #lookFingers == 1 and not pinchLocked then
            cameraController.RotateTouch(current - previous)
        elseif #lookFingers == 2 then
            local currentGap = gapBetweenLookFingers()
            if pinchGap and currentGap then cameraController.PinchZoom(pinchGap, currentGap) end
            pinchGap = currentGap
        end
    end)
    -- Native pinch is a fallback on real touch devices and Simulator when
    -- the engine reports a gesture instead of a raw pair. Never apply both.
    UserInputService.TouchPinch:Connect(function(positions,scale,_,state,_processed)
        if state==Enum.UserInputState.End or state==Enum.UserInputState.Cancel then
            nativePinchScale=nil
            if #lookFingers==0 then pinchLocked=false end
            return
        end
        if #lookFingers>=2 or left.input or next(pinchExcluded)~=nil
            or actions.Held("Attack") or actions.Held("Jump")
            or actions.Held("Aim") or not cameraActive()
            or type(scale)~="number" or scale<=0 or scale~=scale or scale==math.huge then
            nativePinchScale=nil
            return
        end
        if state==Enum.UserInputState.Begin then
            nativePinchScale=nil
            -- On a phone the mouse location is meaningless: use each actual
            -- contact position, not the current position of a mouse cursor.
            if type(positions)=="table" and #positions>=2 then
                for _,position in ipairs(positions) do
                    if not inPinchZone(position) or UiInputGuard.BlocksWorldInput({UserInputType=Enum.UserInputType.Touch,Position=position},false) then return end
                end
            elseif not RunService:IsStudio() or not inPinchZone(UserInputService:GetMouseLocation()) or UiInputGuard.BlocksWorldInput(nil,false) then
                return
            end
            nativePinchScale=scale
            if #lookFingers==1 then pinchLocked=true end
            return
        end
        local previous=nativePinchScale
        if state==Enum.UserInputState.Change and previous then
            nativePinchScale=scale
            local ratio=math.clamp(previous/scale,.7,1.4)
            cameraController.PinchZoom(100*ratio,100)
            if #lookFingers==1 then pinchLocked=true end
        end
    end)
    UserInputService.TouchEnded:Connect(function(input) endTouch(input, false) end)
    UserInputService.WindowFocusReleased:Connect(resetTouch)
    UserInputService.TextBoxFocused:Connect(refreshVisibility)
    UserInputService.TextBoxFocusReleased:Connect(refreshVisibility)
    GuiService.MenuOpened:Connect(function() menuOpen = true; refreshVisibility() end)
    GuiService.MenuClosed:Connect(function() menuOpen = false; refreshVisibility() end)

    ActionRegistry.SetListener(function(input, kind, onTap)
        if not active() or input.UserInputState ~= Enum.UserInputState.Begin then return false end
        -- A finger owns the gesture it started. Crossing an action surface
        -- must not cancel movement/free-look or synthesize an attack press.
        if input == left.input or lookPositions[input] or pinchExcluded[input] then return false end
        if not actions.Begin(input, kind, getTouchPosition(input), onTap) then return true end
        watchCancellation(input)
        if kind == "Jump" then
            movementController.SetTouchJumpHeld(true)
            movementController.RequestJump()
        elseif kind == "Attack" then
            attackController.SetAttackHeld("touch", true)
            attackController.RequestAttack()
        end
        return true
    end)
    ActionRegistry.Register(view.jump, "Jump")
    ActionRegistry.Register(view.attack, "Attack")
    ActionRegistry.Register(view.aim, "Aim", function()
        if active() then setAutomatic(not (automatic or cameraController.AutoAimTarget() ~= nil)) end
    end)
    view.SetAim(cameraController.AutoAimTarget())
    cameraController.AutoAimChanged(view.SetAim)
end

return MobileInputController
