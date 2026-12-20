---
name: database-projection
description: "Evolve an Eyesland persistence schema, registered-item read view, or localized text projection. Use for migrations, revision identity, sparse locale edits and drift between canonical data and generated files."
---

# Database and projection changes

## Process

1. Name the authority per field before choosing a table. Economy and shared localization use PostgreSQL; asset replacement history has a separate MySQL migration tree; some authoring domains are file-backed. A matching slug or visible manifest is not evidence that it is the write model. Trace the caller and any second consumer before adding storage.
2. For PostgreSQL, inspect `system/control-center/services/economy_postgres.py`: migrations are sorted SQL files, run under a transaction-scoped lock and recorded by filename. Do not edit an installed filename in place. Add the next available migration in `system/control-center/migrations/economy_postgres/` only for an actual schema change; coordinate its number with the lead. Preserve durable IDs, old rows and required constraints. Treat DB commit and filesystem export as separate failure boundaries.
3. Reuse the owning read model and exporter. Example: `services/registered_item_projection.py` under Control Center selects effective registered stock separately from approved use effects; do not make a new item registration table or infer item use from stock. `services/item_catalog.py` exposes the manifest and Luau projection paths. Specify how to detect stale output and regenerate through the owner; never fix only one generated copy.
4. For role names and titles, follow `system/control-center/localization/postgres_catalog.py`. Preserve untouched languages, stable localization keys and the distinction between absent text and an explicit value. Resolve missing labels to English for display, not by inserting English into every locale slot. Check the catalog's own verification of JSON and Luau against its canonical snapshot.

## Check

Use an explicitly disposable database and temp export root. Exercise clean initialization, upgrade of representative prior data, migration rerun, rejection/rollback, affected foreign references and repeatable projection. For localization, test a missing language, a real translation and an unrelated language surviving a RU/EN edit. `system/verify/npc_localization_postgres.py` has a guard for a separate, empty test database. If that environment is absent, mark integration NOT RUN; do not run the suite against the shared DB or publish a substitute manifest.

Reference: [PostgreSQL transactions](https://www.postgresql.org/docs/current/tutorial-transactions.html).
