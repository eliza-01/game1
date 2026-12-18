--!strict
-- Never render resource keys as game text. The editor reports missing keys explicitly.
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Text = {}

function Text.Phrase(key: any, fallback: string?): string
    if type(key) == "string" and Language.Has(key) then
        return Language.Translate(key)
    end
    return fallback or ""
end

function Text.Name(key: any, actorKey: any, fallback: any): string
    return Text.Phrase(key, Text.Phrase(actorKey, if type(fallback) == "string" and fallback ~= "" then fallback else "NPC"))
end

function Text.Manual(item: TextLabel | TextButton)
    item:SetAttribute("Game1ManualLocale", true)
    item.AutoLocalize = false
end

return table.freeze(Text)
