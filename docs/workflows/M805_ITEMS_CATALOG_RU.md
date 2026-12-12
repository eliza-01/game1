# M805 · Items / canonical material catalog

## Scope and reference

Lineage II High Five / L2J is a reference model, not an imported database or licensed game source. L2J separates L2Item template properties from L2ItemInstance (owner, count, location, enhancement). EtcItem MATERIAL (e.g. Stem 1864 and Iron Ore 1869) has ID, icon, weight, reference price and stackability. Trade, drop, destruction, NPC sale and warehouse restrictions belong to template policy. Eyesland uses its own values and naming; no Lineage II IDs or art are imported.

Sources: https://github.com/rukhavi/l2j-mobius/blob/master/java/com/l2jserver/gameserver/model/items/L2Item.java ; https://github.com/rukhavi/l2j-mobius/blob/master/java/com/l2jserver/gameserver/model/items/instance/L2ItemInstance.java ; https://l2tools.org/high-five/items/stem-1864 ; https://l2db.info/high-five/items/1869?tab=drop .

## Ownership

- `assets/manifests/items.json` is the versioned source of truth for item templates (not owned items or quantities). `ItemCatalog` validates complete records, unique numeric IDs and lower snake_case slugs; IDs automatically increase; ID/slug are immutable in the API, no deletion/retirement yet. Integer catalog revision rejects stale editor submissions. Source and generated file use atomic replacement individually; a crash between writes is detected by verify/Preflight, startup regenerates the projection. No second SQLite copy of the same templates.
- `services/item_catalog.py` owns validation, persistence and export; `api/items.py` handles GET and POST `/api/items`, with one store injected by Host Agent. `Items` section uses the existing view dispatcher, browser navigation order and common styles. Search ID/name/slug/type, New, Edit, Refresh, explicit errors. Material subtypes `raw`, `processed`, `component`. Unsupported kind fields rejected rather than ignored. Icon key references existing Interface / Icons semantic slots; no image upload, no new atlas or asset IDs. Existing wood glyph fallback is available; actual PNG sprite binding may be assigned later. Key validation limits current authoring to existing item slots or unassigned. No independent icon system.
- `src/shared/items/ItemCatalog.luau` is generated and recursively freezes row/permission data; lazy require, lookup `Get(id)`, `GetBySlug(slug)` and `GetAll()`. Rojo maps the shared tree already. Runtime Preflight/Prepare requires exact authored/export parity in addition to the existing saved XML script verification. No service starts or requires this module automatically.

## First item / balance defaults

`id=1`, `slug=wood`, `name=Wood`, `kind=material`, `subtype=raw`, `iconKey=wood`, description `A basic material used in crafting and construction.` Weight 100 grams per unit, referencePrice 1 gold per unit, maxStack 9999 (stackable derived from maxStack > 1). Five permissions true: tradeable, droppable, destroyable, sellable, depositable. Price is not the final NPC shop price or market value. All balance values are provisional, editable, and not currently enforced because ownership operations do not exist. English is the default display name; item-specific multilingual content is a later extension to existing localization, not a second localization system.

## Future boundaries

- `ItemInstance` / stack owner is the authoritative server inventory; player profile stores IDs/counts and only individual mutable data, never copies template stats. One immutable template is shared by all holders. For non-stackable equipment, individual stable instance ID, enchant/binding/durability only where needed.
- Gathering, loot/drop chance and quantity, NPC shops, recipes, use/effects and equipment are independent consumers referring to the item ID. No drop tables, recipes, ownership, persistence, economy operations, weight limits or new dev grants are added here. Existing Weapons / Armor, test loadout, DevInventory and Wallet unaffected; future equipment templates reference existing registries rather than copy models/stats.
- Future kinds: weapon, armor, accessory, consumable, ammunition, recipe, quest, currency as needed; typed extensions, no speculative combat/grade/skill fields on materials. M804 remains reserved for NPC dialogue; this change uses M805.

## Acceptance

Offline: API/store create/edit/duplicate/invalid/stale revision, generated source roundtrip and stale detection, Lua module with mocked HttpService/table.freeze, Chromium navigation + editing + creation + search. Native Studio: after Rojo sync require catalog and verify id/slug, edit wood in Control Center and verify synced export in saved place. Published DEV and actual inventory/gathering not in scope. `verify.py` must pass. No new polling, remotes, physical instances or datastore calls.

Offline evidence: M805 6/6 PASS (Chromium and Lua doubles included); 52/52 PASS for M501 script freshness, M802 dev inventory, M739 icon library, Runtime Builder, M803k/l Gates, M139 plugin preflight. Existing production Runtime Builder test fixture lacked HUD icon export; supplemented fixture with real generated icon data plus item catalog, no production guard relaxed. Verify.py PASS. Native Studio/Published DEV NOT_RUN.
