-- Pure geometry: all coordinates are relative to CoreUISafeInsets, in pixels.
-- Both the combat HUD and context prompt use this same layout contract.
local Layout = {HotbarSlots = 5, InventoryButtonSize = 44, InventoryButtonGap = 4}

-- Bottom edge of CoreUISafeInsets, centered even in portrait and notch layouts.
function Layout.Hotbar(width)
    local gap, bottom = 4, 10
    local size = math.clamp(math.floor((width - 16 - gap * (Layout.HotbarSlots-1))/Layout.HotbarSlots),1,48)
    return {size=size, gap=gap, bottom=bottom, width=Layout.HotbarSlots*(size+gap)-gap}
end

function Layout.Resolve(width, height, reserveHotbar)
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
    for i = 1, 4 do
        local angle = firstAngle + (lastAngle - firstAngle) * (i-1) / 3
        local x = math.floor(cx + arcRadius * math.cos(angle) - skill/2 + .5)
        local y = math.floor(cy + arcRadius * math.sin(angle) - skill/2 + .5)
        if i == 4 then x = attackRight end
        skills[i] = {size = skill, x = x, y = y}
        maxTop = math.max(maxTop, y + skill)
        maxLeft = math.max(maxLeft, x + skill)
    end
    local jumpBox = {size = secondary, x = skills[1].x, y = bottom}
    local aimBox = {size = secondary, x = jumpBox.x + secondary + gap, y = bottom}
    maxLeft = math.max(maxLeft, aimBox.x + secondary)
    local stickBottom = margin
    if reserveHotbar then
        local footer = Layout.Hotbar(width)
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

-- Keep the context dock independent of the combat hit targets even on very
-- short landscape views. In compact mode it sits to the left of the cluster.
function Layout.Context(width, height, panelHeight, preferredWidth)
    local bounds = Layout.Resolve(width, height, true)
    local right = bounds.margin
    local bottom = bounds.contextBottom
    local desiredWidth = math.min(preferredWidth or bounds.contextWidth, width - 2*bounds.margin)
    local panelWidth = desiredWidth
    if bottom + panelHeight > height - bounds.weapon.height then
        right = bounds.margin + bounds.clusterWidth + bounds.gap
        local footer=Layout.Hotbar(width)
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
function Layout.InteractionIcons(width, height, preferredSize)
    local bounds = Layout.Resolve(width, height, true)
    local gap = bounds.gap
    local right = bounds.margin
    local bottom = bounds.contextBottom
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
