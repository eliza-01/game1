-- Small runtime feedback for the quest state, independent of NPC-authored speech.
local Text = {}

function Text.Accept(locale)
    return if locale == "ru-ru" then "Принять задание" else "Accept quest"
end

local instruction = {
    ["ru-ru"]="Купи кирку и топор!",
    ["en-us"]="Buy a pickaxe and an axe!",
    ["de-de"]="Kauf eine Spitzhacke und eine Axt!",
    ["zh-cn"]="买一把镐和一把斧头！",
    ["it-it"]="Compra un piccone e un'ascia!",
    ["es-es"]="¡Compra un pico y un hacha!",
    ["fr-fr"]="Achète une pioche et une hache !",
    ["pt-br"]="Compre uma picareta e um machado!",
    ["ja-jp"]="つるはしと斧を買おう！",
    ["ko-kr"]="곡괭이와 도끼를 사세요!",
}

function Text.Instruction(locale, questId)
    return if questId=="greetings" then (instruction[locale] or instruction["en-us"]) else ""
end

function Text.Status(locale, status, reason)
    local ru = locale == "ru-ru"
    if status == "complete" then
        return if ru then "Задание уже выполнено." else "Quest already completed."
    elseif status == "failed" then
        if reason == "inventory_full" then
            return if ru then "Освободите место в сумке и попробуйте ещё раз." else "Free some bag space and try again."
        elseif reason == "quest_gold_capacity" then
            return if ru then "????????? ????? ??????." else "Your Gold balance has reached its limit."
        elseif reason == "quest_gold_unavailable" then
            return if ru then "????????? ??????. ???????? ??? ???, ????? ???????? ??????." else "Materials granted. Try again to claim the Gold."
        elseif reason == "ownership_read_only" or reason == "persistent_profile_required" then
            return if ru then "В этом режиме нельзя получить материалы." else "Materials cannot be claimed in this mode."
        else
            return if ru then "Не удалось получить материалы. Попробуйте ещё раз." else "Materials could not be claimed. Try again."
        end
    end
    return ""
end

return table.freeze(Text)
