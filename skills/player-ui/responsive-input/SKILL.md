---
name: responsive-input
description: "Build or change in-game HUD layout and gestures across touch and desktop, including hotbar slots, draggable windows and input conflicts. Not for web authoring UI."
---

# Responsive input

## Process

1. Trace the visible control to its view and input owner. For inventory read `src/client/inventory/DevInventoryController.luau`; for the mobile stick/dock start in `src/client/character/mobile/MobileLayout.luau`. Write the affected gesture and observable result for desktop, phone, and any relevant mixed-input device.
2. Keep screen layout and current input distinct. Reuse `src/client/UiInputMode.luau` to choose and watch form factor. A tap, key press or mouse movement must not rebuild the HUD or move slots. Use preferred input for hints, not for layout. Keep the existing five touch slots without key numbers and ten desktop slots unless that contract changes.
3. Pick one input owner. Use button activation for simple actions, not a second click handler on the same slot. For inspect/use/drag, follow the existing press-move-release path, match the initiating pointer and item identity, suppress the click after a drag, and cancel the gesture on focus loss or stale rows. In inventory editing, hotbar right-click clears the bind; do not silently reuse it or steal a touch drag for another action. Respect `src/client/UiInputGuard.luau` so interacting with UI does not also attack or turn the camera.
4. Anchor interactive controls inside the intended safe area. Reuse the mobile controls' reserved footprint and `src/client/WindowHeaderDrag.luau`; let draggable windows cross edges only with a reachable recovery grip. Treat `src/client/FullScreenLayer.luau` as a presentation layer, not a place for a primary action. Keep close/actions reachable with wrapped Russian text, larger text, and narrow/rotated screens. Convey selection/error with more than color; preserve meaning with reduced motion.

## Check

- From the actual HUD, exercise tap/click, move while touching, cancel and retry, and rotate or resize mid-interaction. No duplicate action, hidden footer, world click-through or unreachable dragged window.
- Add or run a targeted case in `system/verify/inventory_slot_presentation.mjs` for slot/drag/input regressions. Its GUI doubles do not prove physical touch targets, OS cutouts or gamepad focus. Give the lead the dimensions/input and observed result; hand native checks to QA if not run.

## References

[Roblox: mobile input](https://create.roblox.com/docs/input/mobile) · [ScreenGui safe insets](https://create.roblox.com/docs/reference/engine/classes/ScreenGui) · [Accessible UI](https://create.roblox.com/docs/production/publishing/accessibility) · [Device Simulator](https://create.roblox.com/docs/studio/device-simulator).
