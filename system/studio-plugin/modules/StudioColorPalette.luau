-- Shared, editor-only color picker. Draft changes do not touch authored data
-- until Apply. A target identity prevents a stale picker editing another object.
local Palette = {}
function Palette.Hex(color)
    return string.format("%02X%02X%02X",math.round(color.R*255),math.round(color.G*255),math.round(color.B*255))
end
function Palette.Parse(value)
    local hex=value:match("^%s*#?(%x%x%x%x%x%x)%s*$")
    if hex then return Color3.fromRGB(tonumber(hex:sub(1,2),16),tonumber(hex:sub(3,4),16),tonumber(hex:sub(5,6),16)) end
    local r,g,b=value:match("^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*$")
    if r and tonumber(r)<=255 and tonumber(g)<=255 and tonumber(b)<=255 then
        return Color3.fromRGB(tonumber(r),tonumber(g),tonumber(b))
    end
    return nil
end
function Palette.Create(parent,title,getColor,commit,getTarget,theme)
    local row=Instance.new("Frame")
    row.Name="ColorPalette_"..title
    row.BackgroundTransparency=1
    row.Size=UDim2.new(1,0,0,30)
    row.LayoutOrder=#parent:GetChildren()
    row.Parent=parent
    local function text(owner,class,caption,x,y,background)
        local obj=Instance.new(class)
        obj.BorderSizePixel=0
        obj.BackgroundColor3=background or theme.panel
        obj.TextColor3=theme.text
        obj.Font=Enum.Font.SourceSans
        obj.TextSize=14
        obj.Text=caption
        obj.Position=x;obj.Size=y
        obj.Parent=owner
        return obj
    end
    local function control(owner,class,caption,x,y,w,h,background)
        return text(owner,class,caption,UDim2.new(x,0,0,y),UDim2.new(w,-2,0,h),background)
    end
    local name=control(row,"TextLabel",title,0,0,0.54,30)
    name.BackgroundTransparency=1;name.TextXAlignment=Enum.TextXAlignment.Left;name.TextTruncate=Enum.TextTruncate.AtEnd
    local swatch=control(row,"TextButton","",0.54,2,0.14,26)
    local open=control(row,"TextButton","—",0.68,2,0.32,26)
    local panel,identity,original,draft,entry,preview,hue
    local function close()
        if panel then panel:Destroy();panel=nil end
        row.Size=UDim2.new(1,0,0,30)
        identity=nil;original=nil
    end
    local function refresh()
        local color=getColor()
        local target=getTarget()
        if panel and (target~=identity or not color or Palette.Hex(color)~=original) then close() end
        swatch.BackgroundColor3=color or theme.panel
        open.Text=color and ("#"..Palette.Hex(color).."  ▾") or "—"
    end
    local function start()
        if panel then close();return end
        local color=getColor();local target=getTarget()
        if not color or not target then return end
        identity=target;original=Palette.Hex(color);draft=color
        hue=color:ToHSV()
        row.Size=UDim2.new(1,0,0,238)
        panel=Instance.new("Frame")
        panel.BackgroundColor3=theme.panel;panel.BorderSizePixel=0
        panel.Position=UDim2.fromOffset(0,32);panel.Size=UDim2.new(1,0,0,204);panel.Parent=row
        local heading=control(panel,"TextLabel","Hue",0,0,1,18);heading.BackgroundTransparency=1
        local cells={}
        local function setDraft(value)
            draft=value
            preview.BackgroundColor3=value;entry.Text="#"..Palette.Hex(value)
        end
        local function fill()
            heading.Text=string.format("Hue · %d°  /  saturation & brightness",math.round(hue*360))
            for i,cell in ipairs(cells) do
                local s=((i-1)%6)/5
                local v=1-math.floor((i-1)/6)/5
                cell.BackgroundColor3=Color3.fromHSV(hue,s,v)
            end
        end
        for i=0,11 do
            local h=i/12
            local button=control(panel,"TextButton","",i/12,19,1/12,23,Color3.fromHSV(h,1,1))
            button.Name="Hue_"..i
            button.Activated:Connect(function() hue=h;fill() end)
        end
        for j=0,5 do
            for i=0,5 do
                local cell=control(panel,"TextButton","",i/6,46+j*17,1/6,16)
                cell.Name="Shade_"..j.."_"..i
                cells[#cells+1]=cell
                cell.Activated:Connect(function() setDraft(cell.BackgroundColor3) end)
            end
        end
        preview=control(panel,"TextLabel","",0,151,0.20,24,draft)
        entry=control(panel,"TextBox","#"..original,0.20,151,0.80,24,theme.background)
        entry.ClearTextOnFocus=false
        local function readEntry()
            local value=Palette.Parse(entry.Text)
            if not value then entry.Text="#"..Palette.Hex(draft);return false end
            setDraft(value);hue=value:ToHSV();fill();return true
        end
        entry.FocusLost:Connect(function() readEntry() end)
        local cancel=control(panel,"TextButton","Cancel",0,179,0.5,23,theme.background)
        local apply=control(panel,"TextButton","Apply color",0.5,179,0.5,23,theme.accent)
        cancel.Activated:Connect(function() close();refresh() end)
        apply.Activated:Connect(function()
            if getTarget()~=identity or not getColor() or Palette.Hex(getColor())~=original then close();refresh();return end
            if not readEntry() then return end
            local result=draft
            close()
            if Palette.Hex(result)~=Palette.Hex(color) then commit(result) end
            refresh()
        end)
        fill()
    end
    swatch.Activated:Connect(start);open.Activated:Connect(start)
    refresh()
    return refresh
end
return Palette
