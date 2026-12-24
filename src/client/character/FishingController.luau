-- Client prediction is only an affordance. Server validates every cast.
local Players=game:GetService("Players")
local RS=game:GetService("ReplicatedStorage")
local CAS=game:GetService("ContextActionService")
local UIS=game:GetService("UserInputService")
local Shared=RS:WaitForChild("Game1Shared")
local Fishing=Shared:WaitForChild("fishing")
local Water=require(Fishing.FishingWater)
local Policy=require(Fishing.FishingCatchPolicy)
local Spatial=require(Shared.character.CharacterSpatialRoot)
local Guard=require(script.Parent.Parent.UiInputGuard)
local Mode=require(script.Parent.Parent.UiInputMode)
local Modal=require(script.Parent.Parent.npc.NpcModal)
local Feedback=require(script.Parent.Parent.world.FloatingResourceFeedback)
local function blocked() return Guard.IsWorldSuspended() or Modal.IsOpen() end
local Animation=require(script.Parent.animation.CharacterAnimationController)
local player=Players.LocalPlayer
local Controller={}
local START,STOP="Game1FishingStart","Game1FishingStop"
local PHASE="Game1FishingPhase"
local PRESENTATION="Game1FishingPresentation"
function Controller.Start()
    local remotes=RS:WaitForChild("Game1Remotes",15)
    local remote=remotes and remotes:WaitForChild("FishingAction",8)
    if not remote or not remote:IsA("RemoteEvent") then return end
    remote.OnClientEvent:Connect(function(reason)
        if reason=="rod_required" then Feedback.Notice("Fishing rod required")
        elseif reason=="rod_model_required" then Feedback.Notice("Fishing rod model unavailable")
        elseif reason=="rod_equip_failed" then Feedback.Notice("Could not equip fishing rod")
        elseif reason=="animation_required" then Feedback.Notice("Fishing animations unavailable")
        elseif reason=="water_required" then Feedback.Notice("Face nearby water") end
    end)
    local inventory=remotes:FindFirstChild("GetItemInventory")
    local changes=remotes:FindFirstChild("ItemInventoryChanged")
    if not inventory or not changes then return end
    local rows={}
    local ok,snapshot=pcall(function() return inventory:InvokeServer() end)
    if ok and type(snapshot)=="table" then rows=snapshot.items or {} end
    changes.OnClientEvent:Connect(function(data)
        if type(data)=="table" and type(data.items or data.materials)=="table" then rows=data.items or data.materials end
    end)
    local gui=Instance.new("ScreenGui");gui.Name="Game1FishingAction";gui.ResetOnSpawn=false
    gui.DisplayOrder=20;gui.Parent=player:WaitForChild("PlayerGui")
    local button=Instance.new("TextButton");button.Name="FishingAction";button.AnchorPoint=Vector2.new(1,0.5)
    button.Position=UDim2.fromScale(.75,.3);button.Size=UDim2.fromOffset(132,36)
    button.BackgroundColor3=Color3.fromRGB(25,27,34);button.TextColor3=Color3.fromRGB(233,188,85)
    button.Font=Enum.Font.GothamBold;button.TextSize=14;button.Visible=false;button.Parent=gui
    local corner=Instance.new("UICorner");corner.CornerRadius=UDim.new(0,6);corner.Parent=button
    local outline=Instance.new("UIStroke");outline.Color=Color3.fromRGB(177,139,65);outline.Parent=button
    local action,phaseLink,origin,currentCharacter,lastPhase,preparing,prepared
    local attempted,pendingStart
    local function prepare(actor,requested)
        if requested then pendingStart=actor end
        if preparing==actor then return end
        preparing=actor;attempted=actor
        task.spawn(function()
            local ok=Animation.PrepareFishing(actor)
            if preparing~=actor then return end
            preparing=nil
            local start=pendingStart==actor
            pendingStart=nil
            if not ok then
                if start then Feedback.Notice("Fishing animations unavailable") end
                return
            end
            prepared=actor
            local current=Spatial.Get(player)
            if start and player.Character==actor and action=="start" and not blocked() and not UIS:GetFocusedTextBox()
                and current and current.AssemblyLinearVelocity.Magnitude<=2 and Water.Find(actor,current) then
                remote:FireServer("start",actor)
            end
        end)
    end
    local function activate()
        local actor=player.Character
        if not actor or blocked() or UIS:GetFocusedTextBox() or not action then return false end
        if action=="start" then
            local root=Spatial.Get(player)
            if not root or not Water.Find(actor,root) then return false end
            if prepared~=actor then
                prepare(actor,true)
                return true
            end
        end
        remote:FireServer(action,actor)
        return true
    end
    button.Activated:Connect(activate)
    local function setAction(nextAction)
        if nextAction~="start" then pendingStart=nil end
        if action~=nextAction then
            CAS:UnbindAction(START);CAS:UnbindAction(STOP)
            action=nextAction
            if action then
                local isStart=action=="start"
                CAS:BindActionAtPriority(if isStart then START else STOP,function(_,state)
                    if state==Enum.UserInputState.Begin then return if activate() then Enum.ContextActionResult.Sink else Enum.ContextActionResult.Pass end
                    return Enum.ContextActionResult.Pass
                end,false,Enum.ContextActionPriority.High.Value+10,if isStart then Enum.KeyCode.E else Enum.KeyCode.F)
            end
        end
        button.Visible=action~=nil and not blocked()
        button.Text=if action=="stop" then (if Mode.IsTouchLayout() then "Stop fishing" else "F  Stop fishing") else (if Mode.IsTouchLayout() then "Fish" else "E  Fish")
    end
    local function bind(actor)
        if phaseLink then phaseLink:Disconnect();phaseLink=nil end
        currentCharacter=actor;origin=nil;lastPhase=nil;preparing=nil;prepared=nil;attempted=nil;pendingStart=nil
        if actor then
            local function changed()
                if currentCharacter~=actor then return end
                local presentation=actor:GetAttribute(PRESENTATION)
                if presentation~=lastPhase then
                    lastPhase=presentation
                    local phase,variant=nil,nil
                    if type(presentation)=="string" then phase,variant=presentation:match("^(%a+)|(%d+)$") end
                    Animation.PlayFishing(actor,phase,tonumber(variant))
                end
                if presentation and not origin then local root=Spatial.Get(player);origin=root and root.Position end
                if not presentation then origin=nil end
            end
            phaseLink=actor:GetAttributeChangedSignal(PRESENTATION):Connect(changed);changed()
        end
    end
    player.CharacterAdded:Connect(bind)
    player.CharacterRemoving:Connect(function(actor) if actor==currentCharacter then bind(nil);setAction(nil) end end)
    bind(player.Character)
    task.spawn(function()
        while gui.Parent do
            local actor=player.Character
            local root=actor and Spatial.Get(player)
            local phase=actor and actor:GetAttribute(PHASE)
            if root and phase then
                if origin and (root.Position-origin).Magnitude>1.5 then remote:FireServer("stop",actor) end
                setAction("stop")
            elseif actor and root and actor:GetAttribute("CustomCharacter")==true and not blocked()
                and Policy.BestRod(rows,tonumber(actor:GetAttribute("Level")) or 1)
                and root.AssemblyLinearVelocity.Magnitude<=2 and Water.Find(actor,root) then
                setAction("start")
                -- Warm only for an eligible fishing player near water. A failed
                -- warm is retried on explicit input, never in the polling loop.
                if attempted~=actor then prepare(actor,false) end
            else setAction(nil) end
            task.wait(.35)
        end
        CAS:UnbindAction(START);CAS:UnbindAction(STOP)
    end)
end
return table.freeze(Controller)
