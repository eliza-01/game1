--!strict
-- Only server-side housing placement can issue these two scoped credentials.
local RunService = game:GetService("RunService")
local Keys = {}
type Kind = "door" | "chest"
type Grant = {house: Model, door: boolean, chest: boolean}
local grants: {[Player]: Grant} = {}
local suspended: {[Player]: boolean} = {}

function Keys.Grant(player: Player, house: Model, door: boolean, chest: boolean)
    grants[player] = {house = house, door = door, chest = chest}
end

function Keys.Clear(player: Player)
    grants[player] = nil
end

function Keys.Forget(player: Player)
    Keys.Clear(player)
    suspended[player] = nil
end

function Keys.Has(player: Player, house: Model?, kind: Kind?): boolean
    local entry = grants[player]
    if not entry or suspended[player] or not entry.house:IsDescendantOf(workspace) then return false end
    if not house then return entry.door or entry.chest end
    if entry.house ~= house then return false end
    return if kind == "door" then entry.door elseif kind == "chest" then entry.chest else false
end

function Keys.Snapshot(player: Player)
    local entry = grants[player]
    if not entry or not Keys.Has(player) then return {} end
    local index = entry.house:GetAttribute("Game1PlotIndex")
    local rows = {}
    for _, kind in {"door", "chest"} do
        if Keys.Has(player, entry.house, kind) then
            table.insert(rows, {kind = kind, ownerUserId = player.UserId, ownerName = player.DisplayName, plotIndex = index})
        end
    end
    return rows
end

function Keys.SetTestEnabled(player: Player, enabled: boolean): boolean
    if not RunService:IsStudio() then return false end
    suspended[player] = if enabled then nil else true
    return true
end

return table.freeze(Keys)
