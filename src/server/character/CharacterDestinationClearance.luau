-- Server checks the character navigation volume against collidable geometry.
local Workspace = game:GetService("Workspace")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
    :WaitForChild("character"):WaitForChild("CharacterConfig"))
local Clearance = {}
function Clearance.IsClear(character, frame, allowAirborne)
    if not allowAirborne then
        local ray=RaycastParams.new()
        ray.FilterType=Enum.RaycastFilterType.Exclude
        ray.FilterDescendantsInstances={character}
        ray.RespectCanCollide=true
        local ground=frame.Position - Vector3.new(0,Config.RootAnchorOffset,0)
        local support=Workspace:Raycast(ground + Vector3.new(0,0.5,0),Vector3.new(0,-1.5,0),ray)
        if not support or support.Normal.Y < 0.7 or math.abs(support.Position.Y-ground.Y)>0.5 then return false end
    end
    local params=OverlapParams.new()
    params.FilterType=Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances={character}
    params.RespectCanCollide=true
    local boxFrame=frame * CFrame.new(0,Config.NavigationCenterOffset-Config.RootAnchorOffset,0)
    for _, part in Workspace:GetPartBoundsInBox(boxFrame,Config.NavigationRootSize,params) do
        if part.CanCollide then return false end
    end
    return true
end
return table.freeze(Clearance)
