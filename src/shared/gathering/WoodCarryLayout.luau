-- One column across the back, three depth slots per row, ten rows bottom-up.
-- A growing stack never shifts existing logs.
local Layout={}
function Layout.Count(quantity,profile)
    return math.max(0,math.min(math.floor(quantity),profile.Columns*profile.Rows))
end
function Layout.Offset(index,height,depth,profile)
    local row=math.floor((index-1)/profile.Columns)
    local slot=(index-1)%profile.Columns
    return 0,
        profile.HeightOffset+row*(height+profile.VerticalGap)+height/2,
        profile.BackOffset+depth/2+slot*(depth+profile.HorizontalGap)
end
return table.freeze(Layout)
