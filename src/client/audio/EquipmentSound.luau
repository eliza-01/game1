-- Observe committed player equipment changes, not input or animation tracks.
-- No polling, no NPC LOD remount sounds, no new audio pool.
local Players=game:GetService("Players")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Data=require(Shared:WaitForChild("audio"):WaitForChild("SoundEnvironmentData"))
local Engine=require(script.Parent:WaitForChild("SoundEngine"))
local Equipment={}
local Transition=require(Shared:WaitForChild("audio"):WaitForChild("EquipmentAudioTransition"))
local ATTRIBUTE=Transition.Attribute
local started=false
local bindings=Data.equipment or {}
function Equipment.Start()
    if started or not next(bindings) then return end
    started=true
    local cues={}
    for _,event in ipairs({"unequip","equip"}) do
        for _,ref in pairs(bindings[event] or {}) do
            local cue=Data.cues[ref]
            if cue then cues[#cues+1]=cue end
        end
    end
    Engine.WarmCues(cues,Engine.Priority.OwnEquipment)
    local records={}
    local function removeCharacter(record)
        if record.changed then record.changed:Disconnect();record.changed=nil end
        record.character=nil
    end
    local function add(player)
        if records[player] then return end
        local record={};records[player]=record
        local function bind(character)
            removeCharacter(record)
            record.character=character
            local previous=character:GetAttribute(ATTRIBUTE)
            record.changed=character:GetAttributeChangedSignal(ATTRIBUTE):Connect(function()
                local state=character:GetAttribute(ATTRIBUTE)
                local old=Transition.Decode(previous);previous=state
                local packet=Transition.Decode(state)
                if not old or not packet or packet.sequence<=old.sequence or not packet.audible then return end
                if not character.Parent or player.Character~=character or character:GetAttribute("LifeState")~="Alive" then return end
                local root=character:FindFirstChild("NavigationRoot") or character:FindFirstChild("HumanoidRootPart")
                if not root or not root:IsA("BasePart") then return end
                local priority=player==Players.LocalPlayer and Engine.Priority.OwnEquipment or Engine.Priority.Character
                Transition.Emit(packet,function(event,kind)
                    local cue=Data.cues[(bindings[event] or {})[kind] or ""]
                    if cue then Engine.PlaySpatial(root.Position,cue,"Characters",priority) end
                end)
            end)
        end
        record.added=player.CharacterAdded:Connect(bind)
        record.removing=player.CharacterRemoving:Connect(function(character)
            if record.character==character then removeCharacter(record) end
        end)
        if player.Character then bind(player.Character) end
    end
    Players.PlayerAdded:Connect(add)
    Players.PlayerRemoving:Connect(function(player)
        local record=records[player]
        if not record then return end
        removeCharacter(record);record.added:Disconnect();record.removing:Disconnect();records[player]=nil
    end)
    for _,player in ipairs(Players:GetPlayers()) do add(player) end
end
return table.freeze(Equipment)
