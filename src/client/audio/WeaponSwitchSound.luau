-- Observe committed player equipment changes, not input or animation tracks.
-- No polling, no NPC LOD remount sounds, no new audio pool.
local Players=game:GetService("Players")
local Shared=game:GetService("ReplicatedStorage"):WaitForChild("Game1Shared")
local Data=require(Shared:WaitForChild("audio"):WaitForChild("SoundEnvironmentData"))
local Engine=require(script.Parent:WaitForChild("SoundEngine"))
local Switch={}
local ATTRIBUTE="Game1WeaponAudioState"
local started=false
local bindings=Data.weaponSwitch or {}
function Switch.Start()
    if started or not next(bindings) then return end
    started=true
    local cues={}
    for _,kind in ipairs({"hands","dagger","sword","bigsword","bow","dualswords","axe"}) do
        local cue=Data.cues[bindings[kind] or ""]
        if cue then cues[#cues+1]=cue end
    end
    Engine.WarmCues(cues,Engine.Priority.OwnSwitch)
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
                local old=previous;previous=state
                if not old or type(state)~="string" or old==state or state:sub(1,2)~="p|" then return end
                if not character.Parent or player.Character~=character or character:GetAttribute("LifeState")~="Alive" then return end
                local kind=state:match("^p|([^|]+)|")
                local cue=Data.cues[bindings[kind] or ""]
                if not cue then return end
                local root=character:FindFirstChild("NavigationRoot") or character:FindFirstChild("HumanoidRootPart")
                if root and root:IsA("BasePart") then
                    -- Independent one-shots; the local switch outranks other
                    -- contacts but remains below the local footstep priority.
                    local priority=player==Players.LocalPlayer and Engine.Priority.OwnSwitch or Engine.Priority.Character
                    Engine.PlaySpatial(root.Position,cue,"Characters",priority)
                end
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
return table.freeze(Switch)
