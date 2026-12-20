---
name: integration-gate
description: "Reconcile change receipts and decide if an integrated Eyesland change is ready. Use after parallel changes or when acceptance depends on Roblox runtime or a shared authoring pipeline."
---

# Lead: integration gate

Use after implementation and before declaring a combined change ready. The lead makes the readiness decision; independent QA produces the verification evidence.

## Process

1. Reconcile scoped diffs and owner receipts against the agreed brief. Check the actual combined candidate and its producers and consumers, not only individual patches or old test runs. Preserve unrelated edits. If an overlapping write, dirty baseline, or mismatched revision invalidates a receipt, rebase the affected claim and request fresh checks.
2. Pin the evidence to the candidate: checkout/diff, relevant manifest or data revision, and environment. For native checks also identify the synced place and fresh Play session, or the published target and deployed build. Inspect Rojo with `sync.ps1 -status` when relevant; server health is not proof that Studio loaded the change.
3. Obtain separate QA verdicts for offline checks, local Runtime simulation, Studio Play, and Published Runtime. Record each required scenario, PASS / FAIL / NOT RUN, evidence or blocker. Use a Studio server/client or device mode when the scenario requires it; an emulator is not physical-device performance evidence.
4. Return blocking failures to the feature owner. Retest the corrected integrated candidate independently; another reviewer verifies a fix authored by QA. Report only completed checks and exact missing prerequisites.

## Rules

- Required FAIL or NOT RUN blocks readiness. Do not manufacture evidence by restarting a shared service, saving a place, or publishing. Get authorization where required, coordinate a single owner of native operations, and stop if target identity is uncertain.
- `export-runtime-acceptance.ps1` retrieves already-collected published QA reports when applicable; it does not run or replace the scenarios. Do not start or restart services for documentation-only changes.

## Check

Use the [project validation workflow](../../../docs/workflows/DEVELOPMENT_AND_VALIDATION_RU.md) and [Roblox testing modes](https://create.roblox.com/docs/studio/testing-modes) to choose evidence. Before closing, match every required verdict to the candidate, environment, and observed result; retain any blocker in the handoff.
