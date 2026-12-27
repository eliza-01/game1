local Balance = require(script.Parent.Parent:WaitForChild("balance"):WaitForChild("Balance"))
return table.freeze({
    Range = 10,
    MaxAimDistance = 420,
    VisualAimSendInterval = 0.12,
    VisualAimMinServerInterval = 0.10,
    AttackRadiusEpsilon = 0.15,
    -- Head/body boxes are precomputed once from visual-mesh bounds. Arc
    -- contact deals normal melee damage; headshot is a separate live
    -- reticle-ray classification and can upgrade at most one target per attack.
    HeadshotDamageMultiplier = Balance.Rules.headshotMultiplier,
    HeadshotAimOriginMaxDistance = 24,
    MeleeHeadshotRayDistance = 32,

    -- M360: exactly one authoritative contact snapshot at authored HitEnd.
    MeleeDefaultArcAngle = 108,
    MeleeVerticalPadding = 1.5,
    -- Optional single camera-aim refresh shortly BEFORE HitEnd for headshots.
    -- Server always uses its own timeline; aim never controls collision timing.
    MeleeAimCaptureLeadSeconds = 0.14,
    MaxMeleeAimWindowSeconds = 8,

    -- RobloxLineage attack-facing contract. A planted attack can twist the upper
    -- body up to this yaw. Only the overflow is assigned to whole-character yaw.
    TorsoYawLimit = math.rad(70),
    -- Moving bow and melee share a bounded torso and reverse-gait policy.
    -- At 135 degrees from travel, face opposite travel and walk backwards.
    -- Keep that gait until 130 degrees to avoid oscillation near the boundary.
    MovingTorsoYawLimit = math.rad(135),
    BackpedalExitAngle = math.rad(130),
    -- Server melee orientation follows the most recent validated camera aim
    -- even on an attack started before the physical root has finished turning.
    TorsoAimResponse = 26,
    -- Local pitch is applied to the spine bridge after authored source poses.
    TorsoPitchUpLimit = math.rad(65),
    TorsoPitchDownLimit = math.rad(55),
    -- Downward camera pitch is softened only within point-blank melee reach.
    -- This avoids the head dipping into a nearby target, while allowing full
    -- vertical tracking again by 9 studs. Does not change weapon hit range.
    CloseAimPitchNeutralStuds = 3,
    CloseAimPitchFullStuds = 9,
    -- Stationary melee ramps root overflow over this time. The bow uses the
    -- same interval as its exponential live yaw response to a changing reticle.
    FacingTurnSeconds = 0.28,

    -- RobloxLineage-style upper-body composition: legs stay on combat locomotion
    -- while the source attack animation drives only the spine subtree.
    UpperBodyAttackEntryBlendSeconds = 0.10,
    UpperBodyAttackExitBlendSeconds = 0.30,
    UpperBodyAttackTrackReadySeconds = 1.0,
    UpperBodyAttackTerminalLeadSeconds = 1 / 120,

    DebugLogs = true,
})
