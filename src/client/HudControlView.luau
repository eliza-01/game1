-- Presentation-only sizing of explicitly registered HUD buttons. Never resize a hitbox here.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Options = require(Shared:WaitForChild("GameOptions"))
local Icons = require(script.Parent:WaitForChild("HudIcons"))
local InputMode = require(script.Parent:WaitForChild("UiInputMode"))
local View = {}

local function row(state, touch)
    local mobile = if touch == nil then InputMode.IsTouchLayout() else touch
    local value = Options.HudControlSettings(if mobile then "mobile" else "desktop")[state]
    return if type(value) == "table" then value else {}
end

local function bounded(value, lo, hi)
    return if type(value) == "number" and value >= lo and value <= hi and value % 1 == 0 then value else 0
end

function View.FramePx(state: string, touch: boolean?): number
    return bounded(row(state,touch).framePx,16,144)
end

function View.IconPresentation(state: string, touch: boolean?)
    local data = row(state,touch)
    return bounded(data.iconPct,20,150),
        if type(data.frameEnabled) == "boolean" then data.frameEnabled else nil,
        data.robloxStyle ~= false
end

local function attach(host, state, canvas, glyph, options, originalFill, originalAutoColor)
    local defaultArt = options.iconScale or Icons.NativeScale(state)
    -- Artwork beyond the owner's rectangle is visible but is never a new hit target.
    canvas.ClipsDescendants = false
    canvas:SetAttribute("WorldInputPassthrough",true)
    local restoreClip = host.ClipsDescendants == true
    local framed = options.frame == true
    local function refresh()
        local pct, frameEnabled = View.IconPresentation(state,options.touchOnly)
        framed = options.frame == true
        if options.frame ~= nil then
            if frameEnabled ~= nil then framed = frameEnabled end
            Icons.SetBadgeEnabled(canvas,framed)
            if originalFill ~= nil then
                local hideNative = framed or Icons.NativeScale(state) == 1
                host.BackgroundTransparency = if hideNative then 1 else originalFill
                host.AutoButtonColor = not hideNative and originalAutoColor
            end
        end
        -- Without the removable rim, the glyph fills the fitted button itself.
        -- Keep the saved percentage available for framed mode (and for baked art).
        local art = if options.frame ~= nil and not framed then 1
            elseif pct > 0 then pct/100 elseif framed and options.frame == false then .61 else defaultArt
        if restoreClip then host.ClipsDescendants = art <= 1 end
        if canvas == glyph then
            -- Existing baked frames cannot be separated from their art (Attack / Jump).
            canvas.Size = UDim2.fromScale(art,art)
        else
            glyph.Size = UDim2.fromScale(art,art)
        end
        if options.onFrame then options.onFrame(framed) end
    end
    local modeChanged = if options.touchOnly or options.manualDevice then nil else InputMode.WatchLayout(refresh)
    canvas.Destroying:Once(function()
        if restoreClip then host.ClipsDescendants = true end
        if modeChanged then modeChanged:Disconnect() end
    end)
    refresh()
    return refresh
end

function View.MountBadge(host, state, options)
    local _, canvas, glyph = Icons.MountBadge(host,state,options.color,options.iconScale,false)
    attach(host,state,canvas,glyph,options)
end

function View.Apply(host, state, options)
    if options.frame == nil then
        local _, canvas = Icons.Apply(host,state,options.color,options.iconScale)
        return attach(host,state,canvas,canvas,options)
    else
        local fill, auto = host.BackgroundTransparency, host.AutoButtonColor
        local _, canvas, glyph = Icons.ApplyBadge(host,state,options.color,options.iconScale,false)
        return attach(host,state,canvas,glyph,options,fill,auto)
    end
end

return table.freeze(View)
