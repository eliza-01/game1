--!strict
-- Runtime state of a removable padlock.
local Keys = require(script.Parent:WaitForChild("HouseKeys"))
local Padlock = {}
local ATTRIBUTE = "Game1PadlockAttached"

function Padlock.Ensure(house: Model, hasSocket: boolean, doorOpen: boolean, attribute: string?)
    attribute = attribute or ATTRIBUTE
    if not hasSocket then return end
    if typeof(house:GetAttribute(attribute)) ~= "boolean" then
        house:SetAttribute(attribute, not doorOpen)
    end
end

function Padlock.IsAttached(house: Model, hasSocket: boolean, attribute: string?): boolean
    return hasSocket and house:GetAttribute(attribute or ATTRIBUTE) == true
end

function Padlock.CanAttach(house: Model, hasSocket: boolean, doorOpen: boolean, doorMoving: boolean, attribute: string?): boolean
    return hasSocket and not Padlock.IsAttached(house, hasSocket, attribute) and not doorOpen and not doorMoving
end

function Padlock.Toggle(house: Model, player: Player, key: "door" | "chest", hasSocket: boolean, doorOpen: boolean, doorMoving: boolean, attribute: string?): (boolean, string)
    attribute = attribute or ATTRIBUTE
    if not hasSocket then return false, "В доме нет навесного замка" end
    if not Keys.Has(player, house, key) then return false, "Нужен ключ" end
    if Padlock.IsAttached(house, true, attribute) then
        house:SetAttribute(attribute, false)
        return true, "Замок снят · дверь разблокирована"
    end
    if not Padlock.CanAttach(house, hasSocket, doorOpen, doorMoving, attribute) then
        return false, "Нельзя навесить замок на открытую или движущуюся дверь"
    end
    house:SetAttribute(attribute, true)
    return true, "Замок навешен · дверь заперта"
end

return table.freeze(Padlock)
