---
name: contract-change
description: "Plan an Eyesland contract change across owners. Use before changing an API, persistence schema, generated manifest, or replicated payload with affected producers and consumers."
---

# Lead: contract change

Use after [conversation](../conversation/SKILL.md) frames the work, before owners start writing.

## Process

1. Pin the intended checkout or accepted dump plus applied changes. Check the actual code and relevant schema, export or place revision; a milestone note is not proof of what is installed.
2. Trace one existing record or event end to end. Record the canonical writer, intermediates, consumers, and any old and new processes that can coexist. For NPC quests a real example is `quest_dialog_catalog.py` → `assets/manifests/quest-dialogs.model.json` → Rojo's `QuestDialogData` → `NpcCatalog.luau` / `NpcDialogService.luau` → the dialog and journal consumers. Do not equate an authoring save, an exported revision, and a running server.
3. Record what changes and what stays stable: identity, shape, validation, defaults, and failure behavior. Decide whether mixed versions are compatible. If not, specify the cutover order, recovery point, and who owns each step before writing.
4. Give each owner the agreed change, claimed files or generated outputs, dependencies, and acceptance cases. Keep one writer for each shared contract or artifact. Sequence shared writes; parallelize only independent work. Leave implementation and generation to the owning roles.

## Rules

- Do not use a generated export as a second source of truth. If ownership, a consumer, or safe cutover is unresolved, stop work on that boundary until it is clear.
- The plan is not authorization for a migration, sync, restart, or publish. Apply [project rules](../../../AGENTS.md) to the specific action and environment.

## Check

Hand off a short producer → consumer map, the old/new contract, assignment and ordering, and a real end-to-end regression case. Add a stale or mixed-version case when coexistence is possible.

See the [project architecture](../../../docs/architecture/CURRENT_ARCHITECTURE_RU.md) and [OpenAI's subagent guidance](https://learn.chatgpt.com/docs/agent-configuration/subagents).
