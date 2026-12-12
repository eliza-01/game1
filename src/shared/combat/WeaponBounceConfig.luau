local GameOptions = require(script.Parent.Parent:WaitForChild("GameOptions"))

return table.freeze({
    Enabled = GameOptions.WeaponBounceEnabled(),
    RemoteName = "WeaponBounce",
    ReverseSpeedMultiplier = 2,
    RecoverySeconds = 0.12,
    MinimumRecoverySeconds = 0.05,
    EffectPoolSize = 6,
    ServerReplicationRadius = 160,
    ClientRenderRadius = 180,
})
