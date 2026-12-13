# M361 · Studio melee debugging and hit effects: code review

## Findings verified in source

1. M360 rebuilt 69 anchored Parts (64 sectors, four boundaries, one aim ray) at 15 Hz, including a ground Raycast, producing discontinuous presentation. Sampling speed was mistaken for positional refresh rate.
2. Separate debug hitbox contact classification runs at 8 Hz when enabled. This is deliberate diagnostic feedback; it is **not** the server's authoritative HitEnd snapshot. It cannot apply damage.
3. Both effect pools ran idle RenderStepped handlers forever, even with all sparks disabled.
4. Test Loadout destruction detached the radius handler but did not detach the hitbox handler / destroy its pooled Parts.
5. Server `AttackDamageResolver` called `HitEffectService.Publish` even when `DamageService.Apply` returned zero. This could show a spark without lost HP. It does not by itself explain every reticle flash.
6. Headshot aim guide was an emissive Neon Part that could pass in front of the camera. Its appearance should not be confused with a server-generated spark. No source path makes Test Loadout *emit* `CombatHitEffect` by itself.

## Changes

- Melee outline now consists of client-only Beam instances on RootCollider attachments. It follows character movement and yaw without redraw; geometry rebuilds only on root/radius/arc/height change. Ground Raycast removed, because the server's damage sector is rooted in RootCollider, not the ground surface. The guide stays camera-relative, non-emissive, and never participates in physics queries.
- Contact coloring remains a sampled 8 Hz Studio visualization. UI label shows its rate and a cumulative sample count, so debug cadence remains observable. Target model enumeration remains once/second from CollectionService rather than full Workspace.
- On GUI destruction, both subscriptions and visual pools are destroyed.
- A damage spark is published only for `finalDamage > 0`.
- A single shared HitSparkPoolTicker subscribes to RenderStepped only during actual pooled spark playback and disconnects after the last spark finishes.

## Studio verification required

- Move, strafe, rotate, jump, change AttackRadius and MeleeArcAngle; confirm outline follows without positional steps; compare with server HitEnd in moving-target scenarios.
- Toggle both debug overlays repeatedly; observe `Game1AttackRadiusPreview`, `Game1TargetHitboxPreview`, and `MeleeArcDebugAnchor` cleanup after deactivation/respawn/GUI destruction.
- With no attack, confirm no `_Game1LocalHitEffects` or `_Game1LocalWeaponBounceEffects` spark activation. If flashes remain: inspect which pool is active. A static code review cannot prove the visual origin on a specific Studio Place.
- Test shielded/zero-damage contacts, weapon bounce into solid assets, multi-target hits, and critical/headshot effects.
- Measure client Lua/RenderStepped/Beam rendering with MicroProfiler. Beam vs Part GPU costs vary by device, so no absolute FPS gain is claimed without measurement.

## M816 · Live Test Attack Arc

- TL: numeric arc row immediately after Radius, ±5° / direct input / RESET, supported range 1–360° (same as `AttackService` and `MeleeArcGeometry`). Scrollable body keeps existing controls accessible on shorter viewports. No duplicate combat geometry or new authored data.
- `GetTestLoadoutCatalog` returns `meleeArcAngleDegrees` from existing `WeaponEquipService.ListAvailable` and `actualMeleeArcAngleDegrees` from the current character. `ApplyTestLoadout` returns the actual arc; client also subscribes to `MeleeArcAngle`, equipped slug and character replacement. A pending dropdown selection is not an equipped weapon.
- `SetTestAttackArc` is a single additional RemoteFunction in the existing authorized debug service. Shared validation with Radius rejects nonfinite inputs, clamps valid inputs, rejects Gameplay Test and unauthorized clients, and rejects stale character/weapon requests for arc. It modifies only the existing character attribute. RESET resolves the current weapon through `WeaponEquipService.GetAvailable` (Hands fallback `AttackConfig.MeleeDefaultArcAngle`). No new player-persistent arc override: Equip/Unequip/Respawn restore the registered angle; Radius session override remains unchanged. Bow combat ignores melee arc and M815 does not draw it for bows.
- Actual HitEnd actor/gathering resolution, movement facing cache and debug sampler already read the same attribute; no production attack code is changed. No additional frame callbacks, raycasts or gameplay instances. Ordinary players do not acquire a debug endpoint when debug is disabled.
- Offline: M816 actual server module and shared UI binding (Lua syntax adaptations and Roblox API doubles), M815 real preview with 1/30/75/108/180/270/360°, M358, M361, M364: 17/17 PASS. M320 + old Studio UI suites: 5/8 PASS; the three failures reproduce on M815 (old bow range assertion, dock layout assertion, weapon-filter DOM test). Updated structural checks for the shared radius input; no unrelated fixes. Native Studio/Published Runtime NOT_RUN.
- Owner acceptance: enable Attack Radius preview, edit angle to 30/180/360 and swing while moving the reticle; actor and tree hits must follow visible sector subject to the existing aim replication delay. RESET restores weapon balance. Switch weapons and hands via Test Loadout and actual weapon selector; read the actual angle, no previous override leak. Respawn, confirm arc default and unchanged radius behavior; bow, Gameplay Test denial and unauthorized published clients; narrow mobile panel remains scrollable. Rebuild and repeat in published DEV when needed. Do not mark native accepted without results.
