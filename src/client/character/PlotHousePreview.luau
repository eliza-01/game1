--!strict
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Preview = {}

function Preview.Create()
    local progress = Instance.new("NumberValue")
    local original: {[BasePart]: number} = {}
    local replacement: {BasePart} = {}
    local clone: Model? = nil
    local tween: Tween? = nil

    local function clear()
        if tween then tween:Cancel(); tween = nil end
        for part, value in original do part.LocalTransparencyModifier = value end
        table.clear(original)
        table.clear(replacement)
        if clone then clone:Destroy(); clone = nil end
    end
    progress.Changed:Connect(function(value)
        for part, base in original do
            part.LocalTransparencyModifier = base + (1 - base) * value
        end
        for _, part in replacement do part.LocalTransparencyModifier = 1 - value end
    end)

    return {
        Clear = clear,
        Show = function(houses: Instance?, source: Model?)
            clear()
            progress.Value = 0
            if houses then
                for _, model in houses:GetChildren() do
                    if model:GetAttribute("Game1SettlementDecoration") ~= true then continue end
                    for _, part in model:GetDescendants() do
                        if part:IsA("BasePart") then original[part] = part.LocalTransparencyModifier end
                    end
                end
            end
            if source then
                local model = source:Clone()
                model:SetAttribute("Game1SettlementDecoration", true)
                for _, part in model:GetDescendants() do
                    if part:IsA("BasePart") then
                        part.CanCollide = false
                        part.CanTouch = false
                        part.CanQuery = false
                        part.LocalTransparencyModifier = 1
                        table.insert(replacement, part)
                    end
                end
                clone = model
                model.Parent = Workspace.CurrentCamera
            end
            tween = TweenService:Create(progress, TweenInfo.new(0.4), {Value = 1})
            tween:Play()
        end,
    }
end

return table.freeze(Preview)
