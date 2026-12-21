--!strict
-- Bounds of the persistent quickbar, shared by contextual screen HUD owners.
-- GuiObject.AbsolutePosition uses CoreUI coordinates across inset profiles.
local Bounds = {}

local function resolve(playerGui: PlayerGui): (ScreenGui?, GuiObject?)
    local screen=playerGui:FindFirstChild("Game1DevInventory")
    if not screen or not screen:IsA("ScreenGui") then return nil,nil end
    local child=screen:FindFirstChild("Hotbar")
    return screen,if child and child:IsA("GuiObject") then child else nil
end

function Bounds.Get(playerGui: PlayerGui): (Vector2?, Vector2?)
    local screen,bar=resolve(playerGui)
    if not screen or not screen.Enabled or not bar or not bar.Visible then return nil,nil end
    local size=bar.AbsoluteSize
    if size.X<=0 or size.Y<=0 then return nil,nil end
    return bar.AbsolutePosition,size
end

local function disconnect(watch: {RBXScriptConnection})
    for _, connection in watch do connection:Disconnect() end
    table.clear(watch)
end

function Bounds.Watch(playerGui: PlayerGui, changed: () -> ()): () -> ()
    local currentScreen: ScreenGui? = nil
    local currentBar: GuiObject? = nil
    local screenWatch: {RBXScriptConnection} = {}
    local barWatch: {RBXScriptConnection} = {}
    local alive=true
    local function refresh()
        if alive then changed() end
    end
    local function sync()
        if not alive then return end
        local screen,bar=resolve(playerGui)
        if screen~=currentScreen then
            disconnect(screenWatch)
            currentScreen=screen
            if screen then
                local function childrenChanged(child: Instance)
                    if child.Name=="Hotbar" then sync() end
                end
                table.insert(screenWatch,screen.ChildAdded:Connect(childrenChanged))
                table.insert(screenWatch,screen.ChildRemoved:Connect(childrenChanged))
                table.insert(screenWatch,screen:GetPropertyChangedSignal("Enabled"):Connect(refresh))
            end
        end
        if bar~=currentBar then
            disconnect(barWatch)
            currentBar=bar
            if bar then
                for _, prop in {"AbsolutePosition","AbsoluteSize","Visible"} do
                    table.insert(barWatch,bar:GetPropertyChangedSignal(prop):Connect(refresh))
                end
            end
        end
        refresh()
    end
    local function childChanged(child: Instance)
        if child.Name=="Game1DevInventory" then sync() end
    end
    local added=playerGui.ChildAdded:Connect(childChanged)
    local removed=playerGui.ChildRemoved:Connect(childChanged)
    sync()
    return function()
        if not alive then return end
        alive=false
        added:Disconnect();removed:Disconnect()
        disconnect(screenWatch);disconnect(barWatch)
    end
end

return table.freeze(Bounds)

