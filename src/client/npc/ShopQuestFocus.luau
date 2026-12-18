-- A visual guide scoped to one shop window, never an input or purchase gate.
local TweenService = game:GetService("TweenService")
local Focus = {}

function Focus.Create(gui, targets, accent)
    if type(targets)~="table" or next(targets)==nil then return nil end
    local remaining = {}
    for key, goal in pairs(targets) do
        if type(key)=="string" and type(goal)=="string" and goal~="" then remaining[key]=goal end
    end
    if next(remaining)==nil then return nil end

    local layers, pulses = {}, {}
    local driver = Instance.new("NumberValue")
    driver.Value = .60
    driver.Name = "QuestPulsePhase"
    driver.Parent = gui
    local blink = TweenService:Create(driver,TweenInfo.new(.68,Enum.EasingStyle.Sine,Enum.EasingDirection.InOut,-1,true),{Value=.06})
    local signal = driver.Changed:Connect(function(value)
        for stroke in pairs(pulses) do stroke.Transparency=value end
    end)
    local ticking=false
    local function tick()
        local needed=next(pulses)~=nil
        if ticking==needed then return end
        ticking=needed
        if needed then blink:Play() else blink:Cancel() end
    end
    local self = {}
    function self.HasTargets() return next(remaining)~=nil end
    function self.IsGoal(recipe) return recipe and remaining[recipe.offerKey]~=nil end
    function self.PageHasGoal(page)
        if not page then return false end
        for _, recipe in ipairs(page.recipes or {}) do if self.IsGoal(recipe) then return true end end
        return false
    end
    function self.Purchased(offerKey)
        local goal=remaining[offerKey]
        if not goal then return end
        for key, slug in pairs(remaining) do
            if slug==goal then remaining[key]=nil end
        end
    end
    function self.End()
        table.clear(remaining)
    end
    function self.Forget(button)
        local decoration=layers[button]
        if decoration then
            pulses[decoration.stroke]=nil
            layers[button]=nil
        end
    end
    function self.Style(button, state, strokeColor)
        local decoration=layers[button]
        if not decoration and state~="normal" then
            local stroke=Instance.new("UIStroke")
            stroke.Name="QuestPulse"
            stroke.ApplyStrokeMode=Enum.ApplyStrokeMode.Border
            stroke.Color=strokeColor or accent
            stroke.Thickness=2.5
            stroke.Enabled=false
            stroke.Parent=button
            local veil=Instance.new("Frame")
            veil.Name="QuestDim"
            veil.BackgroundColor3=Color3.new(0,0,0)
            veil.BackgroundTransparency=.45
            veil.BorderSizePixel=0
            veil.Size=UDim2.fromScale(1,1)
            veil.ZIndex=button.ZIndex+3
            veil.Active=false
            veil.Interactable=false
            veil.Selectable=false
            veil:SetAttribute("WorldInputPassthrough",true)
            veil.Visible=false
            veil.Parent=button
            decoration={stroke=stroke,veil=veil}
            layers[button]=decoration
        end
        if decoration then
            local stroke, veil=decoration.stroke,decoration.veil
            local pulse=state=="focus"
            stroke.Enabled=pulse
            pulses[stroke]=if pulse then true else nil
            if pulse then stroke.Transparency=driver.Value end
            veil.Visible=state=="dim"
        end
    end
    self.Refresh=tick
    gui.Destroying:Once(function()
        signal:Disconnect()
        blink:Cancel()
        table.clear(pulses)
        table.clear(layers)
    end)
    return table.freeze(self)
end

return table.freeze(Focus)
