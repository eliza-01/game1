# NPC Interactions: Roles, Quests, Buffer, Shops

## Current contract (schema 3)

- `NpcPlacedRole` resolves one explicit placement `roleId`. Roles own name/title localization and optional `shopId` and `bufferId`. The same role may be assigned to several placements.
- `DialogService` projects the role's service capabilities without storing authored dialog/action records. `NpcDialogService` adds active authored quest choices (`NpcQuestRuntime`). A single service without relevant quests opens directly; multiple services or quests produce server-issued option tokens. `NpcInteractionService` checks range and actor state, including on selection.
- `ShopService` owns published offer validation and inventory transactions. `NpcBufferService` owns authored buff offers, server-authorized session, current price, Gold (#61) inventory charge and effect application. Gold is refunded if effect application fails. Paid offers fail closed when no transactional inventory is available. `BufferEffects` and `NpcBufferController` are shared with GP through the existing test adapter; GP currency is not gameplay authority.
- `QuestDialogData` schema 3 contains `roles`, `buffers`, `shops`, `questDefinitions`, `questPresentation`, previous/inactive versions. The web catalog enforces revision checks, unique supported buff effects and nonnegative integral prices. `Skills` retains effect power and duration ownership; Buffer profiles specify offers only.
- Active authored quests keep the direct compass `QuestDirectionGuide`; the previous quest-route acquisition, API and Studio route editor are removed. Rescue Routes remain independent and unchanged.

## Authoring

NPC Interactions > Roles / Quests / Buffer / Shops. Save a Buffer profile, then bind it to a role in either Roles or Buffer. Assign that role to an NPC placement. The default unbound profile has the four prior GP buffs, each 5 Gold. Existing shop bindings and all active/archived quest content were preserved by schema migration.

## Acceptance

Live Control Center schema 3, browser edit payload, isolated catalog persistence/CAS, buffer transaction scenarios, direct/mixed role dispatch, authored quest and compass scenarios, Rescue Routes tests, verify.py and Rojo build passed. Native Studio Edit sync and one Studio Play startup verified: placed roles, inventory, buffer remotes and client panel loaded. Native paid purchase through a bound ordinary NPC and published Runtime remain unverified; no Place publication was performed.
