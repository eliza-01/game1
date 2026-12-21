--!strict
-- The optional weapon picker publishes only its live occupied rectangles.
-- No inventory mode, gameplay permission, or presentation is owned here.
local Bounds = {}
local mounts: {[TextButton]: ScreenGui} = {}
local changed = Instance.new("BindableEvent")
local pending=false

local function invalidate()
    if pending then return end
    pending=true
    task.defer(function()
        pending=false
        changed:Fire()
    end)
end

function Bounds.Observe(gui: ScreenGui, buttons: {[string]: TextButton})
    local signals: {RBXScriptConnection} = {}
    local function watch(object: Instance, property: string)
        table.insert(signals,object:GetPropertyChangedSignal(property):Connect(invalidate))
    end
    watch(gui,"Enabled")
    watch(gui,"Parent")
    for _,button in pairs(buttons) do
        mounts[button]=gui
        watch(button,"AbsolutePosition")
        watch(button,"AbsoluteSize")
        watch(button,"Visible")
        watch(button,"Parent")
    end
    gui.Destroying:Once(function()
        for _,connection in ipairs(signals) do connection:Disconnect() end
        for _,button in pairs(buttons) do mounts[button]=nil end
        invalidate()
    end)
    invalidate()
end

function Bounds.Current(origin: Vector2,width: number,height: number)
    local result={}
    for button,gui in pairs(mounts) do
        if gui.Parent and gui.Enabled and button.Parent==gui and button.Visible then
            local at,size=button.AbsolutePosition-origin,button.AbsoluteSize
            local l,t=math.max(0,at.X),math.max(0,at.Y)
            local r,b=math.min(width,at.X+size.X),math.min(height,at.Y+size.Y)
            if r>l and b>t then table.insert(result,{x=width-r,y=height-b,w=r-l,h=b-t}) end
        end
    end
    return result
end

Bounds.Changed=changed.Event
return table.freeze(Bounds)
