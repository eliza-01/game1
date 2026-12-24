-- Pure geometry: all coordinates are relative to CoreUISafeInsets, in pixels.
-- Both the combat HUD and context prompt use this same layout contract.
local Layout = {HotbarSlots = 5, ActionShortcutSlots = 4, InventoryButtonSize = 44, InventoryButtonGap = 4}

-- Bottom edge of CoreUISafeInsets, centered even in portrait and notch layouts.
function Layout.Hotbar(width, preferred, sideSpace)
    local gap, bottom = 4, 10
    local edge = if preferred and preferred>0 then math.min(72,preferred) else 48
    local size = math.clamp(math.floor((width - math.max(16, 2*(sideSpace or 0)) - gap * (Layout.HotbarSlots-1))/Layout.HotbarSlots),1,edge)
    return {size=size, gap=gap, bottom=bottom, width=Layout.HotbarSlots*(size+gap)-gap}
end

local function nativeLayout(width, height)
    -- One scale for the whole cluster: preserve the reference proportions.
    -- The width cap keeps the floating stick and action cluster independent.
    local short = math.max(1, math.min(width, height))
    local attack = math.max(1, math.floor(math.min(short * .25, width / 4.1, 120)))
    local secondary = math.max(1, math.floor(attack * .46))
    local skill = secondary
    local stick = math.max(1, math.floor(attack * 1.06))
    local margin = math.floor(attack * .12)
    local gap = math.max(1, math.floor(attack * .12))
    local attackRight = 2
    local bottom = math.floor(attack * .07)
    -- Scale the actual previous integer button size, not the unrounded ratio.
    local weapon = math.max(1, math.floor(math.max(1, math.floor(attack * .37)) * 1.7 + .5))
    local weaponMargin = 2 -- device-safe top/right edge; independent of scale
    local weaponGap = math.max(1, math.floor(attack * .06))
    local attackBox = {size = attack, x = attackRight, y = bottom}
    -- Right/bottom-relative polar coordinates, starting on the inner left.
    -- The arc is centred on Attack, not on the screen or on a separate row.
    local cx, cy = attackRight + attack/2, bottom + attack/2
    local arcRadius = attack * 1.28
    local lastAngle = math.acos((skill - attack) / (2 * arcRadius))
    local firstAngle = math.rad(10)
    local skills = {}
    local maxTop = attackBox.y + attack
    local maxLeft = attackBox.x + attack
    for i = 1, Layout.ActionShortcutSlots do
        local angle = firstAngle + (lastAngle - firstAngle) * (i-1) / 3
        local x = math.floor(cx + arcRadius * math.cos(angle) - skill/2 + .5)
        local y = math.floor(cy + arcRadius * math.sin(angle) - skill/2 + .5)
        if i == Layout.ActionShortcutSlots then x = attackRight end
        skills[i] = {size = skill, x = x, y = y}
        maxTop = math.max(maxTop, y + skill)
        maxLeft = math.max(maxLeft, x + skill)
    end
    local jumpBox = {size = secondary, x = skills[1].x, y = bottom}
    local aimBox = {size = secondary, x = jumpBox.x + secondary + gap, y = bottom}
    maxLeft = math.max(maxLeft, aimBox.x + secondary)
    local stickBottom = margin
    return {
        stick = stick,
        stickBottom = stickBottom,
        radius = stick * 0.58,
        margin = margin,
        gap = gap,
        attack = attackBox,
        jump = jumpBox,
        aim = aimBox,
        skills = skills,
        weapon = {size = weapon, gap = weaponGap, margin = weaponMargin,
            height = weaponMargin + 2*weapon + weaponGap, width = weaponMargin + 3*weapon + 2*weaponGap},
        clusterWidth = maxLeft - margin,
        contextBottom = maxTop + gap,
        contextWidth = math.floor(math.clamp(width * 0.36, 152, 230)),
    }
end

