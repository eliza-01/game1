-- NPC-only presentation of the engine-owned ProximityPrompt. No new remote,
-- raycast, distance authority or keyboard binding.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Prompts = game:GetService("ProximityPromptService")
local Collection = game:GetService("CollectionService")
local Input = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Shared = ReplicatedStorage:WaitForChild("Game1Shared")
local Contract = require(Shared:WaitForChild("npc"):WaitForChild("NpcInteractionPresentation"))
local Locale = require(script.Parent:WaitForChild("NpcPromptLocalization"))
local View = require(script.Parent:WaitForChild("NpcPromptView"))
local Modal = require(script.Parent:WaitForChild("NpcModal"))
local Mode = require(script.Parent.Parent:WaitForChild("UiInputMode"))
local Guard = require(script.Parent.Parent:WaitForChild("UiInputGuard"))
local Controller = {}
local started = false
local TAP_TRAVEL = 9 -- pixels; a drag isn't an NPC interaction
local TAP_WALK = 0.85 -- studs; don't treat a moving stick/touch combo as a stationary tap

local function ours(prompt)
    -- Accept its server signature as well as the tag if streaming delivered
    -- the instance/attributes before the CollectionService tag.
    return prompt.Style==Enum.ProximityPromptStyle.Custom and (Collection:HasTag(prompt,Contract.PromptTag)
        or (prompt.Name==Contract.PromptName and type(prompt:GetAttribute("NpcDisplayNameKey"))=="string"))
end

