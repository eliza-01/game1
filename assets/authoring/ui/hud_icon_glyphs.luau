-- One authored, monochrome 24x24 line-art vocabulary. Paths are open/closed
-- polylines in design units, not font glyphs or device-dependent images.
local function circle(x, y, r, n)
    local path = {}
    for i = 0, n or 12 do
        local angle = i * 2 * math.pi / (n or 12)
        table.insert(path, x + r * math.cos(angle))
        table.insert(path, y + r * math.sin(angle))
    end
    return path
end
local function box(x,y,w,h)
    return {x,y,x+w,y,x+w,y+h,x,y+h,x,y}
end
local art = {
    Aim = {circle(12,12,7),{12,2,12,8},{12,16,12,22},{2,12,8,12},{16,12,22,12}},
    Settings = {circle(12,12,4,10),circle(12,12,6,12)},
    Save = {{4,3,17,3,21,7,21,21,3,21,3,3,4,3},box(7,3,9,7),box(7,15,10,6)},
    wood = {{4,8,16,3,21,6,21,14,9,21,4,17,4,8},{4,8,9,11,9,21},{9,11,21,6}},
    carrot = {{7,8,12,5,17,8,4,21,7,8},{12,5,12,2},{14,5,18,2},{8,13,11,14}},
    onion = {{12,3,12,7,18,10,20,15,17,20,7,20,4,15,6,10,12,7},{12,7,9,13,9,17,12,20}},
    potato = {{5,5,13,3,19,7,21,15,17,20,8,21,3,14,5,5},{8,9,9,9},{15,15,16,15}},
    meal = {{3,12,21,12,19,18,15,21,9,21,5,18,3,12},{8,3,7,6,9,9},{15,3,14,6,16,9}},
    GearHead = {{3,17,5,9,8,5,16,5,19,9,21,17,3,17},{4,17,4,20,20,20,20,17},{12,5,12,17}},
    GearShoulders = {{2,17,4,10,7,7,11,11,8,18,2,17},{22,17,20,10,17,7,13,11,16,18,22,17}},
    GearUpper = {{8,4,3,7,2,12,6,13,7,10,7,21,17,21,17,10,18,13,22,12,21,7,16,4,14,7,10,7,8,4}},
    GearGloves = {{7,21,6,16,3,13,4,11,7,13,7,6,9,6,9,11,10,4,12,4,12,11,13,5,15,5,15,12,17,8,19,9,18,16,16,21,7,21},{7,18,16,18}},
    GearLower = {{6,3,18,3,20,21,14,21,12,12,10,21,4,21,6,3},{6,7,18,7}},
    GearBoots = {{5,4,13,4,13,12,17,15,21,16,21,21,4,21,4,14,5,4},{4,18,21,18},{7,8,12,8},{7,11,12,11}},
    HouseKey = {circle(8,8,4),{11,11,21,21,23,19,20,16,18,18},{16,16,18,14}},
}
for i=0,7 do
    local a=i*math.pi/4
    table.insert(art.Settings,{12+6*math.cos(a),12+6*math.sin(a),12+9*math.cos(a),12+9*math.sin(a)})
end
return table.freeze(art)
