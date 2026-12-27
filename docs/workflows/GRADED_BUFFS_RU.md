# Graded buffs / Haste

- Skills -> Buffs: 50 independent profiles (Might, Earth, Life, Wind, Haste × ten grades), each has its own power, duration, cooldown and stable ID. Default D power is preserved; Haste D adds 20% attack speed. Each subsequent grade is 1.2 × the D base per step, rounded to hundredths.
- D 1–9, C 10–19, B 20–29, A 30–39, S 40–49, S+ 50–59, SS 60–69, SS+ 70–79, SSS 80–89, SSS+ 90–100. These are buff ranges, not equipment requirements. Current progression cap remains 35.
- NPC and GP buffers choose the current eligible grade by the target's server level. RPC includes effect and exact displayed skill ID; mismatched/stale requests fail before gold is spent. The central effect application checks the level on application only. A successful purchase replaces the previous effect without stacking, preserving the unrelated buffs and cancelling old expiry callbacks by identity.
- Active effects are not revalidated or removed at level-up. HUD uses the actual applied skill ID and reported stat gain, with the D icon inherited when no grade-specific art is assigned. NPC offer prices remain per effect and use the existing buffer profile.
- `config/balance/gameplay.json` is the authoritative catalogue; `BalanceRegistry.luau` is generated. Historical snapshots gain missing grade rows during explicit restore. Existing D IDs and settings are preserved.
- Tests: `python -m unittest discover -s system/verify -p test_graded_buffs.py -q`, `node system/verify/graded_buffs_runtime.mjs`, `node system/verify/graded_buffs_browser.cjs`, `node system/verify/npc_buffer_runtime.mjs`.
