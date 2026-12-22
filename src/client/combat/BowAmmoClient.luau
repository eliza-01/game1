-- A replicated count can suppress wasted local input, never authorize a shot.
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Rules = require(Shared:WaitForChild("combat"):WaitForChild("WeaponAmmo"))
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Feedback = require(script.Parent.Parent:WaitForChild("world"):WaitForChild("FloatingResourceFeedback"))
local Client = {}
local lastNotice = -math.huge
local messages = {
    [Rules.Empty] = {key = "hud.bow_no_arrows", en = "No arrows", ru = "Нет стрел"},
    [Rules.Unavailable] = {key = "hud.bow_arrows_unavailable", en = "Arrows are unavailable in this mode", ru = "В этом режиме стрелы недоступны"},
}

function Client.BlockReason(player: Player, character: Model): string?
    local rule = Rules.ForWeapon(tostring(character:GetAttribute("EquippedWeaponType") or ""))
    if not rule then return nil end
    local test = player:GetAttribute("Game1GameplayTestActive") == true
        or character:GetAttribute("Game1GameplayTestOwner") ~= nil
        or character:GetAttribute("WeaponLoadoutSource") == "studio-test"
    local count = if test then character:GetAttribute(Rules.TestCountAttribute)
        else player:GetAttribute(rule.pocketAttribute)
    if type(count) ~= "number" then return Rules.Unavailable end
    return if count < rule.perShot then Rules.Empty else nil
end

function Client.Notice(reason: string)
    local message = messages[reason]
    local now = os.clock()
    if not message or now - lastNotice < 1 then return end
    lastNotice = now
    Feedback.Notice(if Language.Has(message.key) then Language.Translate(message.key)
        elseif Language.Current() == "ru-ru" then message.ru else message.en)
end

return table.freeze(Client)
