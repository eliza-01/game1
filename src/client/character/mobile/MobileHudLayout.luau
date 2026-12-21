-- Runtime adapter: action owner and nearby docks use the same authored mobile geometry.
local Layout = require(script.Parent:WaitForChild("MobileLayout"))
local Controls = require(script.Parent.Parent.Parent:WaitForChild("HudControlView"))
local MobileHudLayout = table.clone(Layout)

local attack,jump,aim=Controls.FramePx("Attack",true),Controls.FramePx("Jump",true),Controls.FramePx("Aim",true)
local request=if attack>0 or jump>0 or aim>0 then table.freeze({Attack=attack,Jump=jump,Aim=aim}) else nil

function MobileHudLayout.Resolve(width,height,reserveHotbar)
    return Layout.Resolve(width,height,reserveHotbar,if reserveHotbar then request else nil)
end

function MobileHudLayout.Context(width,height,panelHeight,preferredWidth)
    return Layout.Context(width,height,panelHeight,preferredWidth,request)
end

function MobileHudLayout.InteractionIcons(width,height,preferredSize)
    return Layout.InteractionIcons(width,height,preferredSize,request)
end

return table.freeze(MobileHudLayout)
