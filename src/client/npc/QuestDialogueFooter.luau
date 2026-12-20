-- Fixed quest action area. Dialogue copy may scroll; actions and errors never do.
local Ui=require(script.Parent:WaitForChild("ShopUi"))
local Copy=require(script.Parent:WaitForChild("QuestJournalCopy"))
local Footer={}
local BUTTON_HEIGHT,CUE_HEIGHT=44,16

function Footer.Create(card,content,stack,reflow)
    local shell=Ui.frame(card,"QuestFooter")
    shell.AnchorPoint=Vector2.new(0,1)
    shell.Position=UDim2.new(0,18,1,-10)
    local cue=Ui.text(shell,"",12,Ui.Accent,true)
    cue.Name="QuestScrollCue"
    cue.Size=UDim2.new(1,0,0,CUE_HEIGHT)
    cue.TextXAlignment=Enum.TextXAlignment.Center
    cue.Active,cue.Interactable,cue.Selectable=false,false,false
    cue.Visible=false
    local status=Ui.text(shell,"",13,Color3.fromRGB(255,201,160),true)
    status.Name="QuestStatus"
    status.Size=UDim2.new(1,0,0,0)
    status.Position=UDim2.fromOffset(0,CUE_HEIGHT)
    status.AutomaticSize=Enum.AutomaticSize.Y
    status.TextWrapped=true
    status.TextTruncate=Enum.TextTruncate.None
    status.Visible=false
    local row=Ui.frame(shell,"Options")
    row.AnchorPoint=Vector2.new(0,1)
    row.Position=UDim2.fromScale(0,1)
    row.Size=UDim2.new(1,0,0,BUTTON_HEIGHT)
    local primary,secondary
    local height=CUE_HEIGHT
    local function scrollCue()
        local y=content.CanvasPosition and content.CanvasPosition.Y or 0
        local window=content.AbsoluteWindowSize
        local canvas=content.AbsoluteCanvasSize
        local total=if canvas and canvas.Y>0 then canvas.Y else stack.AbsoluteContentSize.Y
        cue.Visible=window~=nil and window.Y>0 and total-y-window.Y>4
    end
    local function placeButtons()
        row.Visible=primary~=nil or secondary~=nil
        if primary then
            primary.AnchorPoint=Vector2.new(1,0)
            primary.Position=UDim2.fromScale(1,0)
            primary.Size=if secondary then UDim2.new(.67,-4,1,0) else UDim2.fromScale(1,1)
        end
        if secondary then
            secondary.Position=UDim2.fromOffset(0,0)
            secondary.Size=if primary then UDim2.new(.33,-4,1,0) else UDim2.fromScale(1,1)
        end
    end
    local function layout()
        local errorHeight=if status.Visible then math.max(18,if status.AbsoluteSize then status.AbsoluteSize.Y else 0)+4 else 0
        local buttonHeight=if row.Visible then BUTTON_HEIGHT+4 else 0
        local newHeight=CUE_HEIGHT+errorHeight+buttonHeight
        if newHeight~=height or not shell.Size then height=newHeight end
        local current=shell.Size
        if not current or current.Y.Offset~=height then shell.Size=UDim2.new(1,-36,0,height) end
        reflow()
        scrollCue()
    end
    local function sizeChanged() layout() end
    for _, key in ipairs({"CanvasPosition","AbsoluteWindowSize","AbsoluteCanvasSize"}) do
        content:GetPropertyChangedSignal(key):Connect(scrollCue)
    end
    stack:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(scrollCue)
    status:GetPropertyChangedSignal("AbsoluteSize"):Connect(sizeChanged)
    placeButtons()
    layout()
    return {
        Height=function()return height end,
        SetStatus=function(message)
            status.Text,status.Visible=message,message~=""
            cue.Text=Copy.Get("moreBelow")
            layout()
        end,
        Add=function(button,back)
            if back then
                secondary=button
                button.BackgroundColor3=Ui.Raised
                button.TextColor3=Ui.Ink
            else
                primary=button
            end
            button.TextWrapped=true
            button.Parent=row
            placeButtons()
            layout()
        end,
    }
end

return table.freeze(Footer)
