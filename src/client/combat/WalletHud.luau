--!strict
-- Gold projection; the desktop coin itself is the dev inventory button.
local Players=game:GetService("Players")
local Input=game:GetService("UserInputService")
local TextService=game:GetService("TextService")
local Layout=require(script.Parent.Parent:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileLayout"))
local Theme=require(script.Parent.Parent:WaitForChild("HudButtonTheme"))
local Icons=require(script.Parent.Parent:WaitForChild("HudIcons"))
local View={}
local COIN_SIZE=56
local AMOUNT_HEIGHT=32
local GAP=2
local AMOUNT_PADDING=12
local AMOUNT_X=COIN_SIZE+GAP
function View.Start()
    local player=Players.LocalPlayer
    -- TouchEnabled is a hardware capability, not a phone identifier.
    local desktop=not Input.TouchEnabled or Input.KeyboardEnabled
    local gui=Instance.new("ScreenGui"); gui.Name="Game1Wallet"; gui.ResetOnSpawn=false; gui.DisplayOrder=20; gui.Enabled=false
    gui.ScreenInsets=Enum.ScreenInsets.CoreUISafeInsets; gui.Parent=player:WaitForChild("PlayerGui")
    local plate=Instance.new("Frame"); plate.Name="Gold"; plate.AnchorPoint=Vector2.new(0,1); plate.Size=UDim2.fromOffset(116,COIN_SIZE)
    plate.BackgroundTransparency=1; plate.Active=false
    -- The wallet is HUD, not a touch movement/camera surface. In particular,
    -- do not put a passthrough ancestor above the interactive coin.
    plate.Parent=gui
    local coin: GuiObject
    if desktop then
        local button=Instance.new("TextButton")
        button.Text=""; button.AutoButtonColor=false; button.Selectable=false
        button.Interactable=false; button.Active=false
        coin=button
    else
        -- No mobile inventory or button. Consume the read-only coin's touch.
        coin=Instance.new("Frame"); coin.Active=true
    end
    coin.Name="Coin"; coin.Size=UDim2.fromOffset(COIN_SIZE,COIN_SIZE); coin.Position=UDim2.fromOffset(0,0)
    coin.BackgroundTransparency=1; coin.BorderSizePixel=0; coin.Parent=plate
    Icons.Mount(coin,"Coins",nil,1)
    local valuePlate=Instance.new("Frame"); valuePlate.Name="AmountBackground"; valuePlate.Position=UDim2.fromOffset(AMOUNT_X,(COIN_SIZE-AMOUNT_HEIGHT)/2); valuePlate.Size=UDim2.new(1,-AMOUNT_X,0,AMOUNT_HEIGHT); valuePlate.Active=false; Theme.Apply(valuePlate); valuePlate.Parent=plate
    local corner=Instance.new("UICorner"); corner.CornerRadius=UDim.new(0,8); corner.Parent=valuePlate
    local number=Instance.new("TextLabel"); number.BackgroundTransparency=1; number.Position=UDim2.fromOffset(6,0); number.Size=UDim2.new(1,-12,1,0); number.Font=Enum.Font.GothamBold; number.TextSize=17; number.TextXAlignment=Enum.TextXAlignment.Left; number.TextColor3=Color3.fromRGB(255,222,135); number.TextTruncate=Enum.TextTruncate.AtEnd; number.Parent=valuePlate
    local function resize()
        local bounds=Layout.Resolve(gui.AbsoluteSize.X,gui.AbsoluteSize.Y)
        plate.Position=UDim2.new(0,bounds.margin,1,-(if not desktop then bounds.margin+bounds.stick+bounds.gap else bounds.margin))
    end
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize); resize()
    local connections: {RBXScriptConnection}={}
    local watched: Model?=nil
    local function bind(character: Model?)
        for _,c in ipairs(connections) do c:Disconnect() end; table.clear(connections); watched=character
        local function update()
            local gold=if character then tonumber(character:GetAttribute("Gold")) else nil
            gui.Enabled=character~=nil and character:GetAttribute("LifeState")=="Alive" and gold~=nil
            number.Text=string.format("%d",gold or 0)
            local content=TextService:GetTextSize(number.Text,number.TextSize,number.Font,Vector2.new(10000,AMOUNT_HEIGHT))
            plate.Size=UDim2.fromOffset(AMOUNT_X+AMOUNT_PADDING+math.ceil(content.X),COIN_SIZE)
        end
        if character then
            for _,key in ipairs({"Gold","LifeState"}) do table.insert(connections,character:GetAttributeChangedSignal(key):Connect(update)) end
        end
        update()
    end
    player.CharacterAdded:Connect(bind); player.CharacterRemoving:Connect(function(c) if watched==c then bind(nil) end end); bind(player.Character)

    -- Temporary desktop inventory uses the existing coin artwork as its toggle.
    if desktop then
        gui:SetAttribute("DevInventoryState","initializing")
        task.spawn(function()
            local ok, err=pcall(function()
                local folder=script.Parent.Parent:WaitForChild("inventory",15)
                local module=folder and folder:WaitForChild("DevInventoryController",15)
                assert(module,"missing DevInventoryController; check Rojo Sync")
                require(module).Attach(gui, plate, coin)
            end)
            if not ok then
                gui:SetAttribute("DevInventoryState","startup_error")
                warn("[game1][dev-inventory] startup failed: "..tostring(err))
            end
        end)
    end
end
return table.freeze(View)
