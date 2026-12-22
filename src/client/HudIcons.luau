-- Authored gameplay sprites; remaining actions without an authored sprite use the existing glyphs.
-- Only constructed on UI creation.
local Art = require(script.Parent:WaitForChild("HudIconArt"))
local ContentProvider = game:GetService("ContentProvider")
local PressFeedback = require(script.Parent:WaitForChild("HudPressFeedback"))
local Theme = require(script.Parent:WaitForChild("HudButtonTheme"))
local Registry = Art.Atlas
local warnedRegistry = false
local timeoutLogged = {}
local readyLogged = {}
local preloadStarted = {}

-- Preload each used atlas once, without
-- yielding UI construction or depending on the lifetime of the first button.
local function preloadAtlas(id)
    if preloadStarted[id] then return end
    preloadStarted[id] = true
    task.spawn(function()
        local probe = Instance.new("ImageLabel")
        probe.Image = id
        local ok, err = pcall(function()
            ContentProvider:PreloadAsync({probe})
        end)
        probe:Destroy()
        if not ok then
            warn("[game1][interface] Gameplay atlas preload failed: " .. tostring(err))
        end
    end)
end

local function diagnostic(id)
    if timeoutLogged[id] then return end
    timeoutLogged[id] = true
    local ok, status = pcall(function()
        return ContentProvider:GetAssetFetchStatus(id)
    end)
    warn("[game1][interface] Gameplay atlas waiting: " .. id
        .. " · fetch=" .. (ok and tostring(status) or "unavailable")
        .. " · fallback is temporary; verify image moderation/access if it persists")
end

-- Native IsLoaded notifications can be missed. Timeout only changes the
-- presentation, never the readiness contract. A single shared timer slows
-- down after timeout and stops when the last unresolved sprite is removed.
local pending = {}
local checking = false
local function scheduleCheck(delaySeconds)
    if checking or not next(pending) then return end
    checking = true
    task.delay(delaySeconds, function()
        checking = false
        local now = os.clock()
        local fast = false
        for image, state in pairs(pending) do
            if not image.Parent or state.loaded() then
                pending[image] = nil
            elseif state.deadline then
                if now >= state.deadline then
                    state.deadline = nil
                    local fetched, status = pcall(function()
                        return ContentProvider:GetAssetFetchStatus(state.id)
                    end)
                    if fetched and status == Enum.AssetFetchStatus.Success then
                        -- Fetch success can precede ImageLabel.IsLoaded for a
                        -- newly-created atlas slice. Do not hide the image or
                        -- replace it with an empty/late fallback in that gap.
                        image.ImageTransparency = 0
                        local label = image.Parent and image.Parent:FindFirstChild("AtlasUnavailable")
                        if label then label.Visible = false end
                    else
                        state.fallback()
                        diagnostic(state.id)
                    end
                    -- ContentProvider may finish after the first timeout, or
                    -- Roblox may miss IsLoaded notification. Keep polling so
                    -- the temporary text fallback is replaced by the atlas
                    -- sprite as soon as the image becomes available.
                    state.deadline = now + 1
                else
                    fast = true
                end
            end
        end
        scheduleCheck(fast and 0.15 or 1)
    end)
end

local function bindSprite(image, sprite, state, color, binding, transparency, decorative)
    local label
    if not decorative then
        label = Instance.new("TextLabel")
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
        label.Visible = false
        label.Parent = image.Parent
    end
    local function fallback()
        image.ImageTransparency = 1
        if label then label.Visible = true end
    end
    local id = binding and binding.Image or (type(Registry) == "table" and Registry.Image)
    if type(id) ~= "string" or not string.match(id, "^rbxassetid://[1-9]%d*$") then
        fallback()
        if not warnedRegistry then
            warnedRegistry = true
            warn("[game1][interface] Gameplay atlas data missing/unpublished; check HudIconArt and Control Center")
        end
        return
    end
    local rect = binding and binding.Rect or (type(Registry) == "table" and type(Registry.Sprites) == "table" and Registry.Sprites[sprite])
    if type(rect) ~= "table" or type(rect[1]) ~= "number" or type(rect[2]) ~= "number"
        or type(rect[3]) ~= "number" or type(rect[4]) ~= "number" then
        fallback()
        warn("[game1][interface] Missing gameplay sprite: " .. sprite)
        return
    end
    image.ImageRectOffset = Vector2.new(rect[1],rect[2])
    image.ImageRectSize = Vector2.new(rect[3],rect[4])
    local connection
    local function loaded()
        if not image.Parent or not image.IsLoaded then return false end
        pending[image] = nil
        if connection then connection:Disconnect(); connection = nil end
        if label and label.Parent then label:Destroy() end
        image.ImageTransparency = transparency
        if not readyLogged[id] then
            readyLogged[id] = true
            print("[game1][interface] Gameplay atlas rendered: " .. id)
        end
        return true
    end
    connection = image:GetPropertyChangedSignal("IsLoaded"):Connect(loaded)
    image.Destroying:Once(function()
        pending[image] = nil
        if connection then connection:Disconnect(); connection = nil end
        if label and label.Parent then label:Destroy() end
    end)
    image.Image = id
    if not loaded() then
        pending[image] = {loaded = loaded, fallback = fallback, deadline = os.clock() + 8, id = id}
        preloadAtlas(id)
        scheduleCheck(0.15)
    end
