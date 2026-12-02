-- Client-only player presentation. One low-frequency observer in the existing
-- world LOD scheduler; no per-player frame loops, remotes or server mutations.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Reach = require(Shared:WaitForChild("world"):WaitForChild("MnpcLodPolicy"))
local AttackConfig = require(Shared:WaitForChild("combat"):WaitForChild("AttackConfig"))
local Mask = require(script.Parent.Parent:WaitForChild("actor"):WaitForChild("ActorPresentationMask"))
local Distances = require(script.Parent:WaitForChild("CharacterLodDistances"))
local Lod = {Attribute = "Game1PlayerLocalLod"}
local hidden = {}
local elapsed = math.huge
local function rootOf(model)
    if not model or not model:IsDescendantOf(Workspace) then return nil end
    local root = model:FindFirstChild("RootCollider") or model:FindFirstChild("NavigationRoot") or model.PrimaryPart
    return root and root:IsA("BasePart") and root:IsDescendantOf(model) and root or nil
end
function Lod.Visible(model)
    return hidden[model] == nil
end
local function restore(model)
    local mask = hidden[model]
    if not mask then return end
    hidden[model] = nil
    mask:Destroy()
    model:SetAttribute(Lod.Attribute, nil)
end
local function hide(model)
    if hidden[model] then return end
    hidden[model] = Mask.new(model)
    model:SetAttribute(Lod.Attribute, "HIDDEN")
end
function Lod.Observe(dt)
    elapsed = elapsed + dt
    if elapsed < .25 then return end
    elapsed = 0
    local owner = Players.LocalPlayer
    local own = owner and owner.Character
    local ownRoot = rootOf(own)
    local camera = Workspace.CurrentCamera
    local ownPosition = ownRoot and ownRoot.Position
    local cameraPosition = camera and camera.CFrame.Position
    local seen = {}
    for _, player in ipairs(Players:GetPlayers()) do
        local model = player.Character
        if player ~= owner and model and model:GetAttribute("CustomCharacter") == true then
            seen[model] = true
            local root = rootOf(model)
            local shouldHide = false
            if root and ownPosition and cameraPosition then
                local position = root.Position
                local bodyDistance = (position - ownPosition).Magnitude
                local viewDistance = (position - cameraPosition).Magnitude
                local extent = root.Size.Magnitude * .5 + ownRoot.Size.Magnitude * .5
                local localReach = Reach.AttackReach(own:GetAttribute("AttackRadius"), extent, AttackConfig.Range, AttackConfig.MaxAimDistance)
                local remoteReach = Reach.AttackReach(model:GetAttribute("AttackRadius"), extent, AttackConfig.Range, AttackConfig.MaxAimDistance)
                shouldHide = Distances.Hidden(math.min(bodyDistance, viewDistance), hidden[model] ~= nil,
                    bodyDistance <= math.max(localReach, remoteReach))
            end
            if shouldHide then hide(model) else restore(model) end
        end
    end
    for model in pairs(hidden) do if not seen[model] then restore(model) end end
end
function Lod.Reset()
    for model in pairs(hidden) do restore(model) end
    elapsed = math.huge
end
return table.freeze(Lod)