function Controller.Start()
    if started then return end
    started=true
    Locale.Start()
    local player = Players.LocalPlayer
    local playerGui = player:WaitForChild("PlayerGui")
    local view = View.Create(playerGui)
    local shown, active, gesture, character, life = {}, nil, nil, nil, nil
    local serial=0

    local function canShow()
        return character~=nil and character==player.Character and character:GetAttribute("LifeState")=="Alive"
            and not Modal.IsOpen() and not Guard.IsWorldSuspended() and not GuiService.MenuIsOpen
    end
    local function release()
        local press=gesture
        gesture=nil
        if press and press.nativeHold and press.prompt.Parent then press.prompt:InputHoldEnd() end
    end
    local function samePointer(first, last)
        return first==last or (first.UserInputType==Enum.UserInputType.MouseButton1 and
            last.UserInputType==first.UserInputType)
    end
    local function point(input)
        return Vector2.new(input.Position.X,input.Position.Y)
    end
    local function moved(press,input)
        if (point(input)-press.origin).Magnitude>=TAP_TRAVEL then return true end
        local root=press.root
        return press.walkOrigin~=nil and root.Parent~=nil
            and (root.Position-press.walkOrigin).Magnitude>=TAP_WALK
    end
    local function hint(prompt,source)
        local preference=Input.PreferredInput
        local gamepad=preference==Enum.PreferredInput.Gamepad or preference==Enum.PreferredInput.MicroGamepad
            or (preference==nil and source==Enum.ProximityPromptInputType.Gamepad)
        if not gamepad and (Mode.IsTouchLayout() or (Input.TouchEnabled and preference==Enum.PreferredInput.Touch)
            or (preference==nil and source==Enum.ProximityPromptInputType.Touch)) then return "" end
        local code=if gamepad then prompt.GamepadKeyCode else prompt.KeyboardKeyCode
        if code==Enum.KeyCode.Unknown then return "" end
        local name=Input:GetStringForKeyCode(code)
        return if name~="" then name else (if gamepad then (code.Name:gsub("^Button","")) else code.Name)
    end
    local function paint()
        local record=active and shown[active]
        if not record then view.Show(nil,"","","");return end
        local verb, name = Locale.Labels(active)
        view.Show(active.Parent,verb,name,hint(active,record.source),Mode.IsTouchLayout())
    end
    local function selectPrompt()
        local winner, distance, ordinal = nil, math.huge, math.huge
        if canShow() then
            local root=character:FindFirstChild("RootCollider")
            for prompt, data in pairs(shown) do
                local anchor=prompt.Parent
                if prompt.Enabled and anchor then
                    local cost=if root and anchor:IsA("BasePart") then (anchor.Position-root.Position).Magnitude else 0
                    if cost<distance or (cost==distance and data.order<ordinal) then
                        winner,distance,ordinal=prompt,cost,data.order
                    end
                end
            end
        end
        if winner~=active then
            release()
            view.Hold(nil)
            active=winner
        end
        paint()
    end
    local function forget(prompt)
        local record=shown[prompt]
        if not record then return end
        for _, connection in ipairs(record.connections) do connection:Disconnect() end
        shown[prompt]=nil
        selectPrompt()
    end
    Prompts.PromptShown:Connect(function(prompt,source)
        if not ours(prompt) then return end
        local record=shown[prompt]
        if record then
            record.source=source
        else
            serial+=1
            local connections={}
            shown[prompt]={order=serial,source=source,connections=connections}
            for _, name in ipairs({"ActionText","ObjectText","KeyboardKeyCode","GamepadKeyCode"}) do
                table.insert(connections,prompt:GetPropertyChangedSignal(name):Connect(function()
                    if active==prompt then paint() end
                end))
            end
            table.insert(connections,prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
                if not prompt.Enabled then forget(prompt) end
            end))
            table.insert(connections,prompt.Destroying:Connect(function() forget(prompt) end))
        end
        selectPrompt()
    end)
    Prompts.PromptHidden:Connect(forget)
    Collection:GetInstanceRemovedSignal(Contract.PromptTag):Connect(forget)

    view.Button.InputBegan:Connect(function(input)
        local kind=input.UserInputType
        if gesture or not canShow() or not active or not active.Enabled or not active.Parent
            or Input:GetFocusedTextBox() or (kind~=Enum.UserInputType.Touch and
                (kind~=Enum.UserInputType.MouseButton1 or not active.ClickablePrompt)) then return end
        local root=if kind==Enum.UserInputType.Touch then character:FindFirstChild("RootCollider") else nil
        local nativeHold=active.HoldDuration>0
        gesture={prompt=active,input=input,origin=point(input),nativeHold=nativeHold,root=root,
            walkOrigin=if root and root:IsA("BasePart") then root.Position else nil}
        -- Ordinary NPCs are instant prompts: do not activate them on pointer
        -- down. Genuine authored holds still use the native hold timer.
        if nativeHold then active:InputHoldBegin() end
    end)
    Input.InputChanged:Connect(function(input)
        local press=gesture
        if not press then return end
        local tracking=if press.input.UserInputType==Enum.UserInputType.Touch then input==press.input
            else input.UserInputType==Enum.UserInputType.MouseMovement
        if tracking and moved(press,input) then release() end
    end)
    view.Button.Activated:Connect(function(input)
        local press=gesture
        if not press or press.nativeHold or not input or not samePointer(press.input,input) then return end
        release()
        local prompt=press.prompt
        if input.UserInputState==Enum.UserInputState.Cancel or not canShow() or active~=prompt
            or not prompt.Enabled or not prompt.Parent or moved(press,input) then return end
        -- Roblox also validates that a GuiButton activation was released on
        -- the button. Submit that tap through the same authoritative prompt.
        prompt:InputHoldBegin()
        if prompt.Parent then prompt:InputHoldEnd() end
    end)
    Input.InputEnded:Connect(function(input)
        local press=gesture
        if not press or not samePointer(press.input,input) then return end
        if press.nativeHold or input.UserInputState==Enum.UserInputState.Cancel or moved(press,input) then
            release()
        else
            -- InputEnded and Activated are delivered for the same release;
            -- an off-button release gets cleanup, not a native activation.
            task.defer(function() if gesture==press then release() end end)
        end
    end)
    Input.WindowFocusReleased:Connect(function() release();view.Hold(nil) end)
    Prompts.PromptButtonHoldBegan:Connect(function(prompt,who)
        if active==prompt and (who==nil or who==player) then view.Hold(prompt.HoldDuration) end
    end)
    Prompts.PromptButtonHoldEnded:Connect(function(prompt,who)
        if active==prompt and (who==nil or who==player) then view.Hold(nil) end
    end)
    local function bindCharacter(nextCharacter)
        if life then life:Disconnect();life=nil end
        character=nextCharacter
        local oldShown=shown
        shown={}
        for _, record in pairs(oldShown) do
            for _, connection in ipairs(record.connections) do connection:Disconnect() end
        end
        if character then life=character:GetAttributeChangedSignal("LifeState"):Connect(selectPrompt) end
        selectPrompt()
    end
    player.CharacterAdded:Connect(bindCharacter)
    player.CharacterRemoving:Connect(function(old) if character==old then bindCharacter(nil) end end)
    Input:GetPropertyChangedSignal("PreferredInput"):Connect(paint)
    Mode.WatchLayout(paint)
    for _, name in ipairs({"Game1CharacterSceneInputBlocked","Game1InventoryInputBlocked","Game1SettingsInputBlocked"}) do
        playerGui:GetAttributeChangedSignal(name):Connect(selectPrompt)
    end
    GuiService:GetPropertyChangedSignal("MenuIsOpen"):Connect(selectPrompt)
    Modal.OnChanged(selectPrompt)
    bindCharacter(player.Character)
end

return table.freeze(Controller)
