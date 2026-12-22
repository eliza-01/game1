--!strict
-- A transient, non-interactive cast timer for the local player.
local TweenService = game:GetService("TweenService")
local SpatialRoot = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("character"):WaitForChild("CharacterSpatialRoot"))

local View = {}

local function findAnchor(player: Player, actor: Model): (Instance?, number)
    if SpatialRoot.IsCustom(player) then
        local carrier = actor:FindFirstChild("rig_carrier", true)
        local head = carrier and carrier:FindFirstChild("head", true)
        if head and head:IsA("Bone") then return head, 1.35 end
    end
    local head = actor:FindFirstChild("Head")
    if head and head:IsA("BasePart") then return head, head.Size.Y * 0.5 + 1.15 end
    local root = SpatialRoot.Get(player)
    if root then return root, math.max(3.65, root.Size.Y * 0.5 + 2.55) end
    return nil, 0
end

function View.Play(player: Player, actor: Model, durationMs: number): (() -> ())?
    if actor ~= player.Character then return nil end
    local playerGui = player:FindFirstChildOfClass("PlayerGui")
    local anchor, offset = findAnchor(player, actor)
    if not playerGui or not anchor then return nil end

    local gui = Instance.new("BillboardGui")
    gui.Name = "Game1SkillCastProgress"
    gui.Adornee = anchor
    gui.Size = UDim2.fromOffset(76, 5)
    gui.StudsOffsetWorldSpace = Vector3.new(0, offset, 0)
    gui.AlwaysOnTop = true
    gui.LightInfluence = 0
    gui.Active = false
    gui:SetAttribute("WorldInputPassthrough", true)

    local track = Instance.new("Frame")
    track.Name = "Track"
    track.Size = UDim2.fromScale(1, 1)
    track.BackgroundColor3 = Color3.fromRGB(20, 33, 54)
    track.BorderSizePixel = 0
    track.Parent = gui
    local trackCorner = Instance.new("UICorner")
    trackCorner.CornerRadius = UDim.new(0.5, 0)
    trackCorner.Parent = track

    local fill = Instance.new("Frame")
    fill.Name = "Remaining"
    fill.AnchorPoint = Vector2.zero
    fill.Position = UDim2.fromScale(0, 0)
    fill.Size = UDim2.fromScale(1, 1)
    fill.BackgroundColor3 = Color3.fromRGB(76, 174, 255)
    fill.BorderSizePixel = 0
    fill.Parent = track
    local fillCorner = Instance.new("UICorner")
    fillCorner.CornerRadius = UDim.new(0.5, 0)
    fillCorner.Parent = fill

    -- The local tween needs no server-clock sample or per-frame Lua update.
    local tween = TweenService:Create(fill, TweenInfo.new(durationMs / 1000, Enum.EasingStyle.Linear), {
        Size = UDim2.fromScale(0, 1),
    })
    local completed: RBXScriptConnection?
    local stopped = false
    local function stop()
        if stopped then return end
        stopped = true
        if completed then completed:Disconnect() end
        tween:Cancel()
        gui:Destroy()
    end
    completed = tween.Completed:Once(stop)
    gui.Parent = playerGui
    tween:Play()
    return stop
end

return table.freeze(View)
