-- Compose local visibility reasons (actor LOD, face copies and NPC weapons).
-- Never modify replicated Transparency/physics or overwrite another owner.
local Visibility = {}
local states = setmetatable({}, {__mode = "k"})
function Visibility.Set(part, owner, hidden)
    local state = states[part]
    if hidden then
        if not state then
            state = {original = part.LocalTransparencyModifier, owners = {}}
            states[part] = state
        end
        state.owners[owner] = true
        part.LocalTransparencyModifier = 1
    elseif state then
        state.owners[owner] = nil
        if next(state.owners) == nil then
            part.LocalTransparencyModifier = state.original
            states[part] = nil
        end
    end
end
-- Read the modifier another cosmetic view should inherit, ignoring its own
-- temporary substitution reason without releasing or changing the source.
function Visibility.Without(part, owner)
    local state = states[part]
    if not state then return part.LocalTransparencyModifier end
    for other in pairs(state.owners) do
        if other~=owner then return 1 end
    end
    return state.original
end

function Visibility.Full(model)
    local stage = model:GetAttribute("Game1MnpcLocalLod")
    return stage == nil or stage == "FULL"
end
return table.freeze(Visibility)
