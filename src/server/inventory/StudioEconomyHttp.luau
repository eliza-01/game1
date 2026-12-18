--!strict
-- Only the Studio server can call the authenticated Control Center ownership endpoint.
local HttpService = game:GetService("HttpService")
local Mode = require(script.Parent:WaitForChild("StudioEconomyMode"))
-- Isolation is a second Studio-only opt-in, not a configurable host or fallback.
local port = if Mode.Isolated then "43825" else "43821"
local endpoint = "http://127.0.0.1:" .. port .. "/api/economy/runtime/"
local secretName = if Mode.Isolated then "GAME1_ISOLATED_ECONOMY_TOKEN" else "GAME1_ECONOMY_RUNTIME_TOKEN"
local Http = {}
local authorization: any

local function request(action: string, payload: any): (any?, string?)
    if not Mode.Enabled then return nil, "economy_disabled" end
    if not authorization then
        local ok, header = pcall(function()
            return HttpService:GetSecret(secretName):AddPrefix("Bearer ")
        end)
        if not ok then return nil, "economy_secret_missing" end
        authorization = header
    end
    local ok, result = pcall(function()
        local response = HttpService:RequestAsync({
            Url = endpoint .. action,
            Method = "POST",
            Headers = {["Content-Type"] = "application/json", Authorization = authorization},
            Body = HttpService:JSONEncode(payload),
        })
        if response.StatusCode == 401 then return "economy_auth_required" end
        if response.StatusCode == 403 then return "economy_owner_denied" end
        if not response.Success then return "economy_unavailable" end
        return HttpService:JSONDecode(response.Body)
    end)
    if not ok then return nil, "economy_unavailable" end
    if type(result) == "string" then return nil, result end
    if type(result) ~= "table" then return nil, "economy_unavailable" end
    return result, nil
end

function Http.Snapshot(owner: {accountId: number, characterId: string}): (any?, string?)
    return request("inventory", owner)
end

function Http.NpcPurchase(owner: {accountId: number, characterId: string}, operation: string,
    take: {[number]: number}, give: {[number]: number}): (any?, string?)
    if Mode.Isolated then return nil, "ownership_read_only" end
    local function rows(amounts: {[number]: number})
        local out = {}
        for id, quantity in pairs(amounts) do table.insert(out, {itemId = id, quantity = quantity}) end
        return out
    end
    return request("adjust", {owner = owner, operationId = operation, source = "npc-shop",
        take = rows(take), give = rows(give)})
end

function Http.PurchaseQuest(owner: {accountId: number, characterId: string}, questId: string,
    shopId: string, targetNpcId: string, materials: {[number]: number}?): (any?, string?)
    if Mode.Isolated then return nil, "ownership_read_only" end
    local payload: any = {owner = owner, questId = questId, shopId = shopId, targetNpcId = targetNpcId}
    if materials then
        local rows = {}
        for id, quantity in pairs(materials) do table.insert(rows, {itemId = id, quantity = quantity}) end
        payload.materials = rows
    end
    return request(if materials then "purchase-quest-accept" else "purchase-quest-complete", payload)
end

function Http.PurchaseQuestBudget(owner: {accountId: number, characterId: string}, questId: string,
    shopId: string, targetNpcId: string, target: {[number]: number}, history: {string}): (any?, string?)
    if Mode.Isolated then return nil, "ownership_read_only" end
    local rows = {}
    for id, quantity in pairs(target) do table.insert(rows, {itemId = id, quantity = quantity}) end
    return request("purchase-quest-budget", {owner = owner, questId = questId, shopId = shopId,
        targetNpcId = targetNpcId, target = rows, history = history})
end

return table.freeze(Http)
