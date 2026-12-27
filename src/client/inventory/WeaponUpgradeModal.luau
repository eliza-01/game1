-- Presentation only. The controller owns requests, revision validation and inventory state.
local TweenService=game:GetService("TweenService")
local Panel=require(script.Parent:WaitForChild("InventoryPanel"))
local Visual=require(script.Parent:WaitForChild("InventorySlotVisual"))
local Language=require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local HeaderDrag=require(script.Parent.Parent:WaitForChild("WindowHeaderDrag"))
local Modal={}
local ROW_PITCH,ROW_HEIGHT,ROW_LIMIT,CHROME_HEIGHT,RESULT_HEIGHT=58,54,3,152,126
local GOLD=Panel.ButtonStyle.Accent
local DARK=Color3.fromRGB(14,15,18)
local CANCEL_RED=Color3.fromRGB(165,43,43)
local WHITE=Color3.fromRGB(255,255,255)
local THEME={Empty=Panel.CollectionStyle.Fill,FillTransparency=0,Unillustrated=Color3.fromRGB(0,0,0),
    Legacy=Color3.fromRGB(60,40,40),Ink=Panel.ButtonStyle.Text,Badge=Panel.AccentStyle}
local function node(parent,kind,name,z)
    local obj=Instance.new(kind);obj.Name=name;obj.ZIndex=z;obj.BorderSizePixel=0;obj.Parent=parent;return obj
end
local function shape(obj,radius)
    local c=Instance.new("UICorner");c.CornerRadius=UDim.new(0,radius);c.Parent=obj
end
local function label(parent,kind,name,z,size,value)
    local obj=node(parent,kind,name,z);obj.BackgroundTransparency=1;obj.Font=Enum.Font.GothamBold
    obj.TextSize=size;obj.TextColor3=GOLD;obj.Text=value or "";obj.AutoLocalize=false
    obj:SetAttribute("Game1ManualLocale",true);return obj
end
local function nameOf(row)
    local key="items."..row.slug
    return if Language.Has(key) then Language.Translate(key) else row.name or row.slug
end
local function enable(button,value)
    button.Active=value;button.Interactable=value;button.AutoButtonColor=value;button.BackgroundTransparency=if value then 0 else .45
end

