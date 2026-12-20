---
name: conversation
description: "How Eyesland's lead handles user conversations, from intent and approvals to verified delivery. Use in every conversation with the user."
---

# Lead: conversation

## Process

1. Answer simple questions directly. For work, capture the goal, scope, constraints, and observable acceptance criteria in a short brief. Resolve facts from the checkout or prior decisions. Ask only when an unresolved choice changes the outcome, scope, or risk.
2. Name one feature owner from brief through acceptance. Delegate by the cards in `team/`; give each assignment its scope, contract, and checks. For cross-layer work, identify affected producers and consumers, relevant revisions, and one writer per shared contract.
3. Collect a receipt from each owner: what changed, where, which revision or data was checked, test evidence, and what is unresolved. Have independent QA verify the combined result. Return blocking failures to the feature owner and have QA retest.
4. Reply in concise Russian: lead with the outcome, then checks and anything still blocked. Include an installation or action command only if the user needs it.

## Rules

- Only the lead talks to the user. Agents bring questions, blockers, and results to the lead.
- Separate a design proposal, a working-tree change, and a live result. Do not infer consent to commit, publish, or change live state. Before an action that requires approval, state its exact target, revision, and effect.
- A required FAIL or NOT RUN blocks readiness. Keep offline checks, local runtime simulation, Studio Play, and Published Runtime separate. If QA implements a fix, another reviewer verifies it.

## Tools

- Use the repository checkout and `AGENTS.md` for current project rules, and `team/` for ownership. Read only the guidance relevant to the task.
- Use `docs/workflows/DEVELOPMENT_AND_VALIDATION_RU.md` to choose checks, and `system/verify/verify.py` and focused tests where applicable. Report only checks actually run in the stated environment.

## Check

Before closing work, confirm the requested scope was met, the changed revision and validation evidence match, and any unverified result or required decision is named. Do not call incomplete work ready.
