--!strict
-- Gold projection; the existing coin Frame is the desktop inventory hit target.
local Players=game:GetService("Players")
local Input=game:GetService("UserInputService")
local TextService=game:GetService("TextService")
local root=script.Parent.Parent
local characterRoot=assert(root:WaitForChild("character",10),"character folder missing")
local mobileRoot=assert(characterRoot:WaitForChild("mobile",10),"mobile layout folder missing")
local Layout=require(assert(mobileRoot:WaitForChild("MobileLayout",10),"MobileLayout missing"))
local Theme=require(assert(root:WaitForChild("HudButtonTheme",10),"HudButtonTheme missing"))
local Icons=require(assert(root:WaitForChild("HudIcons",10),"HudIcons missing"))
local View={}
local COIN_SIZE=56
local AMOUNT_HEIGHT=32
local GAP=2
local AMOUNT_PADDING=12
local AMOUNT_X=COIN_SIZE+GAP
function View.Start()
    local player=Players.LocalPlayer
    local playerGui=player:WaitForChild("PlayerGui")
    if playerGui:FindFirstChild("Game1Wallet") then return end
    -- TouchEnabled is a hardware capability, not a phone identifier.
    local desktop=not Input.TouchEnabled or Input.KeyboardEnabled
    local gui=Instance.new("ScreenGui"); gui.Name="Game1Wallet"; gui.ResetOnSpawn=false; gui.DisplayOrder=20; gui.Enabled=false
    gui.ScreenInsets=Enum.ScreenInsets.CoreUISafeInsets; gui.Parent=playerGui
    gui:SetAttribute("WalletRevision","M802g")
    local plate=Instance.new("Frame"); plate.Name="Gold"; plate.AnchorPoint=Vector2.new(0,1); plate.Size=UDim2.fromOffset(116,COIN_SIZE)
    plate.BackgroundTransparency=1; plate.Active=false
    -- The wallet is HUD, not a touch movement/camera surface. In particular,
    -- do not put a passthrough ancestor above the interactive coin.
    plate.Parent=gui
    local coin=Instance.new("Frame"); coin.Name="Coin"; coin.Size=UDim2.fromOffset(COIN_SIZE,COIN_SIZE); coin.Position=UDim2.fromOffset(0,0)
    coin.BackgroundTransparency=1; coin.Active=true; coin.Parent=plate
    Icons.Mount(coin,"Coins",nil,1)
    local valuePlate=Instance.new("Frame"); valuePlate.Name="AmountBackground"; valuePlate.Position=UDim2.fromOffset(AMOUNT_X,(COIN_SIZE-AMOUNT_HEIGHT)/2); valuePlate.Size=UDim2.new(1,-AMOUNT_X,0,AMOUNT_HEIGHT); valuePlate.Active=false; Theme.Apply(valuePlate); valuePlate.Parent=plate
    local corner=Instance.new("UICorner"); corner.CornerRadius=UDim.new(0,8); corner.Parent=valuePlate
    local number=Instance.new("TextLabel"); number.Name="Amount"; number.BackgroundTransparency=1; number.Position=UDim2.fromOffset(6,0); number.Size=UDim2.new(1,-12,1,0); number.Font=Enum.Font.GothamBold; number.TextSize=17; number.TextXAlignment=Enum.TextXAlignment.Left; number.TextColor3=Color3.fromRGB(255,222,135); number.TextTruncate=Enum.TextTruncate.AtEnd; number.Parent=valuePlate
    local function resize()
        local bounds=Layout.Resolve(gui.AbsoluteSize.X,gui.AbsoluteSize.Y)
        plate.Position=UDim2.new(0,bounds.margin,1,-(if not desktop then bounds.margin+bounds.stick+bounds.gap else bounds.margin))
    end
    gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize); resize()
    local connections: {RBXScriptConnection}={}
    local watched: Model?=nil
    local inventoryStarted=false
    if desktop then gui:SetAttribute("DevInventoryState","waiting_character") end
    local function startInventory()
        if not desktop or inventoryStarted then return end
        inventoryStarted=true
        gui:SetAttribute("DevInventoryState","initializing")
        task.spawn(function()
            local ok, err=pcall(function()
                local folder=root:WaitForChild("inventory",15)
                local module=folder and folder:WaitForChild("DevInventoryController",15)
                assert(module,"missing DevInventoryController; check Rojo Sync")
                if gui.Parent then require(module).Attach(gui, plate, coin) end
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
            number.Text=gold ~= nil and string.format("%d",gold) or "—"
            gui:SetAttribute("WalletState", not gui.Enabled and "waiting_character" or (gold == nil and "waiting_gold" or "ready"))
            local content=TextService:GetTextSize(number.Text,number.TextSize,number.Font,Vector2.new(10000,AMOUNT_HEIGHT))
            plate.Size=UDim2.fromOffset(AMOUNT_X+AMOUNT_PADDING+math.ceil(content.X),COIN_SIZE)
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
        added:Disconnect(); removing:Disconnect()
        for _,c in ipairs(connections) do c:Disconnect() end; table.clear(connections)
    end)
    bind(player.Character)

end
return table.freeze(View)
