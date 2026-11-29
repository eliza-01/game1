-- Asset-free icon rendering. Identical art on every device, including clients
-- without EditableImage permission or budget. Only constructed on UI creation.
local Art = require(script.Parent:WaitForChild("HudIconArt"))
local Icons = {}
local INK = Color3.fromRGB(244,246,249)
function Icons.Mount(parent: GuiObject, state: string, color: Color3?, scale: number?, position: UDim2?)
    local paths = assert(Art[state], "Unknown HUD icon: " .. state)
    local old = parent:FindFirstChild("HudIcon")
    if old then old:Destroy() end
    local canvas = Instance.new("Frame")
    canvas.Name = "HudIcon"
    canvas.Active = false
    canvas.BackgroundTransparency = 1
    canvas.AnchorPoint = Vector2.new(.5,.5)
    canvas.Position = position or UDim2.fromScale(.5,.5)
    canvas.Size = UDim2.fromScale(scale or .70,scale or .70)
    canvas.ZIndex = parent.ZIndex + 1
    local aspect = Instance.new("UIAspectRatioConstraint")
    aspect.AspectRatio = 1
    aspect.AspectType = Enum.AspectType.FitWithinMaxSize
    aspect.Parent = canvas
    canvas.Parent = parent
    local pieces = {}
    for _, path in ipairs(paths) do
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
    return Icons.Mount(button,state,color,scale)
end
function Icons.Has(state: string): boolean return Art[state] ~= nil end
return table.freeze(Icons)
