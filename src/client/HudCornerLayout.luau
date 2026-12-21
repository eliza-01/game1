-- Shared top-left launcher footprint (Core UI safe coordinates, pixels).
local Layout = {}
Layout.SettingsSize = 44
Layout.SettingsLeft = 12
Layout.SettingsTop = 8
Layout.DebugLeft = Layout.SettingsLeft + Layout.SettingsSize + 4
function Layout.SettingsAutoSize(topbarHeight)
    if type(topbarHeight) ~= "number" or topbarHeight ~= topbarHeight or topbarHeight < 32 or topbarHeight >= math.huge then
        return Layout.SettingsSize
    end
    return math.clamp(math.floor(topbarHeight-12),32,60)
end
function Layout.Resolve(width, height, requested, healthWidth, left)
    left=left or Layout.SettingsLeft
    local size = Layout.SettingsSize
    if requested and requested > 0 then
        local limit=math.min(100,
            if width > 0 then math.floor(width*.33) else Layout.SettingsSize,
            if height > 0 then math.floor(height*.38) else Layout.SettingsSize)
        -- Only keep a larger launcher if it fits beside the centered HUD.
        if healthWidth and healthWidth>0 and width>0 then
            local spare=math.floor((width-healthWidth)/2-left-4)
            limit=math.min(limit,math.max(Layout.SettingsSize,spare))
        end
        size=math.max(1,math.min(requested,limit))
    end
    return size, left+size+4
end
function Layout.DebugColumns(width, right, size, gap, count, left)
    if width <= 0 then return count end
    return math.clamp(math.floor((width - (left or Layout.DebugLeft) - right + gap) / (size + gap)), 1, count)
end
return table.freeze(Layout)
