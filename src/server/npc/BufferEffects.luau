--!strict
-- Shared buff resolution and application for authored and GP buffer adapters.
local RS=game:GetService("ReplicatedStorage")
local Buffs=require(RS:WaitForChild("Game1Shared"):WaitForChild("combat"):WaitForChild("BuffDefinitions"))
local Effects=require(script.Parent.Parent:WaitForChild("combat"):WaitForChild("SkillEffects"))
local Buffer={}
function Buffer.Resolve(effect, character)
    return if character then Buffs.Resolve(effect,character:GetAttribute("Level")) else nil
end
function Buffer.CanReceive(character)
    return character:GetAttribute("AttackEndsAt")==nil and Effects.CanCast(character)
end
function Buffer.Apply(character, definition)
    return definition~=nil and Buffs.Eligible(definition,character:GetAttribute("Level")) and Effects.Apply(character,character,definition,true)
end
return table.freeze(Buffer)
