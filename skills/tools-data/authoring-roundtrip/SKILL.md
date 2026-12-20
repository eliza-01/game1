---
name: authoring-roundtrip
description: "Change a Control Center authoring flow and prove that the saved edit reaches the intended catalog consumer. Use for editor fields, revisions, activation, rollback, or stale data in the authoring UI."
---

# Authoring round trip

## Process

1. Start at the author's actual control. Trace the field through the browser payload, API read/write handler, owning service, stored revision and consuming loader. Record the IDs and revisions at each boundary; distinguish a broken editor from a stale Host Agent or an already-loaded Play session. Do not solve a storage mismatch by patching a rendered label.
2. Identify what the action promises: editing locally, saving a draft, applying a version to an active record, or exporting. Do not impose quest activation on ordinary registered items. Adapt the existing domain service and capability response; missing capabilities or stale revisions must produce an actionable error, not success with silently dropped fields.
3. Exercise the entry point in a disposable project-data copy. Start from an existing record; edit, save, reopen, compare ID and fields, then apply only if requested. Check double submit, conflicting revision, failed validation and a neighboring record. Rejected edits must leave the active snapshot unchanged. For narrow screens check that the primary action and feedback remain reachable.
4. Pass the exported identity, schema/revision and affected loader to gameplay and QA through the lead. A browser save, an exported file and a new server observing it are different results.

## Worked trace

For quests: `system/control-center/static/quest-dialogs.js` -> `system/control-center/api/quest_dialogs.py` -> `services/quest_drafts.py` or `services/quest_dialog_catalog.py` under that same control-center directory. The draft file is `assets/authoring/quest-drafts.json`. Applying to an active quest checks both revisions. `default.project.json` maps `assets/manifests/quest-dialogs.model.json` to `QuestDialogData`; `src/server/npc/NpcCatalog.luau` reads an immutable snapshot. The isolated `system/verify/npc_authoring_browser.py` uses real Chromium and a fake Studio bridge; it cannot prove native gameplay.

References: [Python temporary directories](https://docs.python.org/3/library/tempfile.html) for fixture isolation; [Rojo project format](https://rojo.space/docs/v7/project-format/) for the producer-to-instance mapping.
