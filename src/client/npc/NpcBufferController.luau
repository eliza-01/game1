--!strict
-- Click/tap on the NPC opens one modal. Each icon is an immediate purchase.
local Players=game:GetService("Players")
local RS=game:GetService("ReplicatedStorage")
local RunService=game:GetService("RunService")
local Input=game:GetService("UserInputService")
local Shared=RS:WaitForChild("Game1Shared")
local Buffs=require(Shared:WaitForChild("combat"):WaitForChild("BuffDefinitions"))
local Icons=require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("BuffIconView"))
local Coins=require(script.Parent:WaitForChild("BufferCoins"))
local Controller={}
local player=Players.LocalPlayer
local function near(model: Model): boolean
    local character=player.Character
    local root=character and character:FindFirstChild("RootCollider")
    local npcRoot=model.PrimaryPart or model:FindFirstChild("RootCollider") or model:FindFirstChild("HumanoidRootPart")
    return character~=nil and character:GetAttribute("LifeState")=="Alive" and model.Parent~=nil
        and root~=nil and root:IsA("BasePart") and npcRoot~=nil and npcRoot:IsA("BasePart")
        and (root.Position-npcRoot.Position).Magnitude<=12
end
local function rounded(parent: GuiObject, radius: number)
    local c=Instance.new("UICorner"); c.CornerRadius=UDim.new(0,radius); c.Parent=parent
end
local function label(parent: Instance, text: string, size: number, position: UDim2, dimensions: UDim2): TextLabel
    local l=Instance.new("TextLabel"); l.Text=text; l.Font=Enum.Font.GothamMedium; l.TextSize=size; l.TextColor3=Color3.fromRGB(235,238,244); l.BackgroundTransparency=1; l.Position=position; l.Size=dimensions; l.Parent=parent; return l
