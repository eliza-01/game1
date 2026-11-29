# M671 · Interface / Icons / Gameplay publication

M670 atlas is renamed without changing PNG bytes: `assets/authoring/ui/interface_gameplay_01_640x512_atlas.png`. Matching JSON uses the same stem and exact M670 rectangle coordinates. Canonical family `interface_gameplay_01` (version 01), resolution 640×512, 128 px cells. No user-owned JSON or generated runtime registry changed.

AM Interface → Icons / Gameplay: source preview, per-cell previews, canonical filename, Publish atlas, recorded Image ID and moderation state from the registry, Refresh. Existing Monsters and Skills / Buffs remain unchanged. The packaged source GET is read-only; publication uses existing reviewed AtlasRegistry route, credentials, checksum verification, history, dedup and pending upload protection. No second image registry or uploader. Conflicting registered source is not replaced automatically; make an explicit new version. Recorded ID is not proof of moderation approval or native accessibility. No API key sent to browser.

Offline acceptance: source/map validation, mocked Open Cloud create/result, identical bytes dedup, persisted ID on refresh, conflict rejection. Real Open Cloud and Published DEV NOT_RUN. After successful owner publication, use the recorded ID to connect the central runtime sprite consumer; no fabricated ID, no gameplay icon migration in this patch. Debug M670 unchanged.

M672 supersedes the pending runtime connection: export the already recorded Image ID at Control Center startup and after reviewed publication. See M672_GAMEPLAY_ICON_RUNTIME_RU.md.
