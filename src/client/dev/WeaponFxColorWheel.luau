-- One local procedural HSV color wheel; no uploaded image or frame loop.
local Wheel={}
local UserInputService=game:GetService("UserInputService")
local AssetService=game:GetService("AssetService")
local TAU=2*math.pi

local function make(parent,kind,properties)
    local item=Instance.new(kind)
    for k,v in pairs(properties)do item[k]=v end
    item.Parent=parent
    return item
end

function Wheel.HSAt(x,y)
    local radius=math.sqrt(x*x+y*y)
    return (math.atan2(-y,x)/TAU)%1,math.min(1,radius)
end

local function buildImage(size)
    local image=AssetService:CreateEditableImage({Size=Vector2.new(size,size)})
    assert(image,"color wheel image allocation failed")
    local pixels=buffer.create(size*size*4)
    for y=0,size-1 do
        for x=0,size-1 do
            local dx=(x+.5-size*.5)/(size*.5)
            local dy=(y+.5-size*.5)/(size*.5)
            local h,s=Wheel.HSAt(dx,dy)
            local c=Color3.fromHSV(h,s,1)
            local alpha=math.clamp((1-math.sqrt(dx*dx+dy*dy))*size/2+.5,0,1)
            local i=(y*size+x)*4
            buffer.writeu8(pixels,i,math.round(c.R*255))
            buffer.writeu8(pixels,i+1,math.round(c.G*255))
            buffer.writeu8(pixels,i+2,math.round(c.B*255))
            buffer.writeu8(pixels,i+3,math.round(alpha*255))
        end
    end
    image:WritePixelsBuffer(Vector2.zero,image.Size,pixels)
    return image
end