-- Each authored square is a real action hitbox. Keep the four reserved skill
-- slots on an arc above the resized combat row, then fit the whole cluster
-- against the safe viewport without reserving or moving the movement stick.
local function resizeDock(width,height,bounds,wanted)
    if not wanted or wanted<=0 then return bounds end
    local floor = math.min(wanted,bounds.skills[1].size)
    local gap=bounds.gap
    local function overlaps(x,y,size,other,otherSize)
        return x<other.x+otherSize+gap and x+size+gap>other.x and y<other.y+otherSize+gap and y+size+gap>other.y
    end
    local function fits(candidate)
        for i,box in ipairs(bounds.skills) do
            local x,y=box.x,box.y
            local left=width-x-candidate
            if left<bounds.margin+bounds.stick+gap or y+candidate+gap>height then return false end
            for _,control in {bounds.attack,bounds.jump,bounds.aim} do
                if overlaps(x,y,candidate,control,control.size) then return false end
            end
            for j=1,i-1 do
                if overlaps(x,y,candidate,bounds.skills[j],candidate) then return false end
            end
        end
        return true
    end
    local edge=math.max(floor,math.min(wanted,72))
    while edge>floor and not fits(edge) do edge-=1 end
    for _,box in ipairs(bounds.skills) do
        box.size=edge
        bounds.clusterWidth=math.max(bounds.clusterWidth,box.x+edge-bounds.margin)
        bounds.contextBottom=math.max(bounds.contextBottom,box.y+edge+gap)
    end
    return bounds
end

local function resolveSizes(width, height, request)
    local base = nativeLayout(width,height)
    if not request then return base end
    local function desired(value, default, maxSize)
        return if type(value) == "number" and value > 0 then math.clamp(value,1,maxSize) else default
    end
    local attackWanted=desired(request.Attack,base.attack.size,144)
    local jumpWanted=desired(request.Jump,base.jump.size,88)
    local aimWanted=desired(request.Aim,base.aim.size,88)
    if attackWanted==base.attack.size and jumpWanted==base.jump.size and aimWanted==base.aim.size then
        return resizeDock(width,height,base,request.ActionShortcuts)
    end
    if width<24 or height<24 then return base end
    local gap=base.gap
    local right=2
    local floorY=math.floor(base.stick*.07/1.06)
    local gutter=base.margin+base.stick+gap
    local function fitAxis(wanted,native,factor)
        return math.floor(if wanted>native then native+(wanted-native)*factor else wanted)
    end
    for step=0,12 do
        local factor=1-step/12
        local attackSize=fitAxis(attackWanted,base.attack.size,factor)
        local jumpSize=fitAxis(jumpWanted,base.jump.size,factor)
        local aimSize=fitAxis(aimWanted,base.aim.size,factor)
        local skillSize=math.max(1,math.floor(math.min(base.skills[1].size,attackSize*.46)))
        local attack={size=attackSize,x=right,y=floorY}
        local jump={size=jumpSize,x=attack.x+attack.size+gap,y=floorY}
        local aim={size=aimSize,x=jump.x+jump.size+gap,y=floorY}
        local rowTop=floorY+math.max(attackSize,jumpSize,aimSize)
        local cx,cy=right+attackSize/2,floorY+attackSize/2
        local radius=attackSize*1.28
        local first,last=math.rad(10),math.acos((skillSize-attackSize)/(2*radius))
        local skills={}
        local minBottom=math.huge
        for i=1,Layout.ActionShortcutSlots do
            local angle=first+(last-first)*(i-1)/(Layout.ActionShortcutSlots-1)
            local x=if i==Layout.ActionShortcutSlots then right else math.floor(cx+radius*math.cos(angle)-skillSize/2+.5)
            local y=math.floor(cy+radius*math.sin(angle)-skillSize/2+.5)
            skills[i]={size=skillSize,x=x,y=y}
            minBottom=math.min(minBottom,y)
        end
        local liftArc=math.max(0,rowTop+gap-minBottom)
        for _,box in ipairs(skills) do box.y+=liftArc end
        local boxes={attack,jump,aim,table.unpack(skills)}
        local maxLeft,maxTop=0,0
        for _,box in ipairs(boxes) do
            maxLeft,maxTop=math.max(maxLeft,box.x+box.size),math.max(maxTop,box.y+box.size)
        end
        if maxLeft<=width-gutter and maxTop+gap<=height then
            base.attack,base.jump,base.aim,base.skills=attack,jump,aim,skills
            base.clusterWidth=maxLeft-base.margin
            base.contextBottom=maxTop+gap
            return resizeDock(width,height,base,request.ActionShortcuts)
        end
    end
    return resizeDock(width,height,base,request.ActionShortcuts)
