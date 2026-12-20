---
name: studio-asset-handoff
description: "Trace FBX preparation, Rojo mappings or a Game1Bridge operation into Studio. Use when an asset, preview, timeline or synced instance differs from its authored source, or when changing a bridge contract."
---

# Studio and asset handoff

## Choose the boundary first

- **Asset preparation:** on a disposable staging copy, trace the source through the matching analyzer and preparer in `system/asset-manager/`. `model_publication.py` is staging-only: it can clear a scene. Compare source identity, rig/rest transforms, socket names, size and model revision with the prepared result as appropriate. Do not modify the artist's original, republish an asset or substitute a different rig to make a local preview pass.
- **Rojo projection:** inspect the exact instance path, class and source in `default.project.json`. A successful build establishes mapping, not which revision is loaded in the open place. Some properties cannot be live-synced. Verify the intended place and a fresh consumer before attributing a discrepancy to asset data.
- **Plugin command:** trace the matching Host request, plugin dispatch/module and returned result. The bridge has multiple handlers; `system/control-center/studio_bridge.py` illustrates the model-load path and its distinction between an unclaimed command and one claimed without a result. `system/studio-plugin/plugin.project.json` defines the bundle, separately from the game tree. Compare the command, expected project/asset and actual reply; inspect only task-relevant status, not credentials. A claimed request or timeout is not evidence that a write failed. Inspect resulting state before retrying; stop if it cannot be verified.

## Check and handoff

Choose a scoped fixture first: `system/verify/test_studio_bridge_localhost.py` exercises Timeline transport, and `system/verify/test_studio_plugin_bundle_audit_m136.py` checks missing/stale bundle content. Neither installs the plugin nor proves a Studio preview. If a target place, operation, revision or authorization is ambiguous, stop before a mutating action. Coordinate any sync, restart or installation with the lead; do not reconnect unrelated services, change permissions or publish to diagnose a preview. Return source and output IDs/revisions, last verified boundary and untested native action. Distinguish Edit preview, Studio Play and Published Runtime.

References: [Roblox FBX export settings](https://create.roblox.com/docs/art/modeling/export-requirements), [Rojo sync limitations](https://rojo.space/docs/v7/sync-details/), [Roblox Studio testing modes](https://create.roblox.com/docs/studio/testing-modes).