end
local Sprites = Art.DefaultSprites
local Bindings = Art.Bindings or {}
-- Existing published art; this launcher needs no new atlas assignment.
local function hasSprite(state)
    return Sprites[state] or (Bindings[state] and state) or (if state=="EmotesToggle" then "button.emotes" else nil)
end
local Icons = {}
-- A status cast may last less than the first image fetch. Warm only assigned
-- status atlases using the same deduplicated loader as all HUD sprites.
function Icons.PreloadStatus()
    for key, binding in pairs(Bindings) do
        if string.sub(key,1,7) == "status." and type(binding.Image) == "string" then
            preloadAtlas(binding.Image)
        end
    end
end
local INK = Color3.fromRGB(244,246,249)
local BADGE_RIM_LAYER, BADGE_GLYPH_LAYER = 1, 2
local function newCanvas(parent: GuiObject, size: number, position: UDim2?, layer: number?)
    local old = parent:FindFirstChild("HudIcon")
    if old then old:Destroy() end
    local canvas = Instance.new("Frame")
    canvas.Name = "HudIcon"
    canvas.Active = false
    canvas.BackgroundTransparency = 1
    canvas.AnchorPoint = Vector2.new(.5,.5)
    canvas.Position = position or UDim2.fromScale(.5,.5)
    canvas.Size = UDim2.fromScale(size,size)
    canvas.ZIndex = parent.ZIndex + (layer or 1)
    local aspect = Instance.new("UIAspectRatioConstraint")
    aspect.AspectRatio = 1
    aspect.AspectType = Enum.AspectType.FitWithinMaxSize
    aspect.Parent = canvas
    canvas.Parent = parent
    return canvas
end

local function newSprite(canvas: Frame, transparency: number?)
    local image = Instance.new("ImageLabel")
    image.Name = "AtlasSprite"
    image.Active = false
    image.BackgroundTransparency = 1
    image.ImageTransparency = transparency or 0
    image.Size = UDim2.fromScale(1,1)
    image.ZIndex = canvas.ZIndex
    image.Image = ""
    image.ScaleType = Enum.ScaleType.Fit
    image.Parent = canvas
    return image
end

local function mount(parent: GuiObject, state: string, color: Color3?, scale: number?, position: UDim2?, transparency: number?, layer: number?)
    local binding = Bindings[state]
    local sprite = hasSprite(state)
    local paths = if sprite then nil else assert(Art[state], "Unknown HUD icon: " .. state)
    local canvas = newCanvas(parent, scale or (if sprite then 1 else .70), position, layer)
    if sprite then
        local image = newSprite(canvas, transparency)
        bindSprite(image, sprite, state, color or INK, binding, transparency or 0)
        return function(newColor: Color3)
            local label = canvas:FindFirstChild("AtlasUnavailable")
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
            line.BackgroundTransparency=transparency or 0
            line.ZIndex=canvas.ZIndex
            line.Parent=canvas
            table.insert(pieces,line)
        end
    end
    return function(newColor: Color3)
        for _, line in ipairs(pieces) do line.BackgroundColor3=newColor end
    end, canvas
end
function Icons.Mount(parent: GuiObject, state: string, color: Color3?, scale: number?, position: UDim2?, transparency: number?)
    return mount(parent,state,color,scale,position,transparency)
end

-- Explicit opt-in; rounding the canvas alone does not round its ImageLabel.
function Icons.RoundAtlasImage(canvas: GuiObject, radiusPx: number): boolean
    local image = canvas:FindFirstChild("AtlasSprite")
    if not image or not image:IsA("ImageLabel") then return false end
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0,radiusPx)
    corner.Parent = image
    return true
end

