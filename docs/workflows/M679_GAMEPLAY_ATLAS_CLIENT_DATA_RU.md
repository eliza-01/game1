# M679 · Gameplay atlas stable client data

Owner M678 screenshot: rendered Aim/Settings/DBG glyphs, text fallbacks Attack/Jump/Coins and weapon types. That means M673 did not successfully bind the standalone atlas data; it does not prove why. Diagnostic M678 contains a valid generated ID 128023808304158 and 20 rectangles. AtlasRegistry row 88 has matching source/publication hashes and stored moderation state Reviewing. Live asset accessibility and live Studio tree cannot be confirmed offline.

## Contract

- One existing module HudIconArt is the client presentation data boundary, used by HudIcons before M672. The generated module contains existing non-atlas glyphs plus one `art.Atlas` table. The original glyph source is moved to `assets/authoring/ui/hud_icon_glyphs.luau`; exporter renders it with the JSON rectangles and current published Image Asset ID. No duplicate runtime atlas or new image ID, no procedural replacements for authored sprites.
- Existing startup and reviewed publication export routes remain the same. Source hash verification, binding and atomic export remain. The standalone shared GameplayIconRegistry and M673 replication observer are removed. verify.py checks complete source projection and old module absence.
- HudIcons assigns Image and rects synchronously. Native ImageLabel.IsLoaded controls removal of fallback; a short-lived property subscription disconnects when loaded (or Roblox destroys the instance). A single delayed diagnostic reports fetch status if no sprite is ready; no additional explicit network fetch or continuous poll. Invalid/unpublished data warns once and does not block boot. Existing non-atlas glyphs and debug dock are unchanged.
- Installation: stop Play, apply M679 on M678, restart only host agent (export implementation changed), ensure Rojo session via sync.ps1, confirm StarterPlayerScripts.Game1Client.HudIconArt in Studio, start fresh Play. Expect `[game1][interface] Gameplay atlas rendered: rbxassetid://128023808304158`. If `not rendered` appears, inspect fetch and Creator Dashboard moderation/experience permissions. Do not republish blindly. Published compiled Runtime requires a fresh build/publication as usual.

## Verification

Offline: actual renderer Lua mock (ready, late, failed, absent, invalid data); actual generated data matches JSON and glyph template; synthetic PNG publication/invalidation using real AtlasRegistry; original production PNG omitted in diagnostic archive. Native Studio/PC/mobile and cloud asset readiness NOT_RUN.
