---
name: stateful-surfaces
description: "Implement NPC, shop, quest journal or inventory feedback screens that render server state. Use for modal routing, pending actions, stale responses, localized copy and reward receipts."
---

# Stateful player surfaces

## Process

1. Identify the entry, action, server response and view. Start at `src/client/init.client.luau`; follow only the relevant feature. For an NPC interaction use `src/client/npc/InteractionWindowRouter.luau` and `src/client/npc/NpcModal.luau`: one server-routed interactive surface, not a second popup opened by proximity. Do not turn a noninteractive receipt into a modal.
2. Keep UI choices (expanded row, selection, remembered position) separate from server facts (inventory, availability, progress, tracking). Define the normal, pending, refused/expired and closed states. Send an intent referencing the contract's stable ID, not display text or row index. Reuse existing session/sequence or revision fields; coordinate a missing contract with gameplay through the lead instead of guessing success on the client.
3. Follow the actual request lifecycle. `src/client/npc/ShopWindow.luau` binds a pending buy to an offer and server session; `src/client/npc/QuestJournalController.luau` rejects stale details after refresh. Block duplicate submissions, scope responses to the originating view/request, and detach on close or respawn. A timeout is not proof that a purchase failed: refresh authoritative state rather than replaying a charge.
4. Put the next meaningful action in the footer. Use authored titles, dialogue and goals for their own purposes. For dynamic labels use `src/client/localization/LanguageState.luau` and NPC-specific `src/client/npc/NpcText.luau`; respect the selected locale, English/authored fallback and real item icon or labelled placeholder. Do not invent a separate translation, expose a key, or send formatted text as an identifier.
5. For acquisition, use the existing server receipt consumer `src/client/inventory/ItemInventoryFeedback.luau` with `RewardReceiptView.luau` in the same folder. Quest/purchase receipts are prominent; farm receipts are compact near the inventory launcher. A button acknowledgement or changed bag snapshot must not emit a second grant announcement.

## Check

For the affected slice, exercise open → action → pending → confirmed/refused; close or switch selection before a delayed response, reopen, and check one current view and one effect. Check language changes and fallback text. Reuse `system/verify/shop_quest_focus.mjs` for shop navigation, `system/verify/authored_npc_quest_runtime.mjs` for the quest flow, or `system/verify/reward_receipts.mjs` for feedback. Report the observed path and unverified native behavior to the lead; never treat mock GUI layout as Studio evidence.

## Reference

[Roblox: Studio client/server testing modes](https://create.roblox.com/docs/studio/testing-modes).
