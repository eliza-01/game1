local AnimationResolver = require(script.Parent:WaitForChild("AnimationResolver"))
local SocialAnimationPlayback = require(script.Parent:WaitForChild("SocialAnimationPlayback"))
local SkillCastPlayback = require(script.Parent:WaitForChild("SkillCastPlayback"))
local MovementController = require(script.Parent.Parent:WaitForChild("MovementController"))

local Channels = {}

local socialPlayback = nil
local skillCastTrack = nil
local fishingTrack: AnimationTrack? = nil
function Channels.StopFishing()
    if fishingTrack then
        fishingTrack:Stop(0.08)
        fishingTrack = nil
    end
end
local function stopSkillCast(fade: number)
    local session = skillCastTrack
    skillCastTrack = nil
    if session then session.playback.Stop(fade) end
end
local socialStoppedConnection: RBXScriptConnection? = nil
local nonCastSlots = {atk=true,attack=true,death=true,damage=true,hit=true}
function Channels.StopSocial()
    if socialStoppedConnection then socialStoppedConnection:Disconnect(); socialStoppedConnection = nil end
    if socialPlayback then socialPlayback:Stop() end
    MovementController.SetSocialMovementLocked(false)
end
function Channels.Attach(character: Model, cache)
    socialPlayback = SocialAnimationPlayback.new(character, cache)
end

function Channels.Detach()
    Channels.StopSocial()
    if socialPlayback then socialPlayback:Destroy(); socialPlayback = nil end
    stopSkillCast(0)
    Channels.StopFishing()
end

-- A cast pose uses the same server-created Animator and cache, but does not
-- acquire social movement lock or become an authoritative attack/life action.
type CastVisualStart = () -> (() -> ())?
function Channels.PlaySkillCast(model: Model, cache, getPlaybackScale, isCurrent, row, serial: number, skillId: string,
    remaining: number, onStarted: CastVisualStart?, terminalGrace: number?): ((() -> ())?, (() -> number?)?)
    if skillCastTrack or model:GetAttribute("LifeState") ~= "Alive"
        or type(row) ~= "table" or type(row.slot) ~= "string" or nonCastSlots[row.slot]
        or not ((row.scope == "base" and row.slot == "cast") or row.scope == "social" or row.scope == "emotions"
            or (row.scope == "skill" and type(skillId) == "string" and (row.slot == "cast" or row.slot == skillId .. "_cast"
                or (row.slot == "sweet_home_cast" and (skillId == "house_teleport" or skillId == "town_teleport")))))
        or type(row.variant) ~= "number" or row.variant < 1 or row.variant % 1 ~= 0 then return nil end
    local descriptor = AnimationResolver.Resolve(model, row.scope, nil, row.slot, row.variant)
    if not descriptor or descriptor.looped or not tostring(descriptor.animationId or ""):match("^rbxassetid://[1-9]%d*$") then return nil end
    local track = cache:Get(descriptor)
    if not track or track.IsPlaying then return nil end
    local playback = SkillCastPlayback.Create(track, getPlaybackScale(row.slot, descriptor.animationId),
        remaining, os.clock, onStarted, terminalGrace)
    if not playback then return nil end
    local session = { actor = model, serial = serial, playback = playback }
    skillCastTrack = session
    if not playback.Step(0) then stopSkillCast(0); return nil end
    local function stop()
        if skillCastTrack == session then stopSkillCast(.06) end
    end
    local function reverse()
        if skillCastTrack ~= session or not isCurrent()
            or model:GetAttribute("LifeState") ~= "Alive" then return nil end
        return playback.Reverse()
    end
    return stop, if terminalGrace then reverse else nil
end

function Channels.PlayFishing(model: Model, cache, slot: string, variant: number?)
    local descriptor = AnimationResolver.Resolve(model, "fishing", nil, slot, variant)
    if not descriptor or not descriptor.durationMs then return end
    local track = cache:Get(descriptor)
    if not cache:IsLoaded(track) then return end
    fishingTrack = track
    -- Align the loaded length with the server's published millisecond duration.
    local speed = if descriptor.looped then 1 else track.Length / (descriptor.durationMs / 1000)
    track:Play(0.08, 1, speed)
end

function Channels.PlaySocial(slot: string): boolean
    Channels.StopSocial()
    local track = socialPlayback and socialPlayback:Play(slot)
    if not track then return false end
    MovementController.SetSocialMovementLocked(true)
    socialStoppedConnection = track.Stopped:Connect(Channels.StopSocial)
    return true
end

function Channels.StepCast(deltaTimeSim: number, character: Model?, lifeTransition: boolean)
    local session = skillCastTrack
    if session and (session.actor ~= character or lifeTransition or session.actor:GetAttribute("LifeState") ~= "Alive"
        or not session.playback.Step(deltaTimeSim)) then
        stopSkillCast(.06)
    end
end

return Channels
