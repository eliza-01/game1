-- World actions use the same Core-safe coordinate system as the combat and
-- action-shortcut buttons. Reflow only when the dock is laid out.
local root = script.Parent.Parent
local Mobile = require(root:WaitForChild("character"):WaitForChild("mobile"):WaitForChild("MobileHudLayout"))
local Controls = require(root:WaitForChild("HudControlView"))
local Weapons = require(root:WaitForChild("weapon"):WaitForChild("MobileWeaponSlotBounds"))
local Dock = {}
local CLEARANCE = 10
local RIGHT_MARGIN = 8
local MIN_TOUCH_EDGE = 44

-- Coordinates and sizes match the respective live button owners, with the
-- same authored device offsets. Empty action cells still reserve their lane.
local function occupied(width,height,origin)
    local hud=Mobile.Resolve(width,height,true)
    local list={}
    local function shifted(control,x,y,w,h)
        local pos=Controls.Position(control,UDim2.fromOffset(-x,-y),true)
        list[#list+1]={x=-pos.X.Offset,y=-pos.Y.Offset,w=w,h=h}
    end
    for _,entry in {{"Attack",hud.attack},{"Jump",hud.jump},{"Aim",hud.aim}} do
        local name,box=entry[1],entry[2]
        shifted(name,box.x,box.y,box.size,box.size)
    end
    for _,box in ipairs(hud.skills) do shifted("ActionShortcuts",box.x,box.y,box.size,box.size) end
    local footer=hud.footer
    shifted("QuickbarSlots",(width-footer.width)/2,footer.bottom,footer.width,footer.size)
    list[#list+1]={x=width-hud.margin-hud.stick,y=hud.stickBottom,w=hud.stick,h=hud.stick}
    -- Closed menu owns the upper-right corner; the wallet is on the left.
    if hud.topRight then
        list[#list+1]={x=0,y=height-hud.topRight.height,w=hud.topRight.menu+2,h=hud.topRight.height}
        local walletHeight=math.max(hud.topRight.coin,32)
        local walletWidth=math.min(math.max(0,width-Mobile.WalletLeft),hud.topRight.coin+132)
        list[#list+1]={x=width-Mobile.WalletLeft-walletWidth,y=height-Mobile.WalletTop-walletHeight,w=walletWidth,h=walletHeight}
    end
    for _,box in ipairs(Weapons.Current(origin or Vector2.zero,width,height)) do table.insert(list,box) end
    return list
end

-- Nearest valid rectangle to the familiar right-side location. Boundaries
-- of the occupied rectangles plus the original anchor are sufficient; no
-- frame listeners, GUI scans, allocations during world polling, or ray work.
local function fit(width,height,w,h,x0,y0,boxes,rightOnly)
    if w<1 or h<1 or w>width or h>height then return nil end
    local function clear(x,y)
        for _,box in ipairs(boxes) do
            if x<box.x+box.w+CLEARANCE and x+w+CLEARANCE>box.x
                and y<box.y+box.h+CLEARANCE and y+h+CLEARANCE>box.y then return false end
        end
        return true
    end
    local maxX,maxY=width-w,height-h
    local x,y=math.clamp(x0,0,maxX),math.clamp(y0,0,maxY)
    if clear(x,y) then return x,y end
    local xs,ys={x,0,maxX},{y,0,maxY}
    for _,box in ipairs(boxes) do
        table.insert(xs,math.clamp(box.x-w-CLEARANCE,0,maxX))
        table.insert(xs,math.clamp(box.x+box.w+CLEARANCE,0,maxX))
        table.insert(ys,math.clamp(box.y-h-CLEARANCE,0,maxY))
        table.insert(ys,math.clamp(box.y+box.h+CLEARANCE,0,maxY))
    end
    local bestX,bestY,best=nil,nil,math.huge
    if rightOnly then
        for _,candidateY in ipairs(ys) do
            local score=math.abs(candidateY-y)+math.max(0,y-candidateY)*.8
            if score<best and clear(x,candidateY) then bestY,best=candidateY,score end
        end
        if bestY~=nil then return x,bestY end
        return nil
    end
    for _,candidateX in ipairs(xs) do
        for _,candidateY in ipairs(ys) do
            local score=math.abs(candidateX-x)*1.1 + math.abs(candidateY-y)
                + math.max(0,y-candidateY)*.8
            if score<best and clear(candidateX,candidateY) then
                bestX,bestY,best=candidateX,candidateY,score
            end
        end
    end
    return bestX,bestY
end

function Dock.Icons(width,height,left,right,touch,origin,info)
    if touch==false then
        local count=(if left>0 then 1 else 0)+(if right>0 then 1 else 0)+(if info and info>0 then 1 else 0)
        if count==0 then return nil end
        local gap=if count>1 then CLEARANCE else 0
        local cap=math.max(1,math.floor((width-RIGHT_MARGIN-gap*(count-1))/count))
        local a,b,c=math.min(left,cap),math.min(right,cap),math.min(info or 0,cap)
        local h=math.max(a,b,c)
        return {x=RIGHT_MARGIN,y=math.max(0,(height-h)/2),width=a+b+c+gap*(count-1),height=h,gap=gap,left=a,right=b,info=c}
    end
    local wanted=math.max(left,right,info or 0)
    local seed=Mobile.InteractionIcons(width,height,wanted)
    local boxes=occupied(width,height,origin)
    local function at(size,rightOnly)
        local a,b,c=math.min(left,size),math.min(right,size),math.min(info or 0,size)
        local count=(if a>0 then 1 else 0)+(if b>0 then 1 else 0)+(if c>0 then 1 else 0)
        local gap=if count>1 then seed.gap else 0
        local w,h=a+b+c+gap*(count-1),math.max(a,b,c)
        local x,y=fit(width,height,w,h,RIGHT_MARGIN,seed.y,boxes,rightOnly)
        if x~=nil then return {x=x,y=y,width=w,height=h,gap=gap,left=a,right=b,info=c} end
        return nil
    end
    local function largest(rightOnly)
        local requested=at(wanted,rightOnly)
        if requested then return requested end
        local floor=math.min(wanted,MIN_TOUCH_EDGE)
        local best=at(floor,rightOnly)
        if not best then return nil end
        -- At a fixed right edge, feasibility is monotonic as the row shrinks.
        -- Never shrink to an unreadable target to force an edge placement.
        local lo,hi=floor+1,wanted-1
        while lo<=hi do
            local edge=math.floor((lo+hi)/2)
            local candidate=at(edge,rightOnly)
            if candidate then best,lo=candidate,edge+1 else hi=edge-1 end
        end
        return best
    end
    return largest(true) or largest(false)
end

function Dock.Text(width,height,wanted,panelHeight,origin)
    local seed=Mobile.Context(width,height,panelHeight)
    local w=math.min(seed.width,wanted)
    local x,y=fit(width,height,w,panelHeight,seed.x,seed.y,occupied(width,height,origin))
    if x==nil then return nil end
    return {x=x,y=y,width=w,height=panelHeight}
end

-- Desktop group center is 75% from the left and 30% from the top of
-- the actual Core-safe rectangle. Saved X/Y moves the whole row once.
function Dock.Desktop(width,height,w,h,offsetX,offsetY)
    return Dock.Position(UDim2.new(.75,offsetX,.30,offsetY),Vector2.new(.5,.5),width,height,w,h,false)
end

-- Move the group once as a unit. Existing world-screen settings are the
-- offset base; the HUD-owned authored position is intentionally allowed
-- to overlap other UI but may not move the hitboxes off the visible screen.
function Dock.Position(base,anchor,width,height,panelWidth,panelHeight,touch)
    local pos=Controls.Position("WorldButtonGroup",base,touch)
    if width<=0 or height<=0 then return pos end
    local left=width*pos.X.Scale+pos.X.Offset-panelWidth*anchor.X
    local top=height*pos.Y.Scale+pos.Y.Offset-panelHeight*anchor.Y
    local x=math.clamp(left,0,math.max(0,width-panelWidth))
    local y=math.clamp(top,0,math.max(0,height-panelHeight))
    if x==left and y==top then return pos end
    return UDim2.new(pos.X.Scale,pos.X.Offset+x-left,pos.Y.Scale,pos.Y.Offset+y-top)
end

Dock.Changed=Weapons.Changed
return table.freeze(Dock)