end

-- Touch HUD: one bottom-relative geometry for the combat cluster and
-- footer. The jump and attack are round; their centres are separated by
-- the sum of radii plus 3px along the 7:30 direction.
local function touchPlacement(width,height,request)
    local base=resolveSizes(width,height,request)
    local attack,jump,aim=base.attack,base.jump,base.aim
    local gap=base.gap
    local page=if request and request.HotbarPage and request.HotbarPage>0 then math.min(request.HotbarPage,math.floor(width*.20),math.floor(height*.20)) else 24
    local footer=Layout.Hotbar(width,request and request.Quickbar,math.max(aim.size,page)+4+2)
    local footLeft,footRight=(width-footer.width)/2,(width+footer.width)/2
    -- Preserve the authored footer and centre the autoattack on its right.
    aim.x=math.max(2,math.floor(width-footRight-4-aim.size))
    aim.y=math.max(0,math.floor(footer.bottom+(footer.size-aim.size)/2+.5))
    -- Anchor the entire combat arc to the jump's lower visible edge.
    -- Keep the 7:30 angle and 3px radial clearance between the circles.
    jump.y=5
    local delta=(attack.size/2+jump.size/2+3)/math.sqrt(2)
    attack.y=math.floor(jump.y+delta+jump.size/2-attack.size/2+.5)
    attack.x=2
    local cx=attack.x+attack.size/2
    local cy=attack.y+attack.size/2
    jump.x=math.floor(cx+delta-jump.size/2+.5)
    -- Preserve the skill arc around the new attack centre, including authored sizes.
    local radius=attack.size*1.28
    local skillSize=base.skills[1].size
    local first,last=math.rad(10),math.acos((skillSize-attack.size)/(2*radius))
    for i,box in ipairs(base.skills) do
        local angle=first+(last-first)*(i-1)/(Layout.ActionShortcutSlots-1)
        box.x=if i==Layout.ActionShortcutSlots then attack.x else math.floor(cx+radius*math.cos(angle)-box.size/2+.5)
        box.y=math.floor(cy+radius*math.sin(angle)-box.size/2+.5)
    end
    -- Lower the entire skill arc by 30px, retaining a minimum gap on
    -- unusually small safe viewports rather than covering Attack or Jump.
    local skillDrop=30
    for _,box in ipairs(base.skills) do
        skillDrop=math.min(skillDrop,box.y)
        for _,control in {attack,jump} do
            if box.x<control.x+control.size and box.x+box.size>control.x then
                skillDrop=math.min(skillDrop,math.max(0,box.y-control.y-control.size-3))
            end
        end
    end
    for _,box in ipairs(base.skills) do box.y-=skillDrop end
    local cluster={attack,jump,table.unpack(base.skills)}
    -- A very narrow or tall phone may put the jump above the footer. Lift
    -- the entire right cluster only by the extra clearance it actually needs.
    local extra=0
    for _,box in ipairs(cluster) do
        extra=math.max(extra,-box.y)
        local left=width-box.x-box.size
        if left<footRight+gap and left+box.size>footLeft-gap and box.y< footer.bottom+footer.size+gap and box.y+box.size>footer.bottom-gap then
            extra=math.max(extra,footer.bottom+footer.size+gap-box.y)
        end
        if box.x<aim.x+aim.size+gap and box.x+box.size+gap>aim.x and box.y<aim.y+aim.size+gap and box.y+box.size>aim.y-gap then
            extra=math.max(extra,aim.y+aim.size+gap-box.y)
        end
    end
    local maxLeft,maxTop=0,0
    for _,box in ipairs(cluster) do
        box.y+=extra
        maxLeft=math.max(maxLeft,box.x+box.size)
        maxTop=math.max(maxTop,box.y+box.size)
    end
    base.footer=footer
    base.topRight=Layout.MobileTopRight(width,height,request and request.Coins,request and request.InventoryToggle)
    base.stickBottom=base.margin+math.floor(base.stick*.7+.5)
    if base.margin+base.stick+gap>footLeft and base.stickBottom<footer.bottom+footer.size+gap then
        base.stickBottom=footer.bottom+footer.size+gap
    end
    base.stickBottom=math.min(base.stickBottom,math.max(0,height-base.stick))
    base.clusterWidth=maxLeft-base.margin
    base.contextBottom=maxTop+gap
    return base
