---
name: authoritative-actions
description: "Implement or change an Eyesland server action whose effect depends on character, equipment, target, or timing: combat, stats, skills, or world movement."
---

# Gameplay: authoritative actions

## Process

1. Trace one real input through its client sender, server handler, state owner, effect and client projection. Locate registration in `src/server/bootstrap/ServiceCatalog.luau` and Rojo visibility in `default.project.json`. Tell the lead which producer or consumer needs a coordinated edit. A server-owned action does not require enabling a new engine replication mode.
2. Keep the request small: an intent and the identifiers needed to resolve it. Resolve permissions, current character, equipped weapon, target and applicable numbers on the server. Separate **known** from **usable now** for a weapon skill: an equipment change need not erase learned state or bindings. Don't introduce a class tree, cooldown rule, or new profile field by analogy to another game.
3. For a delayed effect, define what is fixed at acceptance, what must still be true at resolution, and when resources or cooldowns commit. Reuse an existing action identity where it fits. In combat see `src/server/combat/AttackSessionStore.luau` and `AttackService.luau`: character/serial, equipment and stun epoch guard ordered hit checkpoints. An old callback must not hit, charge, or cancel the next action. Use one authoritative resolution; presentation may anticipate, not apply the effect.
4. Follow the relevant domain owner, not one universal skill service. For damage: `AttackDamageResolver` → `DamageService`; for stat modifiers: `src/server/character/CharacterStatsService.luau` and its source IDs; for repeated use of world travel: inspect `src/server/world/HouseElevatorService.luau` (authored destination, upright placement, warp mark, spatial invalidation, velocity and camera sync). Share the transfer mechanics when appropriate, not the elevator's floor-selection policy. If streaming prefetch yields, recheck character/action and destination afterward; a client not seeing a part doesn't make that part absent on the server.

## Check

Select one relevant path and exercise its observable outcome, a refusal, and cancellation/replacement before a delayed resolution. For a two-hit action, verify order, no duplicate hit, and total damage after mitigation/rounding; for a warp, verify destination and facing on the server and camera continuity on the client. Keep bounded work off idle frames; retire timers/connections on removal.

From the repo root, examples: `node system/verify/hands_double_hit_runtime.mjs` (local Luau VM, requires the existing luau-web dependency) or `luau system/verify/house_elevator_floor_m485.luau` (route policy only; run if the Luau CLI is available, otherwise mark NOT RUN). Neither establishes native physics, streaming or replication. Give the lead the touched contract, selected checks, observed outcomes and native gaps for independent QA.

References: [Roblox remotes](https://create.roblox.com/docs/scripting/events/remote), [streaming destinations](https://create.roblox.com/docs/workspace/streaming/techniques), [Luau tagged unions](https://luau.org/types/unions-and-intersections/) for explicit request/result variants.
