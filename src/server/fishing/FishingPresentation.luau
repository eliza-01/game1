-- Replicated visual Parts only. Inventory is the single reward owner.
local Debris=game:GetService("Debris")
local RS=game:GetService("ReplicatedStorage")
local Shared=RS:WaitForChild("Game1Shared").fishing
local Models=require(Shared.FishModels)
local Water=require(Shared.FishingWater)
local Profile=require(Shared.FishingProfile)
local Presentation={}
local folder
local function host()
    if not folder or not folder.Parent then
        folder=Instance.new("Folder");folder.Name="Game1FishingVisuals";folder.Parent=workspace
    end
    return folder
end
function Presentation.Bobber(point)
    local p=Instance.new("Part")
    p.Name="FishingBobber";p.Shape=Enum.PartType.Ball;p.Size=Vector3.new(.45,.45,.45)
    p.Color=Color3.fromRGB(228,87,68);p.Material=Enum.Material.SmoothPlastic
    p.Anchored=true;p.CanCollide=false;p.CanTouch=false;p.CanQuery=false;p.CastShadow=false
    p.Position=point+Vector3.yAxis*.12;p.Parent=host()
    return p
end
function Presentation.Tug(bobber,point)
    if not bobber or not bobber.Parent then return end
    bobber.Position=point-Vector3.yAxis*.15
    task.delay(.18,function()
        if bobber.Parent then bobber.Position=point+Vector3.yAxis*.12 end
    end)
end
function Presentation.Fish(character,root,speciesId)
    local ground=Water.GroundRight(character,root)
    if not ground then return nil end
    local part=Models.Create(speciesId)
    if not part then return nil end
    part.CFrame=CFrame.new(ground+Vector3.yAxis*(part.Size.Y*.5+.02))*root.CFrame.Rotation
    part.Parent=host()
    Debris:AddItem(part,Profile.DisplaySeconds)
    return part
end
return table.freeze(Presentation)