end

local function fitsTouch(bounds,width,height)
    for _,box in {bounds.attack,bounds.jump,bounds.aim,table.unpack(bounds.skills)} do
        if box.x<0 or box.y<0 or box.x+box.size>width or box.y+box.size>height then return false end
        local left=width-box.x-box.size
        if left<bounds.margin+bounds.stick and left+box.size>bounds.margin
            and box.y<bounds.stickBottom+bounds.stick and box.y+box.size>bounds.stickBottom then return false end
    end
    return true
end

function Layout.Resolve(width,height,reserveHotbar,request)
    if not reserveHotbar then return resolveSizes(width,height,request) end
    local bounds=touchPlacement(width,height,request)
    if not request or fitsTouch(bounds,width,height) then return bounds end
    -- Preserve requested sizes on normal screens, reducing only the enlargement
    -- that cannot fit a short or narrow safe viewport. No per-frame work.
    local native=nativeLayout(width,height)
    local defaults={Attack=native.attack.size,Jump=native.jump.size,Aim=native.aim.size,ActionShortcuts=native.skills[1].size,Quickbar=48,HotbarPage=24}
    for step=1,12 do
        local fitted=table.clone(request)
        for name,default in pairs(defaults) do
            local value=request[name]
            if value and value>default then fitted[name]=math.floor(default+(value-default)*(1-step/12)) end
        end
        bounds=touchPlacement(width,height,fitted)
        if fitsTouch(bounds,width,height) then break end
    end
    return bounds
end

-- The resting stick is still usable in the raised part of the screen. The
-- existing floating activation region and free-look region remain intact.
function Layout.IsRestStickZone(x,y,width,height,bounds)
    return x>=bounds.margin and x<=bounds.margin+bounds.stick
        and y>=height-bounds.stickBottom-bounds.stick and y<=height-bounds.stickBottom
end

-- A shared top-right dock footprint; its amount width grows independently.
Layout.TopRightMargin=2
Layout.TopRightTop=0
Layout.WalletTop=74
Layout.WalletLeft=20
function Layout.MobileTopRight(width,height,coinRequested,inventoryRequested)
    local coinLimit=math.max(16,math.floor(math.min(84,width*.23,height*.20)))
    local coin=if coinRequested and coinRequested>0 then math.min(coinRequested,coinLimit) else 56
    local inventoryLimit=math.max(1,math.min(84,math.floor(width*.23),math.floor(height*.31)))
    local inventory=if inventoryRequested and inventoryRequested>0 then math.min(inventoryRequested,inventoryLimit) else Layout.InventoryButtonSize
    return {coin=coin,menu=coin,inventory=inventory,height=Layout.TopRightTop+coin}
end

