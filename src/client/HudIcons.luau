-- Authored gameplay sprites; remaining actions without an authored sprite use the existing glyphs.
-- Only constructed on UI creation.
local Art = require(script.Parent:WaitForChild("HudIconArt"))
local ContentProvider = game:GetService("ContentProvider")
local Registry = Art.Atlas
local warnedRegistry = false
local diagnosticsStarted = false
local readyLogged = false

local function diagnostic()
    if diagnosticsStarted then return end
    diagnosticsStarted = true
    task.delay(8, function()
        if readyLogged then return end
        local ok, status = pcall(function()
            return ContentProvider:GetAssetFetchStatus(Registry.Image)
        end)
        warn("[game1][interface] Gameplay atlas not rendered: " .. Registry.Image
            .. " · fetch=" .. (ok and tostring(status) or "unavailable")
            .. " · verify image moderation/access in Creator Dashboard")
    end)
end

local function bindSprite(image, sprite, state, color)
    -- Retain a readable label until Roblox actually loads the image, not just its ID.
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
    if type(Registry) ~= "table" or type(Registry.Image) ~= "string"
        or not string.match(Registry.Image, "^rbxassetid://[1-9]%d*$") or type(Registry.Sprites) ~= "table" then
        if not warnedRegistry then
            warnedRegistry = true
            warn("[game1][interface] Gameplay atlas data missing/unpublished; check HudIconArt and Control Center")
        end
        return
    end
    local rect = Registry.Sprites[sprite]
    if type(rect) ~= "table" or type(rect[1]) ~= "number" or type(rect[2]) ~= "number"
        or type(rect[3]) ~= "number" or type(rect[4]) ~= "number" then
        warn("[game1][interface] Missing gameplay sprite: " .. sprite)
        return
    end
    image.ImageRectOffset = Vector2.new(rect[1],rect[2])
    image.ImageRectSize = Vector2.new(rect[3],rect[4])
    local connection
    local function loaded()
        if not image.IsLoaded then return end
        if connection then connection:Disconnect(); connection = nil end
        if label.Parent == image then label:Destroy() end
        if not readyLogged then
            readyLogged = true
            print("[game1][interface] Gameplay atlas rendered: " .. Registry.Image)
        end
    end
    connection = image:GetPropertyChangedSignal("IsLoaded"):Connect(loaded)
    image.Image = Registry.Image
    loaded()
    if not readyLogged then diagnostic() end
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
function Icons.Has(state: string): boolean return Sprites[state] ~= nil or (state ~= "Atlas" and Art[state] ~= nil) end
return table.freeze(Icons)
