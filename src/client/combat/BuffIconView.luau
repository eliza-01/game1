--!strict
-- Shared buff tile renderer for receipts, active strip and shop.
local View={}
local HudIcons=require(script.Parent.Parent:WaitForChild("HudIcons"))
function View.Create(parent: Instance,row: any,size: number,zIndex: number?,square: boolean?): Frame
    local frame=Instance.new("Frame"); frame.Name=row.name; frame.Size=UDim2.fromOffset(size,size); frame.BackgroundColor3=Color3.fromRGB(26,29,37); frame.BorderSizePixel=0; frame.ZIndex=zIndex or 1; frame.Parent=parent
    if not square then
        local corner=Instance.new("UICorner"); corner.CornerRadius=UDim.new(0,4); corner.Parent=frame
        local stroke=Instance.new("UIStroke"); stroke.Color=row.color; stroke.Thickness=1.5; stroke.Parent=frame
    end
    local key="status."..row.id
    local familyKey=if row.grade and row.effect then "status.skill_"..row.effect.."_d" else nil
    if familyKey and not HudIcons.Has(key) and HudIcons.Has(familyKey) then key=familyKey end
    if HudIcons.Has(key) then
        -- Explicit editor assignment always wins. The shared atlas renderer
        -- handles fetch/preload/late readiness and never overlays a legacy mask.
        HudIcons.Mount(frame,key,Color3.fromRGB(255,255,255),1)
        frame:SetAttribute("Game1StatusIconSource","Atlas")
        frame:SetAttribute("Game1StatusIconKey",key)
        return frame
    end
    frame:SetAttribute("Game1StatusIconSource","Unassigned")
    frame:SetAttribute("Game1StatusIconKey",key)
    for y,line in ipairs(row.iconMask) do
        local x=1
        while x<=9 do
            if line:sub(x,x)=="#" then
                local first=x
                while x<=9 and line:sub(x,x)=="#" do x+=1 end
                local pixel=Instance.new("Frame"); pixel.BorderSizePixel=0; pixel.BackgroundColor3=row.color; pixel.ZIndex=frame.ZIndex+1
                pixel.Position=UDim2.fromScale(.14+(first-1)*.08,.14+(y-1)*.08); pixel.Size=UDim2.fromScale((x-first)*.08,.08); pixel.Parent=frame
            else x+=1 end
        end
    end
    return frame
end
return table.freeze(View)
