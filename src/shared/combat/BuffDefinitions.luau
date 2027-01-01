--!strict
-- One visual family per effect; each grade owns its independent Balance row.
local Balance = require(script.Parent.Parent:WaitForChild("balance"):WaitForChild("Balance"))
local icons = {
    table.freeze({effect="might", name="Might", grade="D", color=Color3.fromRGB(174,102,245), unit="ATK", iconMask=table.freeze({"......##.",".....###.","....###..","...###...","#.###....",".###.....",".###.....","##..#....","#........"})}),
    table.freeze({effect="earth", name="Earth", grade="D", color=Color3.fromRGB(240,82,76), unit="HP", iconMask=table.freeze({".........",".###.###.","#########","#########",".#######.","..#####..","...###...","....#....","........."})}),
    table.freeze({effect="life", name="Life", grade="D", color=Color3.fromRGB(250,211,75), unit="HP/s", iconMask=table.freeze({".........","...###...","...###...",".#######.",".#######.",".#######.","...###...","...###...","........."})}),
    table.freeze({effect="haste", name="Haste", grade="D", color=Color3.fromRGB(102,219,126), unit="ASPD", iconMask=table.freeze({"......#..",".....##..","..#..#...",".##.#..#.",".#.#..##.","#.#..##..","##..##...","#..##....","...#....."})}),
    table.freeze({effect="wind", name="Wind", grade="D", color=Color3.fromRGB(95,202,245), unit="Speed", iconMask=table.freeze({".........","..####...","......#..","#######..",".........",".#######.",".......#.","..#####..","........."})}),
}
local homeRunIcon = table.freeze({effect="home_run", name="Home Run", grade="Passive", color=Color3.fromRGB(250,193,80), unit="x Speed", iconMask=table.freeze({"#.......#","##..#..##",".#.###.#.",".#######.","..#####..","..##.##..","..##.##..","..#####..","........."})})
local rows, byEffect, byId, families = {}, {}, {}, {}
local grades = {"d","c","b","a","s","splus","ss","ssplus","sss","sssplus"}
for _, icon in ipairs(icons) do
    local family = {}
    for _, suffix in ipairs(grades) do
        local skill = assert(Balance.Skill("skill_"..icon.effect.."_"..suffix), "Missing graded buff")
        local row = table.clone(skill)
        row.color=icon.color; row.unit=icon.unit; row.iconMask=icon.iconMask
        row=table.freeze(row)
        byId[row.id]=row;table.insert(family,row)
        if suffix=="d" then table.insert(rows,row);byEffect[row.effect]=row end
    end
    families[icon.effect]=table.freeze(family)
end
local function eligible(row,level)
    return row~=nil and type(level)=="number" and type(row.minLevel)=="number" and type(row.maxLevel)=="number"
        and level>=row.minLevel and level<=row.maxLevel
end
local function resolve(effect,level)
    local family=if type(effect)=="string" then families[effect] else nil
    if family then for _,row in ipairs(family) do if eligible(row,level) then return row end end end
    return nil
end
-- Zone-owned buff cannot be resolved by a casting/purchase adapter.
local homeRun=table.clone(assert(Balance.Skill("skill_home_run"), "Missing Home Run passive"))
homeRun.color=homeRunIcon.color; homeRun.unit=homeRunIcon.unit; homeRun.iconMask=homeRunIcon.iconMask; homeRun.passive=true
homeRun=table.freeze(homeRun)
local hudRows=table.clone(rows); table.insert(hudRows,homeRun)
return table.freeze({Rows=table.freeze(rows), HudRows=table.freeze(hudRows), HomeRun=homeRun,
    ByEffect=table.freeze(byEffect), ById=table.freeze(byId), Resolve=resolve, Eligible=eligible})
