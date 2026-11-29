-- Authored gameplay sprites; remaining actions without an authored sprite use the existing glyphs.
-- Only constructed on UI creation.
local Art = require(script.Parent:WaitForChild("HudIconArt"))
local ReplicatedStorage = game:GetService("ReplicatedStorage")
-- Optional presentation data must never block Game1Client bootstrap.
local Registry = nil
local pending = setmetatable({}, {__mode = "k"})
local observer = nil
local attempted = nil
local started = false

local function applySprite(image, sprite)
    local rect = Registry.Sprites[sprite]
    if type(rect) ~= "table" or type(rect[1]) ~= "number" or type(rect[2]) ~= "number"
        or type(rect[3]) ~= "number" or type(rect[4]) ~= "number" then
        warn("[game1][interface] Missing gameplay sprite: " .. sprite)
        return false
    end
    image.ImageRectOffset = Vector2.new(rect[1],rect[2])
    image.ImageRectSize = Vector2.new(rect[3],rect[4])
    image.Image = Registry.Image
    local label = image:FindFirstChild("AtlasUnavailable")
    if label then label:Destroy() end
    return true
end

local function findRegistry()
    local shared = ReplicatedStorage:FindFirstChild("Game1Shared")
    local folder = shared and shared:FindFirstChild("interface")
    return folder and folder:FindFirstChild("GameplayIconRegistry")
end

local function resolveRegistry()
    if Registry then return end
    local module = findRegistry()
    if not module or module == attempted then return end
    attempted = module
    local ok, result = pcall(require, module)
    if module ~= attempted or module ~= findRegistry() then return end
    if not ok or type(result) ~= "table" or type(result.Image) ~= "string"
        or not string.match(result.Image, "^rbxassetid://%d+$") or type(result.Sprites) ~= "table" then
        warn("[game1][interface] Gameplay atlas unavailable; verify publication and Rojo sync: " .. tostring(result))
        return
    end
    Registry = result
    if observer then observer:Disconnect(); observer = nil end
    for image, sprite in pairs(pending) do
        if image.Parent then applySprite(image, sprite) end
        pending[image] = nil
    end
end

local function startRegistryObserver()
    if started then return end
    started = true
    -- Subscribe before lookup, so a module replicated just after mounting is not missed.
    observer = ReplicatedStorage.DescendantAdded:Connect(function(instance)
        if instance.Name == "GameplayIconRegistry" then task.defer(resolveRegistry) end
    end)
    task.defer(resolveRegistry)
    task.delay(5, function()
        if not Registry and not attempted then
            warn("[game1][interface] GameplayIconRegistry not replicated; check Rojo sync (gameplay continues)")
        end
    end)
end

local function bindSprite(image, sprite, state, color)
    if Registry and applySprite(image, sprite) then return end
    -- Temporary readable text only; never a second atlas or procedural copy.
    local label = Instance.new("TextLabel")
    label.Name = "AtlasUnavailable"
    label.Active = false
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1,1)
    label.ZIndex = image.ZIndex + 1
    label.Font = Enum.Font.GothamBold
    label.TextScaled = true
    label.TextWrapped = true
    label.TextColor3 = color
    label.Text = state
    label.Parent = image
    if not Registry then
        pending[image] = sprite
        startRegistryObserver()
    end
end
local Sprites = table.freeze({
    Attack = "badge.sword", Jump = "badge.run", Coins = "badge.coins",
    dagger = "slot.dagger", sword = "slot.sword", bigsword = "slot.bigsword", bow = "slot.bow",
    DoorClosed = "badge.door_closed", DoorOpen = "badge.door_open",
    LockClosed = "badge.lock_closed", LockOpen = "badge.lock_open",
})
local Icons = {}
local INK = Color3.fromRGB(244,246,249)
function Icons.Mount(parent: GuiObject, state: string, color: Color3?, scale: number?, position: UDim2?)
    local sprite = Sprites[state]
    local paths = if sprite then nil else assert(Art[state], "Unknown HUD icon: " .. state)
    local old = parent:FindFirstChild("HudIcon")
    if old then old:Destroy() end
    local canvas = Instance.new("Frame")
    canvas.Name = "HudIcon"
    canvas.Active = false
    canvas.BackgroundTransparency = 1
    canvas.AnchorPoint = Vector2.new(.5,.5)
    canvas.Position = position or UDim2.fromScale(.5,.5)
    local size = scale or (if sprite then 1 else .70)
    canvas.Size = UDim2.fromScale(size,size)
    canvas.ZIndex = parent.ZIndex + 1
    local aspect = Instance.new("UIAspectRatioConstraint")
    aspect.AspectRatio = 1
    aspect.AspectType = Enum.AspectType.FitWithinMaxSize
    aspect.Parent = canvas
    canvas.Parent = parent
    if sprite then
        local image = Instance.new("ImageLabel")
        image.Name = "AtlasSprite"
        image.Active = false
        image.BackgroundTransparency = 1
        image.Size = UDim2.fromScale(1,1)
        image.ZIndex = canvas.ZIndex
        image.Image = ""
        image.ScaleType = Enum.ScaleType.Fit
        image.Parent = canvas
        bindSprite(image, sprite, state, color or INK)
        return function(newColor: Color3)
            local label = image:FindFirstChild("AtlasUnavailable")
            if label then label.TextColor3 = newColor end
        end, canvas
    end
    local pieces = {}
    for _, path in ipairs(assert(paths)) do
        for i=1,#path-3,2 do
            local x1,y1,x2,y2=path[i],path[i+1],path[i+2],path[i+3]
            local dx,dy=x2-x1,y2-y1
            local line=Instance.new("Frame")
            line.Active=false
            line.BorderSizePixel=0
            line.AnchorPoint=Vector2.new(.5,.5)
            line.Position=UDim2.fromScale((x1+x2)/48,(y1+y2)/48)
            line.Size=UDim2.fromScale((math.sqrt(dx*dx+dy*dy)+1.1)/24,1.7/24)
            line.Rotation=math.deg(math.atan2(dy,dx))
            line.BackgroundColor3=color or INK
            line.ZIndex=canvas.ZIndex
            line.Parent=canvas
            table.insert(pieces,line)
        end
    end
    return function(newColor: Color3)
        for _, line in ipairs(pieces) do line.BackgroundColor3=newColor end
    end, canvas
end
function Icons.Apply(button: TextButton, state: string, color: Color3?, scale: number?)
    button.Text=""
    if Sprites[state] then button.BackgroundTransparency = 1 end
    return Icons.Mount(button,state,color,scale)
end
function Icons.Has(state: string): boolean return Sprites[state] ~= nil or Art[state] ~= nil end
return table.freeze(Icons)