-- HUD-only decoration. The backing and rim are independent of the item sprite.
function Icons.SetBadgeEnabled(canvas: Frame, enabled: boolean, backgroundOnly: boolean?)
    local backing = enabled or backgroundOnly == true
    local background = canvas:FindFirstChild("BadgeBackground")
    local rim = canvas:FindFirstChild("BadgeRim")
    if backing and not background then
        local plate = Instance.new("Frame")
        plate.Name = "BadgeBackground"
        plate.Active = false
        plate.AnchorPoint = Vector2.new(.5,.5)
        plate.Position = UDim2.fromScale(.5,.5)
        plate.Size = UDim2.fromScale(.73,.73)
        plate.ZIndex = canvas.ZIndex
        Theme.Apply(plate)
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(.5,0)
        corner.Parent = plate
        plate.Parent = canvas
        background = plate
        local rimBinding = Bindings.FrameBadge
        if rimBinding or (Registry and Registry.Sprites and Registry.Sprites["frame.badge"]) then
            local frame = newSprite(canvas)
            frame.Name = "BadgeRim"
            frame.ZIndex = canvas.ZIndex + BADGE_RIM_LAYER
            bindSprite(frame,"frame.badge",nil,nil,rimBinding,0,true)
            rim = frame
        end
    end
    if background then background.Visible = backing end
    if rim then rim.Visible = enabled end
end

function Icons.NativeScale(state: string): number
    return if hasSprite(state) then 1 else .70
end

function Icons.MountBadge(parent: GuiObject, state: string, color: Color3?, iconScale: number?, enabled: boolean?)
    local canvas = newCanvas(parent, 1)
    -- The glyph canvas is a sibling of the rim. Set its layer before mounting the
    -- sprite, fallback or vector strokes so both ZIndex behaviors composite correctly.
    local recolor, glyph = mount(canvas,state,color,iconScale or .61,nil,nil,BADGE_GLYPH_LAYER)
    Icons.SetBadgeEnabled(canvas, enabled ~= false)
    return recolor, canvas, glyph
end

local function clearButtonText(button: TextButton)
    button.Text=""
    button.TextTransparency = 1
    button.TextStrokeTransparency = 1
end

function Icons.Apply(button: TextButton, state: string, color: Color3?, scale: number?)
    clearButtonText(button)
    if hasSprite(state) then
        button.BackgroundTransparency = 1
        button.AutoButtonColor = false
    end
    local recolor, canvas = Icons.Mount(button,state,color,scale)
    PressFeedback.Bind(button, canvas)
    return recolor, canvas
end
function Icons.ApplyBadge(button: TextButton, state: string, color: Color3?, iconScale: number?, enabled: boolean?)
    clearButtonText(button)
    -- The visual badge has its own dark fill; keep the existing hit area unchanged.
    button.BackgroundTransparency = 1
    button.AutoButtonColor = false
    local recolor, canvas, glyph = Icons.MountBadge(button,state,color,iconScale,enabled)
    PressFeedback.Bind(button, canvas)
    return recolor, canvas, glyph
end

function Icons.HasStandalone(state: string): boolean
    return Art.StandaloneBindings ~= nil and Art.StandaloneBindings[state] == true and Bindings[state] ~= nil
end

-- Some legacy controls already own ImageLabels (e.g. the emote list). Keep
-- their renderer and old published slice until a real assignment is exported.
function Icons.ApplyEmoteRegion(image: ImageLabel, state: string?, fallbackOffset: Vector2)
    local binding = state and Bindings[state]
    local rect = binding and binding.Rect
    image.Image = if binding then binding.Image else "rbxassetid://121423610929384"
    image.ImageRectOffset = if rect then Vector2.new(rect[1],rect[2]) else fallbackOffset
    image.ImageRectSize = if rect then Vector2.new(rect[3],rect[4]) else Vector2.new(128,128)
end

function Icons.AtlasStatus()
    local id = type(Registry) == "table" and Registry.Image or ""
    local ok, status = pcall(function() return ContentProvider:GetAssetFetchStatus(id) end)
    local atlases = {}
    local seen = {}
    for _, binding in pairs(Bindings) do
        local other = binding.Image
        if not seen[other] then
            seen[other] = true
            local fetched, value = pcall(function() return ContentProvider:GetAssetFetchStatus(other) end)
            atlases[other] = {rendered=readyLogged[other] == true, fetch=fetched and tostring(value) or "unavailable"}
        end
    end
    return {image=id, rendered=readyLogged[id] == true, fetch=ok and tostring(status) or "unavailable", atlases=atlases}
end
function Icons.Has(state: string): boolean return hasSprite(state) ~= nil or (state ~= "Atlas" and state ~= "DefaultSprites" and state ~= "Bindings" and Art[state] ~= nil) end
return table.freeze(Icons)
