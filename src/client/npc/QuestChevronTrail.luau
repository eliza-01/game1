--!strict
local Trail = {}
local THICKNESS = 0.18
local LIFT = 0.20
local COLOR = Color3.fromRGB(100, 230, 255)
local ARM_ANGLE = math.atan2(0.52, 0.72)
local ARM_LENGTH = math.sqrt(0.52^2 + 0.72^2)

function Trail.Create(count: number)
    local folder = Instance.new("Folder")
    folder.Name = "QuestDirectionGuide"
    local function part(name: string, size: Vector3): BasePart
        local item = Instance.new("Part")
        item.Name = name
        item.Size = size
        item.Anchored = true
        item.CanCollide = false
        item.CanTouch = false
        item.CanQuery = false
        item.CastShadow = false
        item.Material = Enum.Material.Neon
        item.Color = COLOR
        item.Transparency = 1
        item.Parent = folder
        return item
    end
    local markers = {}
    for i = 1, count do
        markers[i] = {
            part("ChevronLeft", Vector3.new(0.30, THICKNESS, ARM_LENGTH)),
            part("ChevronRight", Vector3.new(0.30, THICKNESS, ARM_LENGTH)),
        }
    end
    folder.Parent = workspace
    local function hide(index: number)
        for _, piece in markers[index] do piece.Transparency = 1 end
    end
    return {
        Destroy = function() folder:Destroy() end,
        Hide = hide,
        Draw = function(index: number, point: Vector3, normal: Vector3, direction: Vector3, opacity: number)
            local heading = direction - normal * direction:Dot(normal)
            if heading.Magnitude < 0.01 then hide(index); return end
            local lifted = point + Vector3.yAxis * LIFT
            local frame = CFrame.lookAt(lifted, lifted + heading, normal)
            local pieces = markers[index]
            pieces[1].CFrame = frame * CFrame.new(-.26, 0, -.10) * CFrame.Angles(0, -ARM_ANGLE, 0)
            pieces[2].CFrame = frame * CFrame.new(.26, 0, -.10) * CFrame.Angles(0, ARM_ANGLE, 0)
            pieces[1].Transparency = 1 - opacity * .92
            pieces[2].Transparency = pieces[1].Transparency
        end,
    }
end

return table.freeze(Trail)
