---
name: item-quest-transactions
description: "Change Eyesland server-side item grants, purchases, exchanges, or quest credit and hand-in. Use when ownership, progression and receipts must agree."
---

# Gameplay: item and quest transactions

## Process

1. Identify the owner **in this mode** before changing anything. Read `src/server/inventory/StudioEconomyMode.luau` and the caller: session inventory, gated Studio/PostgreSQL and character roster DataStore are not interchangeable. `NpcQuestRuntime.luau` gates authored quests on session ownership, not the durable roster or Studio PG. Don't add a second writer, enable a different mode just to pass a test, or promise rejoin persistence from a session result.
2. Follow the authority from its actual input. For shops see `src/server/npc/ShopService.luau` and `ShopOfferBook.luau`; for quests see `NpcCatalog.luau` → `NpcQuestFlow.luau` → `NpcQuestRuntime.luau`. Rojo maps the authored quest export to `QuestDialogData` in `default.project.json`. UI, draft text, prices displayed in a widget, and quest navigation are not state authorities. Keep accepted definitions pinned; an updated catalog must not reinterpret a player's old stage.
3. Resolve the offer/stage into a server-owned take/give plan. Use `ItemInventoryService.Purchase` or `QuestExchange` where applicable rather than a pair of independent Take and Grant calls. `src/server/inventory/ItemStackInventory.luau` handles capacity, stacks, and supported unique instances: quest debits are stack-only; a unique grant and its instance ID are not a stack count. Treat gold as a catalog item on an item exchange. If the requested operation lacks support in a target mode, surface the boundary; don't hide it with a silent conversion or partial reward.
4. On retry, keep the same operation identity for the same intent. For a shop inspect the existing session sequence/replay record; for a quest recheck the active stage and its ordered transition. Emit gameplay credit for committed net acquisition and a source-tagged presentation receipt only after success; a failed notice must not make a committed grant retryable. In the session path, `ItemInventoryService` already notifies; don't duplicate it in the caller. A journal read or reward preview must not mutate progress.

## Check

Run the narrow case plus a failure and replay. Example: two costs pay for a unique tool; exact debit/grant and one receipt on success, no mutation on insufficient balance/full bag, no second grant on retry. For an obtain stage, distinguish preowned items from acquisition after acceptance; a starting grant must not satisfy a later stage by accident. When persistence itself is in scope, verify against the designated store, including reconnect/rejoin, not an in-memory table. Never enable Studio access to production data to prove it.

From the repo root, choose `node system/verify/npc_shop_purchase.mjs`, `node system/verify/authored_npc_quest_runtime.mjs`, or `node system/verify/reward_receipts.mjs` against their fixtures with existing luau-web. Report store/mode, revision or fixture, before/after state and event counts. Local Luau integration is not Studio Play or Published Runtime evidence.

References: [Roblox client/server runtime](https://create.roblox.com/docs/projects/client-server), [retry and persistence semantics](https://create.roblox.com/docs/cloud-services/data-stores/best-practices).
