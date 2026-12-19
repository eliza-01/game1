--!strict
-- Never render resource keys as game text. The editor reports missing keys explicitly.
local Language = require(script.Parent.Parent:WaitForChild("localization"):WaitForChild("LanguageState"))
local Formatter = require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("NpcDisplayNameFormatter"))
local Text = {}

function Text.Phrase(key: any, fallback: string?): string
    if type(key) == "string" and Language.Has(key) then
        return Language.Translate(key)
    end
    return fallback or ""
end

local function nonblank(value: any): boolean
    return type(value) == "string" and value:find("%S") ~= nil
end

function Text.Name(key: any, actorKey: any, fallback: any): string
    -- The older prompt may put its inherited actor key in both fields.
    -- A different nameKey always identifies an explicitly authored name.
    if key ~= actorKey then
        local explicit = Text.Phrase(key)
        if nonblank(explicit) then return explicit end
        if nonblank(key) and nonblank(fallback) then return fallback end
    end
    if type(actorKey) == "string" and actorKey:match("^actors%.[a-z0-9_%-]+$") then
        local inherited = Text.Phrase(actorKey)
        if nonblank(inherited) then return Formatter.Format(inherited,actorKey) end
        if not nonblank(fallback) then return Formatter.FromAssetKey(actorKey) end
    end
    return if nonblank(fallback) then fallback else "NPC"
end

function Text.ModelName(model: Model, promptKey: any?): string
    local nameKey = if nonblank(promptKey) then promptKey else model:GetAttribute("NpcDisplayNameKey")
    local actorKey = model:GetAttribute("NpcActorNameKey")
    local fallback = model:GetAttribute("NpcDisplayName")
    local slug = model:GetAttribute("NpcSlug")
    local hasPlacedName = model:GetAttribute("NpcDefinitionId") ~= nil and nonblank(fallback)
    if not nonblank(actorKey) and type(slug) == "string" and slug ~= "" then
        local assetKey = "actors." .. slug
        if not hasPlacedName or nameKey == assetKey then actorKey = assetKey end
    end
    if not hasPlacedName and not nonblank(nameKey) and nonblank(fallback) and nonblank(actorKey) then
        -- Preserve the fallback label on old wrappers, but not its asset suffix.
        fallback = Formatter.Format(fallback,actorKey)
    end
    if not nonblank(nameKey) and not nonblank(actorKey) and not nonblank(fallback) then
        fallback = Formatter.FromAssetKey(model.Name)
    end
    return Text.Name(nameKey,actorKey,fallback)
end

function Text.Manual(item: TextLabel | TextButton)
    item:SetAttribute("Game1ManualLocale", true)
    item.AutoLocalize = false
end

return table.freeze(Text)
