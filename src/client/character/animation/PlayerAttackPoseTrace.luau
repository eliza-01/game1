-- Opt-in, local Studio-only, one attack. Measures actual post-Animator,
-- post-composition and post-aim pose without creating a scheduler or sampler.
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local HttpService = game:GetService("HttpService")
local Trace = {enabled = false}
local ATTRIBUTE = "Game1PlayerAttackPoseTrace"
local CAPACITY = 120
local capture, frame, previous

local function reset()
    capture, frame, previous = nil, nil, nil
    Trace.enabled = RunService:IsStudio() and Workspace:GetAttribute(ATTRIBUTE) == true
end
if RunService:IsStudio() then
    Workspace:GetAttributeChangedSignal(ATTRIBUTE):Connect(reset)
    reset()
end

local function round(n)
    return math.round(n * 1000) / 1000
end

local function distance(a, b)
    if not a or not b then return nil end
    local _, angle = a:ToObjectSpace(b):ToAxisAngle()
    return round(math.deg(math.abs(angle)))
end

local function trackState(track)
    if not track then return nil end
    return {id = track.Animation and track.Animation.AnimationId or "", playing = track.IsPlaying,
        w = round(track.WeightCurrent), target = round(track.WeightTarget),
        t = round(track.TimePosition), length = round(track.Length), speed = round(track.Speed)}
end

local function flush(reason)
    local c = capture
    if not c then return end
    print(string.format("[M700][pose-trace] BEGIN reason=%s frames=%d retained=%d", reason, c.count, math.min(c.count, CAPACITY)))
    for i = math.max(1, c.count - CAPACITY + 1), c.count do
        print("[M700][pose-trace] FRAME " .. HttpService:JSONEncode(c.rows[(i - 1) % CAPACITY + 1]))
    end
    print("[M700][pose-trace] END")
    Workspace:SetAttribute(ATTRIBUTE, false)
    reset()
end

function Trace.BeforeComposition(dt, aim, composer)
    local character, root, bone, yaw, pitch, tracking, returning = aim.GetTraceState()
    if not character or not root or not root.Parent or not bone or not bone.Parent then
        if capture then flush("character unavailable") end
        return
    end
    local active, attack, base, lower, command, misses, zeroRequested, zeroEvaluated, layer = composer.GetTraceState()
    if not capture then
        if not active and character:GetAttribute("AnimationActionEndsAt") == nil then return end
        capture = {character = character, start = os.clock(), count = 0, rows = {}}
        previous = nil
    elseif capture.character ~= character then
        flush("character changed"); return
    end
    local now = os.clock()
    local raw = bone.TransformedWorldCFrame.Rotation
    local rootRotation = root.CFrame.Rotation
    frame = {bone = bone, root = rootRotation, raw = raw, time = now, row = {
        ms = round((now - capture.start) * 1000), dt = round(dt * 1000),
        active = active, slot = character:GetAttribute("AnimationResolvedSlot"),
        movement = character:GetAttribute("MovementState"), clip = character:GetAttribute("AnimationResolvedClip"),
        action = character:GetAttribute("AnimationActionClip"), attack = trackState(attack),
        base = trackState(base), lower = trackState(lower), layer = layer, command = command,
        missesBefore = misses, zeroRequested = zeroRequested, zeroEvaluated = zeroEvaluated,
        rootDelta = distance(previous and previous.root, rootRotation),
        rawDelta = distance(previous and previous.raw, raw),
        rawRelativeDelta = distance(previous and previous.rawRelative, rootRotation:ToObjectSpace(raw)),
        aimBefore = {round(math.deg(yaw)), round(math.deg(pitch))}, trackingBefore = tracking, returningBefore = returning,
    }}
end

function Trace.AfterComposition(composer)
    if not frame then return end
    local f = frame
    f.corrected = f.bone.TransformedWorldCFrame.Rotation
    f.row.correction = distance(f.raw, f.corrected)
    f.row.correctedDelta = distance(previous and previous.corrected, f.corrected)
    f.row.correctedRelativeDelta = distance(previous and previous.correctedRelative, f.root:ToObjectSpace(f.corrected))
    local active, _, _, _, _, misses = composer.GetTraceState()
    f.row.missesAfter = misses
    f.row.activeAfter = active
end

function Trace.AfterAim(aim)
    if not frame then return end
    local f = frame
    frame = nil
    local _, _, bone, yaw, pitch, tracking, returning = aim.GetTraceState()
    if bone ~= f.bone or not bone.Parent then flush("bridge changed"); return end
    local final = bone.TransformedWorldCFrame.Rotation
    f.row.aim = {round(math.deg(yaw)), round(math.deg(pitch))}
    f.row.tracking, f.row.returning = tracking, returning
    f.row.aimRotation = distance(f.corrected, final)
    f.row.finalDelta = distance(previous and previous.final, final)
    f.row.finalRelativeDelta = distance(previous and previous.finalRelative, f.root:ToObjectSpace(final))
    previous = {root = f.root, raw = f.raw, corrected = f.corrected, final = final,
        rawRelative = f.root:ToObjectSpace(f.raw), correctedRelative = f.root:ToObjectSpace(f.corrected),
        finalRelative = f.root:ToObjectSpace(final)}
    local c = capture
    c.count = c.count + 1
    c.rows[(c.count - 1) % CAPACITY + 1] = f.row
    if f.row.active or tracking or returning then c.quietAt = nil
    else c.quietAt = c.quietAt or f.time end
    if c.quietAt and f.time - c.quietAt >= 0.15 then flush("attack and aim complete")
    elseif f.time - c.start >= 10 then flush("capture limit") end
end

return Trace
