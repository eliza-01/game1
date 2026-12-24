--!strict
-- Gold projection.
local Players=game:GetService("Players")
local TextService=game:GetService("TextService")
local GuiService=game:GetService("GuiService")
local root=script.Parent.Parent
local InputMode=require(root:WaitForChild("UiInputMode"))
local characterRoot=assert(root:WaitForChild("character",10),"character folder missing")
local mobileRoot=assert(characterRoot:WaitForChild("mobile",10),"mobile layout folder missing")
local Layout=require(assert(mobileRoot:WaitForChild("MobileLayout",10),"MobileLayout missing"))
local Theme=require(assert(root:WaitForChild("HudButtonTheme",10),"HudButtonTheme missing"))
local Controls=require(assert(root:WaitForChild("HudControlView",10),"HudControlView missing"))
local View={}
local COIN_SIZE=56
local AMOUNT_HEIGHT=32
local GAP=2
local AMOUNT_PADDING=12
function View.Start()
    local player=Players.LocalPlayer
    local playerGui=player:WaitForChild("PlayerGui")
    if playerGui:FindFirstChild("Game1Wallet") then return end
    local gui=Instance.new("ScreenGui"); gui.Name="Game1Wallet"; gui.ResetOnSpawn=false; gui.DisplayOrder=20; gui.Enabled=false
    gui.ScreenInsets=Enum.ScreenInsets.CoreUISafeInsets; gui.Parent=playerGui
    gui:SetAttribute("WalletRevision","M802g")
    local plate=Instance.new("Frame"); plate.Name="Gold"; plate.AnchorPoint=Vector2.new(0,1); plate.Size=UDim2.fromOffset(116,COIN_SIZE)
    plate.BackgroundTransparency=1; plate.Active=false
    plate.Parent=gui
    local coin=Instance.new("Frame"); coin.Name="Coin"; coin.Size=UDim2.fromOffset(COIN_SIZE,COIN_SIZE); coin.Position=UDim2.fromOffset(0,0)
    coin.BackgroundTransparency=1; coin.Active=false; coin.Parent=plate
    Controls.MountBadge(coin,"Coins",{frame=true,iconScale=.61})
    local valuePlate=Instance.new("Frame"); valuePlate.Name="AmountBackground"; valuePlate.Active=false; Theme.Apply(valuePlate); valuePlate.Parent=plate
    local corner=Instance.new("UICorner"); corner.CornerRadius=UDim.new(0,8); corner.Parent=valuePlate
    local number=Instance.new("TextLabel"); number.Name="Amount"; number.Text="—"; number.BackgroundTransparency=1; number.Position=UDim2.fromOffset(6,0); number.Size=UDim2.new(1,-12,1,0); number.Font=Enum.Font.GothamBold; number.TextSize=17; number.TextXAlignment=Enum.TextXAlignment.Left; number.TextColor3=Color3.fromRGB(255,222,135); number.TextTruncate=Enum.TextTruncate.AtEnd; number.Parent=valuePlate
    local heightPx,amountX=COIN_SIZE,COIN_SIZE+GAP
    local measuredWidth=0
    local function resizeAmountPlate()
        plate.Size=UDim2.fromOffset(amountX+AMOUNT_PADDING+measuredWidth,heightPx)
    end
    local function drawAmount(text: string)
        if measuredWidth>0 and number.Text==text then return end
        number.Text=text
        local content=TextService:GetTextSize(text,number.TextSize,number.Font,Vector2.new(10000,AMOUNT_HEIGHT))
        measuredWidth=math.ceil(content.X)
        resizeAmountPlate()
    end
    local function resize()
        local mobile=InputMode.IsTouchLayout()
        local insets=if mobile then Enum.ScreenInsets.DeviceSafeInsets else Enum.ScreenInsets.CoreUISafeInsets
        if gui.ScreenInsets~=insets then gui.ScreenInsets=insets end
        local width,height=gui.AbsoluteSize.X,gui.AbsoluteSize.Y
        if mobile then
            -- Size controls consistently with the Core-safe combat and inventory HUD,
            -- but anchor the wallet above the reserved CoreUI topbar strip.
            local safe=GuiService:GetInsetArea(Enum.ScreenInsets.CoreUISafeInsets)
            local size=safe.Max-safe.Min
            if size.X>0 and size.Y>0 then width,height=size.X,size.Y end
        end
        local requested=Controls.FramePx("Coins",mobile)
        local limit=if width>0 and height>0 then math.max(16,math.floor(math.min(
            if mobile then 84 else 100,width*.23,height*.20))) else COIN_SIZE
        local coinSize=if mobile then Layout.MobileTopRight(width,height,requested).coin elseif requested>0 then math.min(requested,limit) else COIN_SIZE
        heightPx,amountX=math.max(coinSize,AMOUNT_HEIGHT),coinSize+GAP
        coin.Size=UDim2.fromOffset(coinSize,coinSize)
        coin.AnchorPoint=Vector2.new(0,0)
        coin.Position=Controls.Position("Coins",UDim2.new(0,0,0,(heightPx-coinSize)/2),mobile)
        valuePlate.Position=UDim2.fromOffset(amountX,(heightPx-AMOUNT_HEIGHT)/2)
        number.TextXAlignment=Enum.TextXAlignment.Left
        valuePlate.Size=UDim2.new(1,-amountX,0,AMOUNT_HEIGHT)
        resizeAmountPlate()
        if mobile then
            plate.AnchorPoint=Vector2.new(0,0)
            plate.Position=UDim2.new(0,Layout.WalletLeft,0,Layout.WalletTop)
        else
            local bounds=Layout.Resolve(width,height,false)
            plate.AnchorPoint=Vector2.new(0,1)
            plate.Position=UDim2.new(0,bounds.margin,1,-bounds.margin)
        end
    end
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
    local modeChanged=InputMode.WatchLayout(resize)
    resize()
    local connections: {RBXScriptConnection}={}
    local watched: Model?=nil
    local inventoryStarted=false
    gui:SetAttribute("DevInventoryState","waiting_character")
    local function startInventory()
        if inventoryStarted then return end
        inventoryStarted=true
        gui:SetAttribute("DevInventoryState","initializing")
        task.spawn(function()
            local ok, err=pcall(function()
                local folder=root:WaitForChild("inventory",15)
                local module=folder and folder:WaitForChild("DevInventoryController",15)
                assert(module,"missing DevInventoryController; check Rojo Sync")
                if gui.Parent then require(module).Attach(gui, plate) end
            end)
            if not ok and gui.Parent then
                gui:SetAttribute("DevInventoryState","startup_error")
                warn("[game1][dev-inventory] startup failed: "..tostring(err))
            end
        end)
    end
    local function bind(character: Model?)
        for _,c in ipairs(connections) do c:Disconnect() end; table.clear(connections); watched=character
        local function update()
            local gold=if character then tonumber(character:GetAttribute("Gold")) else nil
            -- Gold may replicate after LifeState. Never hide the money icon or
            -- fabricate a balance while the server projection is arriving.
            gui.Enabled=character~=nil and character:GetAttribute("LifeState")=="Alive"
            drawAmount(if gold ~= nil then string.format("%d",gold) else "—")
            gui:SetAttribute("WalletState", not gui.Enabled and "waiting_character" or (gold == nil and "waiting_gold" or "ready"))
            if gui.Enabled then startInventory() end
        end
        if character then
            for _,key in ipairs({"Gold","LifeState"}) do table.insert(connections,character:GetAttributeChangedSignal(key):Connect(update)) end
        end
        update()
    end
    local added=player.CharacterAdded:Connect(bind)
    local removing=player.CharacterRemoving:Connect(function(c) if watched==c then bind(nil) end end)
    gui.Destroying:Connect(function()
        added:Disconnect(); removing:Disconnect(); modeChanged:Disconnect()
        for _,c in ipairs(connections) do c:Disconnect() end; table.clear(connections)
    end)
    bind(player.Character)

end
return table.freeze(View)