end
local started=false
function Controller.Start()
    if started then return end
    started=true
    local remotes=RS:WaitForChild("Game1Remotes")
    local open=remotes:WaitForChild("NpcBufferOpen")
    local remote=remotes:WaitForChild("NpcBufferPurchase")
    local gui=Instance.new("ScreenGui"); gui.Name="Game1BufferShop"; gui.ResetOnSpawn=false; gui.DisplayOrder=60; gui.Enabled=false; gui.Parent=player:WaitForChild("PlayerGui")
    local backdrop=Instance.new("TextButton"); backdrop.Text=""; backdrop.AutoButtonColor=false; backdrop.BackgroundColor3=Color3.new(0,0,0); backdrop.BackgroundTransparency=.86; backdrop.Size=UDim2.fromScale(1,1); backdrop.Parent=gui
    local panel=Instance.new("Frame"); panel.AnchorPoint=Vector2.new(.5,.5); panel.Position=UDim2.fromScale(.5,.5); panel.Size=UDim2.new(.94,0,0,342); panel.BackgroundColor3=Color3.fromRGB(29,32,40); panel.BorderSizePixel=0; panel.Active=true; panel.Parent=gui; rounded(panel,12)
    local limit=Instance.new("UISizeConstraint"); limit.MaxSize=Vector2.new(410,342); limit.Parent=panel
    local scale=Instance.new("UIScale"); scale.Parent=panel
    local function resize()
        local width,height=gui.AbsoluteSize.X,gui.AbsoluteSize.Y
        scale.Scale=math.min(1,math.max(.5,(height-12)/342))
        if width>=680 then
            panel.AnchorPoint=Vector2.new(1,.5); panel.Position=UDim2.new(1,-18,.5,0)
        else
            panel.AnchorPoint=Vector2.new(.5,.5); panel.Position=UDim2.fromScale(.5,.5)
        end
    end
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize); resize()
    local heading=label(panel,"Buffer",20,UDim2.fromOffset(12,8),UDim2.new(1,-54,0,28)); heading.TextXAlignment=Enum.TextXAlignment.Left
    local closeButton=Instance.new("TextButton"); closeButton.Text="×"; closeButton.TextSize=26; closeButton.Font=Enum.Font.GothamBold; closeButton.TextColor3=Color3.fromRGB(235,238,244); closeButton.BackgroundTransparency=1; closeButton.Position=UDim2.new(1,-42,0,4); closeButton.Size=UDim2.fromOffset(38,38); closeButton.Parent=panel
    local balance=label(panel,"",14,UDim2.fromOffset(12,39),UDim2.new(1,-24,0,20)); balance.TextXAlignment=Enum.TextXAlignment.Left; balance.TextColor3=Color3.fromRGB(255,214,117)
    local status=label(panel,"",13,UDim2.new(0,12,1,-27),UDim2.new(1,-24,0,20)); status.TextColor3=Color3.fromRGB(235,197,122)
    local model: Model?=nil; local busy=false; local buttons: {[string]: any}={}; local debugMode=false
    local function close() model=nil; gui.Enabled=false end
    local function refresh()
        local character=player.Character
        local gold=tonumber(character and character:GetAttribute("Gold")) or 0
        balance.Text=string.format("Gold: %d",gold)
        for effect,item in pairs(buttons) do
            local expires=tonumber(character and character:GetAttribute("BuffUntil_"..effect)) or 0
            local active=expires>workspace:GetServerTimeNow()
            local definition=Buffs.Resolve(effect,character and character:GetAttribute("Level"))
            if definition and item.definition~=definition then
                if item.tile then item.tile:Destroy() end
                item.tile=Icons.Create(item.button,definition,42);item.tile.Position=UDim2.fromOffset(9,15)
                item.name.Text=definition.name.." · "..definition.grade
                item.duration=definition.duration
            end
            item.definition=definition
            item.button.Active=definition~=nil and not busy and gold>=item.price
            item.button.AutoButtonColor=item.button.Active
            item.state.Text=if not definition then "Level unavailable" elseif gold<item.price then "Not enough gold" elseif active then string.format("%d gold · Renew",item.price) else string.format("%d gold · %d:%02d",item.price,math.floor(item.duration/60),math.floor(item.duration%60))
            item.button.BackgroundTransparency=if item.button.Active then .05 else .55
        end
    end
    for i,row in ipairs(Buffs.Rows) do
        local button=Instance.new("TextButton"); button.Name=row.effect; button.Text=""; button.BorderSizePixel=0; button.BackgroundColor3=Color3.fromRGB(42,46,56)
        button.Position=UDim2.new((i-1)%2*.5,12+((i-1)%2)*(-6),0,68+math.floor((i-1)/2)*80); button.Size=UDim2.new(.5,-18,0,72); button.Parent=panel; rounded(button,8)
        local tile=Icons.Create(button,row,42); tile.Position=UDim2.fromOffset(9,15)
        local name=label(button,row.name,15,UDim2.fromOffset(59,10),UDim2.new(1,-64,0,24)); name.TextXAlignment=Enum.TextXAlignment.Left; name.TextColor3=row.color
        local state=label(button,"",12,UDim2.fromOffset(59,36),UDim2.new(1,-64,0,22)); state.TextXAlignment=Enum.TextXAlignment.Left; state.TextScaled=true; local size=Instance.new("UITextSizeConstraint"); size.MaxTextSize=12; size.Parent=state
        buttons[row.effect]={button=button,state=state,name=name,tile=tile,duration=row.duration,price=0}
        button.Activated:Connect(function()
            local npc=model; local character=player.Character
            if busy or not button.Active or not npc or not character or not near(npc) then return end
            local item=buttons[row.effect]
            local definition=item.definition
            if not definition then refresh();return end
            busy=true; refresh(); status.Text=""
            local target=if debugMode then remotes:FindFirstChild("GameplayTest") else remote
            local ok,response=pcall(function() if not target then return nil end; return if debugMode then target:InvokeServer("buyBuff",{effect=row.effect,skillId=definition.id}) else target:InvokeServer(row.effect,definition.id) end)
            if ok and type(response)=="table" and response.ok then Coins.Play(character,npc,math.min(item.price, 10)) end
            busy=false
            if model==npc then status.Text=if ok and type(response)=="table" then tostring(response.message or "") else "Purchase failed"; refresh() end
        end)
    end
    backdrop.Activated:Connect(close); closeButton.Activated:Connect(close)
    Input.InputBegan:Connect(function(input) if gui.Enabled and input.KeyCode==Enum.KeyCode.Escape then close() end end)
    player.CharacterRemoving:Connect(close)
    local function show(npc, title, offers, isDebug)
        if typeof(npc)~="Instance" or not npc:IsA("Model") or not near(npc) or type(offers)~="table" then return end
        for _, item in pairs(buttons) do item.button.Visible=false end
        local count=0
        for _, offer in ipairs(offers) do
            local item=type(offer)=="table" and buttons[offer.effect]
            if item and type(offer.price)=="number" and not item.button.Visible then
                item.price=offer.price; item.button.Visible=true
                item.button.Position=UDim2.new(count%2*.5,12+(count%2)*(-6),0,68+math.floor(count/2)*80)
                count+=1
            end
        end
        if count==0 then return end
        model=npc; debugMode=isDebug; heading.Text=tostring(title or "Buffer"); status.Text=""; gui.Enabled=true; refresh()
    end
    open.OnClientEvent:Connect(function(npc,title,offers) show(npc,title,offers,false) end)
    local function bindDebug(event)
        if not event:IsA("RemoteEvent") then return end
        event.OnClientEvent:Connect(function(npc, price)
            local offers={}
            for _, row in ipairs(Buffs.Rows) do table.insert(offers,{effect=row.effect,price=price}) end
            show(npc,"Buffer",offers,true)
        end)
    end
    local debugOpen=remotes:FindFirstChild("GameplayBufferOpen")
    if debugOpen then bindDebug(debugOpen) end
    remotes.ChildAdded:Connect(function(child) if child.Name=="GameplayBufferOpen" then bindDebug(child) end end)
    local elapsed=0
    RunService.Heartbeat:Connect(function(dt)
        if not gui.Enabled then return end
        elapsed+=dt; if elapsed<.15 then return end; elapsed=0
        if not model or not near(model) then close() else refresh() end
    end)
end
return table.freeze(Controller)
