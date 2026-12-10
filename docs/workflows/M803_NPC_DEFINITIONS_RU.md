# M803 · NPC definitions, profiles and animation contract

## Architecture

- **Asset** (`NpcSlug`): existing registered visual rig, model/materials, textures, animation registry, sockets, equipment, hitboxes, MNPC shell / LOD and sound identity. Never duplicate these for a named character.
- **Profile**: shared gameplay parameters already consumed by NPC runtime: MaxHP, Damage, Defense, AttackSpeed, RunSpeed, CritChance, retaliation and attack radius. `asset_default` keeps the exact current authored asset/species defaults. Civilian, City Guard and Elite Guard are editable starting presets, not changes to existing NPCs.
- **Definition** (`NpcDefinitionId`): stable ID, immutable asset link, Name (empty inherits existing localized asset name), optional Title, Profile ID and sparse personal overrides. Empty fields inherit; explicit zero/false retained. Name/Title are literal authored text, no numeric suffix stripping or automatic translation. Shared profile edits affect inherited parameters on the next spawn/Play, not already living agents. Asset equipment remains inherited, not overridden by this stage.
- **Spawn** (`SpawnId`): position, yaw, map/place, respawn delay, home leash, enabled. Multiple spawn points may use a definition; named characters needing independent identity use separate definitions. Definition/Profile deletion rejects references; asset deletion rejects both placed and unplaced definitions.

## Authoring

NPCs → Spawns: choose New NPC, select asset, Name, Title, Profile; expand individual overrides if needed. Placeholder indicates inherited value. Save NPC, Preview & Place in Studio, Register Spawn. A saved definition can be reused or edited without changing its placement. Shared profile update is explicitly confirmed; Save values as new profile creates an independent profile. Selecting another definition with unsaved edits requires confirmation. NPC asset registration remains in existing NPC Assets and Animations.

## Canonical animation slots

`<model_slug>_<weapon_set>_<slot>[_NN].rbxm` or `.rbxmx`, lower case, exact numbered model slug; weapon sets `base`, `unarmed`, `1hs`, `2hs`, `bow`. Existing compatibility options, published ID and runtime slots are retained. The suffix is mandatory for variant slots (`01..999`) and absent for singleton slots.

| Slot | Example | Semantics |
|---|---|---|
| idle | guard_02_base_idle.rbxm | resting loop |
| idle_special | guard_02_base_idle_special_01.rbxm | weighted idle variant, one shot |
| walk | guard_02_base_walk.rbxm | walking loop |
| run | guard_02_base_run.rbxm | running loop |
| combat_idle | guard_02_1hs_combat_idle.rbxm | combat stance loop |
| attack | guard_02_1hs_attack_01.rbxm | attack variant, one shot |
| death | guard_02_base_death.rbxm | death, one shot |
| dialog | guard_02_base_dialog.rbxm | optional talk loop; Runtime consumer planned M804 |

Canonical names bind automatically on Scan. Noncanonical names go to Unassigned, with suggested slot/set/variant if recognized; user confirms Assign. Unknown names can be explicitly mapped. Real source filename provenance is saved on the clip and warning remains after re-scan/restart until corrected via existing Rename/Type workflow or a canonical source. Published ID, clip identity and publication history preserved by rename. Existing older records without original filename provenance are not guessed or forced to republish. Duplicate slots and skeleton compatibility keep existing safety policies. Missing slots shown in coverage; optional NPC animation missing does not prevent spawn. No invented attack, movement or dialogue clips.

## Migration and runtime

Control Center startup idempotently adds identity/profile data to `assets/manifests/npc-spawns.json`, saves original as `npc-spawns.m803.backup.json`, creates one deterministic definition per previous spawn with asset defaults and empty overrides. Geometry, spawn ID, sync fingerprint, existing models, animation bytes/IDs and settings unchanged. Generated server `NpcSpawnRegistry.luau` includes definitions/profiles and digest. No user DB/manifests in patch; original animation DB gets one provenance column. Name/Title on current pooled overhead view, reset on release. Profiles resolved once per NPC incarnation; no new Heartbeat, RemoteEvent, per-NPC animation clones or new AI scheduler. Same visual asset and MNPC lifecycle. Existing spawn records without new reference retain their pre-M803 defaults until export; missing referenced identity/profile is diagnosed, not silently substituted.

## Acceptance

1. Start Control Center normally, keep Rojo connected. Verify six previous spawn records and backup. Existing guards retain current stats/AI and placement.
2. Create two new definitions with `guard_02` and City Guard. Give different Name/Title; override MaxHP for only one. Save, place both. Check name/title, HP, respawn, retaliation, LOD and inherited animations/audio.
3. Edit shared profile, restart Play; inherited values change, overrides stay. Test explicit false and zero. Confirm referenced definitions/profile cannot be removed.
4. Scan canonical and noncanonical clips; confirm Assign suggestion, persistent WARNING after rescan, correct name with Rename preserving publication ID. Check dialog appears as optional and runtime pending.
5. M804 next: server dialogue graph and interaction window; dialogue content/actions and actual dialog playback not included in M803.

Offline verification: real SQLite, manifest migration, Chromium authoring using actual controllers and repository, extracted actual profile resolver under Lua, pooled overhead actual view with Roblox doubles. Last dump migration: 6/6 preserved. Native Studio/DEV not run; five pre-existing assertions against retired NPC AI call sites reproduced on M802i.