function Wheel.Create(parent,onColor,onDrag)
    local canvas=make(parent,"ImageLabel",{Name="HueSaturationWheel",Size=UDim2.fromOffset(128,128),
        Position=UDim2.fromOffset(4,0),BackgroundTransparency=1,BorderSizePixel=0})
    local ok,image=pcall(buildImage,128)
    if not ok then
        canvas:Destroy()
        warn("[game1][weapon-fx] color wheel unavailable: "..tostring(image))
        return {SetColor=function()end,Release=function()end,Destroy=function()end,Available=false}
    end
    canvas.ImageContent=Content.fromObject(image)
    local cursor=make(canvas,"Frame",{Name="ColorCursor",AnchorPoint=Vector2.new(.5,.5),
        Size=UDim2.fromOffset(11,11),BackgroundTransparency=1,BorderSizePixel=0,ZIndex=3})
    make(cursor,"UICorner",{CornerRadius=UDim.new(1,0)})
    make(cursor,"UIStroke",{Color=Color3.new(0,0,0),Thickness=3})
    local inner=make(cursor,"Frame",{Size=UDim2.new(1,-2,1,-2),Position=UDim2.fromOffset(1,1),
        BackgroundTransparency=1,BorderSizePixel=0,ZIndex=4})
    make(inner,"UICorner",{CornerRadius=UDim.new(1,0)})
    make(inner,"UIStroke",{Color=Color3.new(1,1,1),Thickness=1})
    local hit=make(canvas,"TextButton",{Name="WheelInput",Size=UDim2.fromScale(1,1),
        BackgroundTransparency=1,Text="",AutoButtonColor=false,ZIndex=5})
    local label=make(parent,"TextLabel",{Name="ValueLabel",Text="Brightness",Position=UDim2.fromOffset(146,9),
        Size=UDim2.fromOffset(115,18),BackgroundTransparency=1,TextColor3=Color3.fromRGB(239,217,164),
        Font=Enum.Font.GothamMedium,TextSize=12,TextXAlignment=Enum.TextXAlignment.Left})
    local valueBar=make(parent,"Frame",{Name="ColorValue",Position=UDim2.fromOffset(146,33),
        Size=UDim2.fromOffset(112,20),BorderSizePixel=0,BackgroundColor3=Color3.new(1,1,1)})
    make(valueBar,"UICorner",{CornerRadius=UDim.new(0,4)})
    local gradient=make(valueBar,"UIGradient",{Color=ColorSequence.new(Color3.new(0,0,0),Color3.new(1,1,1))})
    local valueCursor=make(valueBar,"Frame",{Name="ValueCursor",AnchorPoint=Vector2.new(.5,.5),
        Size=UDim2.fromOffset(6,24),BackgroundColor3=Color3.new(1,1,1),BorderSizePixel=0,ZIndex=3})
    make(valueCursor,"UIStroke",{Color=Color3.new(0,0,0),Thickness=1})
    local valueHit=make(valueBar,"TextButton",{Name="ValueInput",Position=UDim2.fromOffset(-3,-4),
        Size=UDim2.new(1,6,1,8),BackgroundTransparency=1,Text="",AutoButtonColor=false,ZIndex=5})
    local swatch=make(parent,"Frame",{Name="SelectedColor",Position=UDim2.fromOffset(146,64),
        Size=UDim2.fromOffset(112,42),BackgroundColor3=Color3.new(1,1,1),BorderSizePixel=0})
    make(swatch,"UICorner",{CornerRadius=UDim.new(0,5)})
    make(swatch,"UIStroke",{Color=Color3.fromRGB(125,133,145),Thickness=1})
    local h,s,v=0,0,1
    local dragging,pointer
    local closed=false
    local connections={}
    local function release()
        if pointer then dragging=nil;pointer=nil;onDrag(false) end
    end
    local function display(emit)
        local color=Color3.fromHSV(h,s,v)
        cursor.Position=UDim2.fromScale(.5+.5*math.cos(h*TAU)*s,.5-.5*math.sin(h*TAU)*s)
        valueCursor.Position=UDim2.fromScale(v,.5)
        gradient.Color=ColorSequence.new(Color3.new(0,0,0),Color3.fromHSV(h,s,1))
        swatch.BackgroundColor3=color
        label.Text=string.format("Brightness %d%%",math.round(v*100))
        if emit then onColor(color) end
    end
    local function choose(which,position)
        if which=="wheel" then
            local size=canvas.AbsoluteSize
            if size.X<=0 or size.Y<=0 then return end
            local point=position-canvas.AbsolutePosition-size/2
            h,s=Wheel.HSAt(point.X/(size.X/2),point.Y/(size.Y/2))
        else
            if valueBar.AbsoluteSize.X<=0 then return end
            v=math.clamp((position.X-valueBar.AbsolutePosition.X)/valueBar.AbsoluteSize.X,0,1)
        end
        display(true)
    end
    local function attach(button,which)
        button.InputBegan:Connect(function(input)
            if closed or pointer then return end
            if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then
                dragging=which;pointer=input;onDrag(true)
                choose(which,Vector2.new(input.Position.X,input.Position.Y))
            end
        end)
    end
    attach(hit,"wheel");attach(valueHit,"value")
    table.insert(connections,UserInputService.InputChanged:Connect(function(input)
        if pointer and (pointer==input or (pointer.UserInputType==Enum.UserInputType.MouseButton1 and input.UserInputType==Enum.UserInputType.MouseMovement)) then
            choose(dragging,Vector2.new(input.Position.X,input.Position.Y))
        end
    end))
    table.insert(connections,UserInputService.InputEnded:Connect(function(input)
        if pointer and (pointer==input or (pointer.UserInputType==Enum.UserInputType.MouseButton1 and input.UserInputType==Enum.UserInputType.MouseButton1)) then release() end
    end))
    table.insert(connections,UserInputService.WindowFocusReleased:Connect(release))
    local function destroy()
        if closed then return end;closed=true;release()
        for _,connection in ipairs(connections)do connection:Disconnect()end
        image:Destroy()
    end
    parent.Destroying:Once(destroy)
    display(false)
    return {SetColor=function(color)h,s,v=color:ToHSV();display(false)end,
        Release=release,Destroy=destroy,Available=true}
end
return table.freeze(Wheel)