function Modal.Create(gui,config,presentation,onClose,onAttempt,onCancel)
    local overlay=node(gui,"Frame","WeaponUpgradeModal",60)
    overlay.BackgroundTransparency=1
    overlay.AnchorPoint=Vector2.new(.5,.5);overlay.Position=UDim2.fromScale(.5,.5);overlay.Active=false;overlay.Visible=false
    local card=node(overlay,"Frame","Card",61);card.Active=true;card.BackgroundColor3=DARK;shape(card,8)
    card.Size=UDim2.fromScale(1,1);card.Position=UDim2.fromOffset(0,0);card.Visible=false
    local border=Instance.new("UIStroke");border.Color=GOLD;border.Transparency=.4;border.Parent=card
    local title=label(card,"TextLabel","Title",62,17)
    title.Position=UDim2.fromOffset(10,6);title.Size=UDim2.new(1,-50,0,28)
    HeaderDrag.Bind(title,overlay,gui,overlay.Position,nil,false)
    local close=label(card,"TextButton","Dismiss",68,18,"×")
    close.Size=UDim2.fromOffset(28,28);close.Position=UDim2.new(1,-34,0,6);close.BackgroundColor3=Panel.ButtonStyle.Fill;shape(close,5)
    local counter=label(card,"TextLabel","ScrollCount",62,13);counter.Position=UDim2.fromOffset(8,36);counter.Size=UDim2.new(1,-16,0,22)
    local list=node(card,"ScrollingFrame","Weapons",62)
    list.Position=UDim2.fromOffset(8,60);list.Size=UDim2.new(1,-16,1,-152)
    list.BackgroundTransparency=1;list.ScrollBarThickness=4;list.ScrollingDirection=Enum.ScrollingDirection.Y
    list.CanvasSize=UDim2.fromOffset(0,0)
    local message=label(card,"TextLabel","Status",62,12);message.TextWrapped=true
    message.Position=UDim2.new(0,8,1,-84);message.Size=UDim2.new(1,-16,0,28)
    local bar=node(card,"Frame","Progress",62);bar.Position=UDim2.new(0,8,1,-50);bar.Size=UDim2.new(1,-16,0,5);bar.BackgroundColor3=Panel.ButtonStyle.Fill;shape(bar,2)
    local fill=node(bar,"Frame","Fill",63);fill.BackgroundColor3=GOLD;fill.Size=UDim2.fromScale(0,1);shape(fill,2);bar.ClipsDescendants=true
    local submit=label(card,"TextButton","Upgrade",63,15,"Upgrade")
    submit.Position=UDim2.new(0,8,1,-40);submit.Size=UDim2.new(1,-16,0,32);submit.BackgroundColor3=Panel.ButtonStyle.SelectedFill;shape(submit,5)
    local resultBox=node(card,"Frame","Result",64);resultBox.BackgroundTransparency=1;resultBox.Position=list.Position;resultBox.Size=list.Size;resultBox.Visible=false
    local resultVisual=Visual.Create(resultBox,"ResultWeapon",65,THEME,config.StubLetters,nil,nil,true)
    resultVisual.Button.AnchorPoint=Vector2.new(.5,0);resultVisual.Button.Position=UDim2.fromScale(.5,.5)
    local resultRank=label(resultBox,"TextLabel","ResultRank",66,26);resultRank.TextColor3=GOLD
    -- A transparent body hit target only during the result phase: one click returns to
    -- selection; leave the title drag handle and dedicated dismiss control unobstructed.
    local resultTap=node(card,"TextButton","ResultContinueTap",67)
    local bodyTop=title.Position.Y.Offset+title.Size.Y.Offset
    resultTap.Size=UDim2.new(1,0,1,-bodyTop);resultTap.Position=UDim2.fromOffset(0,bodyTop)
    resultTap.BackgroundTransparency=1;resultTap.Text="";resultTap.AutoButtonColor=false
    resultTap.Visible=false;resultTap.Active=false
    local grade,selected,phase,rows,count=nil,nil,"closed",{},0
    local equippedId
    local entries,signature={},nil
    local pulse,progressTween
    local function stopPulse()
        if pulse then pulse:Cancel();pulse:Destroy();pulse=nil end
    end
    local function stopProgress()
        if progressTween then progressTween:Cancel();progressTween:Destroy();progressTween=nil end
    end
    local function resize()
        local viewport=gui.AbsoluteSize
        local canvasHeight=if #rows>0 then #rows*ROW_PITCH+2 else 0
        local desired=if phase=="result" then RESULT_HEIGHT else math.min(canvasHeight,ROW_LIMIT*ROW_PITCH+2)
        local w=math.max(1,math.min(342,viewport.X-18))
        local h=math.max(1,math.min(CHROME_HEIGHT+desired,viewport.Y-20))
        local bodyHeight=math.max(0,h-CHROME_HEIGHT)
        overlay.Size=UDim2.fromOffset(w,h)
        list.Size=UDim2.new(1,-16,0,bodyHeight)
        resultBox.Size=list.Size
        local scrollable=phase~="result" and canvasHeight>bodyHeight
        list.ScrollBarThickness=if scrollable then 4 else 0
        list.ScrollingEnabled=scrollable
        local canvas=list.CanvasPosition
        if canvas and canvas.Y>math.max(0,canvasHeight-bodyHeight) then
            list.CanvasPosition=Vector2.new(0,math.max(0,canvasHeight-bodyHeight))
        end
        local iconSize=math.clamp(bodyHeight-34,1,92)
        resultVisual.Button.Size=UDim2.fromOffset(iconSize,iconSize);resultVisual.Resize(iconSize,1)
        resultVisual.Button.Position=UDim2.new(.5,0,.5,-(iconSize+32)/2)
        resultRank.Position=UDim2.new(0,0,.5,(iconSize-32)/2+2);resultRank.Size=UDim2.new(1,0,0,32)
    end
    local function chosen()
        for _,r in ipairs(rows) do if r.instanceId==selected then return r end end
        return nil
    end
    local function refreshSelection()
        stopPulse()
        local choice=chosen()
        for id,entry in pairs(entries) do
            entry.stroke.Enabled=id==selected;entry.stroke.Transparency=0
            if id==selected and phase=="select" then
                -- Full bright/dim cycle every .7 s, only while the modal is open.
                pulse=TweenService:Create(entry.stroke,TweenInfo.new(presentation.blinkSeconds/2,Enum.EasingStyle.Sine,Enum.EasingDirection.InOut,-1,true),{Transparency=.85});pulse:Play()
            end
        end
        counter.Text="Scrolls: "..count
        if phase=="select" then
            local ok=choice and count>0 and (choice.upgradeRank or 0)<choice.upgradeMax
            enable(submit,ok==true);enable(close,true)
            submit.Text="Upgrade";submit.BackgroundColor3=Panel.ButtonStyle.SelectedFill;submit.TextColor3=GOLD
            message.Text=if count==0 then "No matching scrolls" elseif #rows==0 then "No matching weapons" elseif not choice then "Select a weapon"
                elseif not ok then "Maximum upgrade reached"
                else string.format("+%d → +%d   ·   %g%%   ·   %s",choice.upgradeRank or 0,(choice.upgradeRank or 0)+1,choice.upgradeChance,
                    if choice.upgradeChance==100 then "Safe" else "Failure: +"..tostring(choice.upgradeFailureRank))
            message.TextColor3=if choice and choice.upgradeChance==100 and ok then Color3.fromRGB(105,220,155) else GOLD
        end
    end
    local function rebuild()
        local nextKey={equippedId or ""}
        for _,r in ipairs(rows) do table.insert(nextKey,r.instanceId..":"..tostring(r.upgradeRank or 0)..":"..tostring(r.upgradeMax)..":"..nameOf(r)) end
        nextKey=table.concat(nextKey,"|")
        if signature==nextKey then return end
        signature=nextKey;stopPulse()
        for _,entry in pairs(entries) do entry.button:Destroy() end;table.clear(entries)
        for i,row in ipairs(rows) do
            local id=row.instanceId
            local button=node(list,"TextButton","Weapon_"..id,63);button.Text="";button.AutoButtonColor=false
            button.Position=UDim2.fromOffset(2,(i-1)*ROW_PITCH+2);button.Size=UDim2.new(1,-8,0,ROW_HEIGHT);button.BackgroundColor3=Panel.ButtonStyle.Fill;shape(button,4)
            local visual=Visual.Create(button,"Icon",64,THEME,config.StubLetters,nil,nil,true)
            visual.Button.Size=UDim2.fromOffset(50,50);visual.Button.Position=UDim2.fromOffset(2,2);visual.Resize(50,1);visual.Draw(row,false)
            local text=label(button,"TextLabel","Name",65,14,nameOf(row).." +"..(row.upgradeRank or 0))
            text.TextXAlignment=Enum.TextXAlignment.Left;text.TextTruncate=Enum.TextTruncate.AtEnd
            text.Position=UDim2.fromOffset(58,0);text.Size=UDim2.new(1,-64,1,0);text.Interactable=false
            if id==equippedId then
                text.Position=UDim2.fromOffset(58,3);text.Size=UDim2.new(1,-64,0,27)
                local equippedLabel=label(button,"TextLabel","Equipped",65,11,"Equipped")
                equippedLabel.Position=UDim2.fromOffset(58,30);equippedLabel.Size=UDim2.new(1,-64,0,17)
                equippedLabel.TextXAlignment=Enum.TextXAlignment.Left;equippedLabel.TextColor3=Color3.fromRGB(105,220,155)
                equippedLabel.Interactable=false
            end
            local stroke=Instance.new("UIStroke");stroke.Name="Selection";stroke.Thickness=2;stroke.Color=GOLD
            stroke.ApplyStrokeMode=Enum.ApplyStrokeMode.Border;stroke.Parent=button
            entries[id]={button=button,stroke=stroke}
            button.Activated:Connect(function()
                if phase~="select" then return end
                selected=id;refreshSelection()
            end)
        end
        list.CanvasSize=UDim2.fromOffset(0,if #rows>0 then #rows*ROW_PITCH+2 else 0)
        resize()
        if not chosen() then selected=nil end
        refreshSelection()
    end
    local function selection()
        phase="select";list.Visible=true;resultBox.Visible=false;resultTap.Visible=false;resultTap.Active=false;fill.Size=UDim2.fromScale(0,1);bar.Visible=true
        rebuild();resize();refreshSelection()
    end
    close.Activated:Connect(function() if phase~="pending" and phase~="committing" then onClose() end end)
    resultTap.Activated:Connect(function() if phase=="result" then selection() end end)
    submit.Activated:Connect(function()
        if phase=="result" then selection();return end
        if phase=="pending" then if onCancel then onCancel() end;return end
        local choice=chosen()
        if phase=="select" and choice and count>0 and (choice.upgradeRank or 0)<choice.upgradeMax then onAttempt(choice) end
    end)
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
    resize()
    return table.freeze({
        Contains=function(position)
            if not overlay.Visible or not card.Visible then return false end
            local p,size=card.AbsolutePosition,card.AbsoluteSize
            return position.X>=p.X and position.X<p.X+size.X
                and position.Y>=p.Y and position.Y<p.Y+size.Y
        end,
        Open=function(guidedGrade,preferred)
            grade=guidedGrade;selected=preferred;title.Text="Upgrade Weapon "..grade;overlay.Visible=true;card.Visible=true
            signature=nil;rows={};count=0;equippedId=nil;list.CanvasPosition=Vector2.zero;phase="select";list.Visible=true;resultBox.Visible=false;resultTap.Visible=false;resultTap.Active=false;bar.Visible=true;fill.Size=UDim2.fromScale(0,1);resize();refreshSelection()
        end,
        Hide=function()
            phase="closed";card.Visible=false;overlay.Visible=false;resultTap.Visible=false;resultTap.Active=false;stopPulse();stopProgress();signature=nil
            for _,entry in pairs(entries) do entry.button:Destroy() end;table.clear(entries)
            rows={};selected=nil;count=0;equippedId=nil
        end,
        Update=function(candidates,quantity,activeId)
            if phase=="closed" then return end
            rows,count,equippedId=candidates,quantity,activeId
            counter.Text="Scrolls: "..count
            if phase=="select" then
                local old=signature;rebuild()
                if old==signature then
                    counter.Text="Scrolls: "..count
                    local choice=chosen()
                    enable(submit,choice~=nil and count>0 and (choice.upgradeRank or 0)<choice.upgradeMax)
                end
            end
        end,
        Begin=function()
            phase="pending";stopPulse();enable(close,false);enable(submit,true);submit.Text="Cancel";submit.BackgroundColor3=CANCEL_RED;submit.TextColor3=WHITE
            message.Text="";message.TextColor3=GOLD;fill.Size=UDim2.fromScale(0,1);bar.Visible=true
            stopProgress();progressTween=TweenService:Create(fill,TweenInfo.new(presentation.progressSeconds,Enum.EasingStyle.Linear),{Size=UDim2.fromScale(1,1)});progressTween:Play()
        end,
        Cancel=function()
            stopProgress();selection()
        end,
        Commit=function()
            phase="committing";stopProgress();fill.Size=UDim2.fromScale(1,1)
            submit.Text="Applying...";enable(submit,false);enable(close,false)
        end,
        Error=function(reason)
            stopProgress();selection();rebuild();message.Text=reason
        end,
        Result=function(row,receipt)
            stopProgress();phase="result";stopPulse();list.Visible=false;resultBox.Visible=true;resultTap.Visible=true;resultTap.Active=true;bar.Visible=false;resize()
            local view=table.clone(row);view.upgradeRank=0;resultVisual.Draw(view,false)
            resultRank.Text="+"..receipt.rank;message.Text=if receipt.success then "Upgrade successful" else "Upgrade failed"
            message.TextColor3=if receipt.success then GOLD else Color3.fromRGB(237,150,129)
            counter.Text="Scrolls: "..count;submit.Text="Continue";submit.BackgroundColor3=Panel.ButtonStyle.SelectedFill;submit.TextColor3=GOLD;enable(submit,true);enable(close,true)
        end,
    })
end
return table.freeze(Modal)
