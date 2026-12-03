# M738 · Gameplay atlas late readiness

Owner reports intermittent gameplay buttons showing state names after startup. On M737 `HudIcons.bindSprite` registers an IsLoaded observer and a shared 150 ms poll. After 8 s the poll removed the entry and displayed text. A silent late load therefore never recovered. The old diagnostic also suppressed timeout warnings when any other sprite had already rendered. No evidence that this is a publication or ID mismatch: current generated atlas is rbxassetid://128023808304158.

## Contract

- A single asynchronously preloaded typed ImageLabel for the shared valid atlas, independent of any mounted button. UI creation/boot do not yield. No per-button PreloadAsync, no retry storm. Native IsLoaded remains authoritative for individual sprite visibility; preload completion alone does not remove fallback.
- At 8 s show the existing exclusive text fallback and log the fetch state once, even in a mixed ready/unready set. Keep the pending entry, checking 150 ms before its deadline and 1 s after it. The shared timer stops when no entries remain. IsLoaded changes resolve immediately; silent changes resolve on the next check. Destroy/remount cleans up entries and existing connections.
- Missing/malformed registry and missing sprite remain permanent configuration fallbacks, not polling targets. Permanent native/CDN failure retains readable text and one shared 1 Hz check while unresolved views exist, with no explicit repeated fetch. No frame callbacks, remotes, alternative atlas, modified controls or server behavior.

## Verification

`test_m673_icon_bootstrap.py` executes the real renderer and existing press-feedback module through stock Lua with narrow syntax adaptation. Ten cases: ready, late signal, early silent load, timeout then signal, timeout then silent load, persistent failure and cleanup, mixed ready/unready, preload exception, missing registry, invalid registry. Shared preload dedup, destroyed view, remount and press behavior covered. Run existing M672/M680/M706 regressions, Luau preflight and verify.py. Native Studio/physical phone/Published DEV still NOT_RUN; actual CDN availability, render latency and CPU impact are not measured. Publish a fresh Runtime to validate real cold-cache/slow-network startup and respawn.