-- Search the usual lane above combat, then the narrow lane left of the
-- reflowed cluster. The latter must also clear the stick and centered footer.
local function contextLanes(width,height,bounds,preferredWidth)
    local gap=math.max(1,bounds.gap)
    local footer=bounds.footer or Layout.Hotbar(width)
    local footLeft,footRight=(width-footer.width)/2,(width+footer.width)/2
    local function lane(x,y,ceiling)
        local right=width-x
        local w=math.max(0,math.min(preferredWidth,right-bounds.margin))
        local left=right-w
        if w>0 and left<footRight+gap and right>footLeft-gap then
            y=math.max(y,footer.bottom+footer.size+gap)
        end
        if w>0 and left<bounds.margin+bounds.stick+gap and right>bounds.margin-gap then
            y=math.max(y,bounds.stickBottom+bounds.stick+gap)
        end
        return {x=x,y=y,width=w,height=math.max(0,ceiling-y)}
    end
    return lane(bounds.margin,bounds.contextBottom,height-math.max(bounds.weapon.height,bounds.topRight.height)-gap),
        lane(bounds.margin+bounds.clusterWidth+gap,bounds.margin,height-bounds.margin)
end

-- Keep the context dock independent of the combat hit targets even on very
-- short landscape views. In compact mode it sits to the left of the cluster.
function Layout.Context(width, height, panelHeight, preferredWidth, request)
    local bounds = Layout.Resolve(width, height, true, request)
    local right = bounds.margin
    local bottom = bounds.contextBottom
    local desiredWidth = math.min(preferredWidth or bounds.contextWidth, width - 2*bounds.margin)
    if bounds.topRight then
        local main, side=contextLanes(width,height,bounds,desiredWidth)
        if main.height>=panelHeight then return main end
        if side.height>=panelHeight and side.width>=math.min(82,desiredWidth) then return side end
        local best=if side.width*side.height>main.width*main.height then side else main
        if best.width>0 and best.height>0 then return best end
    end
    local panelWidth = desiredWidth
    if bottom + panelHeight > height - bounds.weapon.height then
        right = bounds.margin + bounds.clusterWidth + bounds.gap
        local footer=bounds.footer or Layout.Hotbar(width)
        bottom = math.max(bounds.margin,footer.bottom+footer.size+bounds.gap)
        panelWidth = math.min(panelWidth, math.max(0, width - right - bounds.stick - 2*bounds.margin))
        -- Place it above the stick if a particularly narrow viewport has no
        -- horizontal space. Normal phone/tablet safe sizes never need this.
        if panelWidth < math.min(128, desiredWidth) then
            right = bounds.margin
            bottom = bounds.contextBottom
            panelWidth = desiredWidth
        end
    end
    return {width = panelWidth, x = right, y = bottom}
end

-- One horizontal row above the skill arc. Reserve both slots so the lock
-- stays on the left and the door on the right as actions appear/disappear.
function Layout.InteractionIcons(width, height, preferredSize, request)
    local bounds = Layout.Resolve(width, height, true, request)
    local gap = bounds.gap
    local right = bounds.margin
    local bottom = bounds.contextBottom
    if bounds.topRight then
        local main,side=contextLanes(width,height,bounds,2*preferredSize+gap)
        local function fit(lane)
            return math.min(preferredSize,math.floor(lane.height),math.floor((lane.width-gap)/2))
        end
        local size=fit(main)
        local chosen=main
        if size<preferredSize and fit(side)>size then chosen=side;size=fit(side) end
        if size>0 then
            return {size=size,gap=gap,x=chosen.x,y=chosen.y,width=2*size+gap}
        end
    end
    local available = height - bounds.weapon.height - gap - bottom
    if available < preferredSize then
        -- Stay above skills; move left of weapon slots on short displays.
        right = bounds.weapon.width + gap
        available = height - bounds.margin - bottom
    end
    local size = math.max(1, math.min(preferredSize, math.floor(available), math.floor((width - right - gap) / 2)))
    return {size = size, gap = gap, x = right, y = bottom, width = 2 * size + gap}
end

function Layout.InteractionIconSlot(icon, index)
    if icon == "LockOpen" or icon == "LockClosed" then return 0 end
    if icon == "DoorOpen" or icon == "DoorClosed" then return 1 end
    return index - 1
end

-- Wide lower-left activation area, but leave the top and centre for free look.
function Layout.IsMoveZone(x, y, width, height)
    return x >= 0 and y >= height * 0.52 and x <= width * 0.43 and y <= height
end

return table.freeze(Layout)
