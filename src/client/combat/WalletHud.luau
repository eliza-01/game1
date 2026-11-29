--!strict
-- Read-only projection of the server's existing Gold attribute.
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
    local gui=Instance.new("ScreenGui"); gui.Name="Game1Wallet"; gui.ResetOnSpawn=false; gui.DisplayOrder=20; gui.Enabled=false
    gui.ScreenInsets=Enum.ScreenInsets.CoreUISafeInsets; gui.Parent=player:WaitForChild("PlayerGui")
    local plate=Instance.new("Frame"); plate.Name="Gold"; plate.AnchorPoint=Vector2.new(0,1); plate.Size=UDim2.fromOffset(116,COIN_SIZE)
    plate.BackgroundTransparency=1; plate.Active=false
    plate:SetAttribute("WorldInputPassthrough",true); plate.Parent=gui
    local coin=Instance.new("Frame"); coin.Size=UDim2.fromOffset(COIN_SIZE,COIN_SIZE); coin.Position=UDim2.fromOffset(0,0); coin.BackgroundTransparency=1; coin.Active=false; coin.Parent=plate
    Icons.Mount(coin,"Coins",nil,1)
    local valuePlate=Instance.new("Frame"); valuePlate.Name="AmountBackground"; valuePlate.Position=UDim2.fromOffset(AMOUNT_X,(COIN_SIZE-AMOUNT_HEIGHT)/2); valuePlate.Size=UDim2.new(1,-AMOUNT_X,0,AMOUNT_HEIGHT); valuePlate.Active=false; Theme.Apply(valuePlate); valuePlate.Parent=plate
    local corner=Instance.new("UICorner"); corner.CornerRadius=UDim.new(0,8); corner.Parent=valuePlate
    local number=Instance.new("TextLabel"); number.BackgroundTransparency=1; number.Position=UDim2.fromOffset(6,0); number.Size=UDim2.new(1,-12,1,0); number.Font=Enum.Font.GothamBold; number.TextSize=17; number.TextXAlignment=Enum.TextXAlignment.Left; number.TextColor3=Color3.fromRGB(255,222,135); number.TextTruncate=Enum.TextTruncate.AtEnd; number.Parent=valuePlate
    local function resize()
        local bounds=Layout.Resolve(gui.AbsoluteSize.X,gui.AbsoluteSize.Y)
        plate.Position=UDim2.new(0,bounds.margin,1,-(if Input.TouchEnabled then bounds.margin+bounds.stick+bounds.gap else bounds.margin))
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
end
return table.freeze(View)
