-- Pure geometry: all coordinates are relative to CoreUISafeInsets, in pixels.
-- Both the combat HUD and context prompt use this same layout contract.
local Layout = {HotbarSlots = 5, ActionShortcutSlots = 4, InventoryButtonSize = 44, InventoryButtonGap = 4}

-- Bottom edge of CoreUISafeInsets, centered even in portrait and notch layouts.
function Layout.Hotbar(width, preferred)
    local gap, bottom = 4, 10
    local edge = if preferred and preferred>0 then math.min(72,preferred) else 48
    local size = math.clamp(math.floor((width - 16 - gap * (Layout.HotbarSlots-1))/Layout.HotbarSlots),1,edge)
    return {size=size, gap=gap, bottom=bottom, width=Layout.HotbarSlots*(size+gap)-gap}
end

local function nativeLayout(width, height, reserveHotbar, requestedFooter)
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
    local footer = if reserveHotbar then Layout.Hotbar(width,requestedFooter) else nil
    if footer then
        local left, right = (width-footer.width)/2, (width+footer.width)/2
        local top = footer.bottom+footer.size
        -- Only move docks whose actual hitboxes intersect the footer. Preserve
        -- the usual positions when there is enough width, e.g. landscape.
        if margin+stick+gap>left and margin<top+gap and margin+stick>footer.bottom then
            stickBottom=top+gap
        end
        local boxes = {attackBox,jumpBox,aimBox,table.unpack(skills)}
        local lift=0
        for _, box in ipairs(boxes) do
            local x=width-box.x-box.size
            if x<right+gap and x+box.size>left-gap and box.y<top+gap and box.y+box.size>footer.bottom-gap then
                lift=math.max(lift,top+gap-box.y)
            end
        end
        if lift>0 then
            for _, box in ipairs(boxes) do box.y+=lift end
            maxTop+=lift
        end
    end
    return {
        footer = footer,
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
    local footer=bounds.footer
    local footLeft,footRight=if footer then (width-footer.width)/2 else 0,if footer then (width+footer.width)/2 else 0
    local function overlaps(x,y,size,other,otherSize)
        return x<other.x+otherSize+gap and x+size+gap>other.x and y<other.y+otherSize+gap and y+size+gap>other.y
    end
    local function fits(candidate)
        for i,box in ipairs(bounds.skills) do
            local x,y=box.x,box.y
            local left=width-x-candidate
            if left<bounds.margin+bounds.stick+gap or y+candidate+gap>height then return false end
            if footer and left<footRight+gap and left+candidate>footLeft-gap
                and y<footer.bottom+footer.size+gap and y+candidate>footer.bottom-gap then return false end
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

function Layout.Resolve(width, height, reserveHotbar, request)
    local base = nativeLayout(width,height,reserveHotbar,request and request.Quickbar)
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
    local footer=base.footer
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
        local footLeft, footRight=if footer then (width-footer.width)/2 else 0, if footer then (width+footer.width)/2 else 0
        local footLift=0
        local maxLeft,maxTop=0,0
        for _,box in ipairs(boxes) do
            local left=width-box.x-box.size
            if footer and left<footRight+gap and left+box.size>footLeft-gap
                and box.y<footer.bottom+footer.size+gap and box.y+box.size>footer.bottom-gap then
                footLift=math.max(footLift,footer.bottom+footer.size+gap-box.y)
            end
            maxLeft,maxTop=math.max(maxLeft,box.x+box.size),math.max(maxTop,box.y+box.size)
        end
        if maxLeft<=width-gutter and maxTop+footLift+gap<=height then
            if footLift>0 then
                for _,box in ipairs(boxes) do box.y+=footLift end
            end
            base.attack,base.jump,base.aim,base.skills=attack,jump,aim,skills
            base.clusterWidth=maxLeft-base.margin
            base.contextBottom=maxTop+footLift+gap
            return resizeDock(width,height,base,request.ActionShortcuts)
        end
    end
    return resizeDock(width,height,base,request.ActionShortcuts)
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
    return lane(bounds.margin,bounds.contextBottom,height-bounds.weapon.height-gap),
        lane(bounds.margin+bounds.clusterWidth+gap,bounds.margin,height-bounds.margin)
end

-- Keep the context dock independent of the combat hit targets even on very
-- short landscape views. In compact mode it sits to the left of the cluster.
function Layout.Context(width, height, panelHeight, preferredWidth, request)
    local bounds = Layout.Resolve(width, height, true, request)
    local right = bounds.margin
    local bottom = bounds.contextBottom
    local desiredWidth = math.min(preferredWidth or bounds.contextWidth, width - 2*bounds.margin)
    if request then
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
    if request then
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
