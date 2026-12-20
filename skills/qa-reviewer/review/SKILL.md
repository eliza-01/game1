---
name: review
description: Independently review an Eyesland change, select regression checks, and report which evidence is verified offline, in local simulation, in Studio Play, or in Published Runtime.
---

# Independent acceptance review

Read `team/qa-reviewer.md` and the lead's brief. Review the actual candidate, not the implementation summary. Use the user's entry point and expected behavior. Leave implementation changes to the owner; if you wrote a fix, another reviewer verifies it.

## Choose the checks

1. Record the base and candidate revisions, including changed local artifacts; don't test a stale Play session or a different catalog. Read the focused diff, the applicable contract, and `docs/workflows/DEVELOPMENT_AND_VALIDATION_RU.md`. Trace changed producers and consumers through the actual editor/API → persistence → generated export → Rojo mapping → runtime → presentation paths where applicable.
2. Select a primary success case, a relevant rejected or interrupted state, and an existing dependent behavior. For cross-layer changes, exercise a real save/read/export/consume round trip, not just string matches or unrelated fixtures. Check authority, state ownership and cleanup at handoff/respawn, plus touch/PC or localization only when relevant. Exercise migrations and recovery on disposable copies, not the user's active data.
3. For code changes, use the project's baseline commands and affected suites:
   ```powershell
   python system/verify/verify.py
   python -W error::ResourceWarning -m unittest discover -s system/verify -p 'test_*.py' -q
   ```
   Require a successful exit and inspect failures/skips; `verify ok` alone is not a verdict. For affected Luau use `python system/studio-plugin/validate_luau.py` (narrow guard, not a compiler) and an applicable domain harness; for JS use `node --check <file>` plus a behavior test when needed. For docs-only review, verify the changed documents and references instead of starting the game.

## Keep evidence levels separate

| Level | What earns a pass |
| --- | --- |
| Offline | Relevant validators, unit tests, syntax checks or fixture tests actually pass. Record any substituted services or data. |
| Local Runtime simulation | Relevant production Luau behavior executes in a local harness, e.g. `system/verify/authored_npc_quest_runtime.mjs` when testing quests. Name Roblox substitutes and resulting limits. An editor/browser fixture isn't a Roblox Runtime check. |
| Studio Play | The correct authorized Place/build is synced and replayed in a fresh native session. Observe both client and server where relevant; use a second client for observer/replication cases. Device emulation checks layout and input adaptation, not physical-device performance. |
| Published Runtime | The same candidate is observed in an authorized closed DEV experience on the expected PlaceVersion/fresh server using Roblox Player. A Rojo build, Studio PASS, or old report is not this evidence. Do not publish, switch branches, mutate live data or start shared Studio work without scope and coordination through the lead. |

Use [Studio testing modes](https://create.roblox.com/docs/studio/testing-modes) to choose the native setup. Use `../profiling/SKILL.md` for performance changes. Follow `docs/workflows/M705_PUBLISHED_RUNTIME_ACCEPTANCE_RU.md` for the existing private published capture and export.

Report only to the lead: `scenario | evidence level | revision/environment | expected vs observed | PASS/FAIL/NOT RUN | evidence or blocker`. Omit unnecessary identifiers or private data. State severity and file/line for findings. A skipped, incomplete, unverified or unavailable required case is NOT RUN, not PASS; preserve the reason. Return blocking failures to the feature owner via the lead, then independently rerun the failing and adjacent cases. The lead makes the integration decision.
