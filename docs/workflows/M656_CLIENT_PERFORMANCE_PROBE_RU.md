# M656 · Client Performance Probe

**M656 · Client Performance Probe.** KBN-0035 P0: мобильный DEV regression (Galaxy A30, graphics 1 manual, первый 128-frame capture: 23.59 ms mean, 199.53 ms max; Game1Client и engine waits видны, GPU root cause не доказана). Общий `PerformanceProbe`: статические `Game1/…` MicroProfiler scopes в существующих синхронных callback, без нового scheduler. Studio / published debug ON; OFF возвращает исходные функции. `LD → Start capture / Stop capture` собирает ограниченные elapsed aggregates + heartbeat histogram и boundary scene counts даже без Runtime manifest; при наличии manifest сохраняет M624 LOD capture. Native overhead/Published verification NOT_RUN; никаких изменений LOD/физики/качества. См. `docs/workflows/M656_CLIENT_PERFORMANCE_PROBE_RU.md`.

## Использование

1. Options → Debug / TestPlace → Enable debug / test buttons; Save → Rojo Sync → если используем compiled Runtime, актуальный Runtime Build → Publish DEV → новый сервер.
2. На слабом телефоне фиксированное качество (Manual 1), та же позиция и камера. MicroProfiler ON, на ПК открыть IP телефона:1338; при необходимости запросить /512 (фактический объём зависит от engine buffer).
3. Для HTML достаточно MicroProfiler: метки Game1/… активны при debug ON даже без LD. После стабилизации сцены recapture → save. При скачке немедленно recapture → save.
4. Дополнительно LD → Start capture, закрыть панель, подождать несколько секунд после boundary inventory, поймать скачок. LD → Stop capture. Прислать скриншоты результатов или строки [game1][PERF][capture] и [game1][LOD][capture] из client Output / Developer Console. Если manifest отсутствует, общий capture работает; M624 world-specific capture unavailable.
5. Сравнить одинаковые сцены; зафиксировать телефон, качество, runtime/place version. Не менять Workspace / графику / LOD между захватами.

## Контракт

- PerformanceProbe.Wrap: off → identity; Studio или global published debug ON → static named marker, protected synchronous call (nil/multiple returns и errors сохранены), optional elapsed counters. Не охватывать yielding callbacks (PreloadAsync, InvokeServer, task.wait, Heartbeat:Wait); async operations measure synchronous preparation only. Markers use same callsites, no scheduler, RemoteEvent, persistent storage, per-frame report allocations or log. No added runtime feature toggles.
- Captures aggregate inclusive elapsed duration (not actual CPU or GPU; nested rows overlap). Max 64 scope aggregates; count, sum, maximum, >4 ms, >16 ms. Fixed heartbeat bins <=16.7/25/33.3/50/100/125/200/>200 ms; first interval excluded due boundary inventory. No unbounded frame samples. Existing LOD capture maintains its own M624 capped samples.
- Snapshot.Read only on manual start/stop outside capture: Workspace resident mesh parts, not-fully-transparent mesh parts, bones, animators, lights/shadows, particles, Fire/Smoke/Sparkles, CastShadow, optional Stats (render frame times in seconds if accessible), memory and viewport. These are not actual visible geometry, draw calls, GPU work, or temporal peaks. Inventory may cause a one-time hitch. No scene mutation. Runtime manifest / aggregate MNPC and placement states supplied by existing streamer.
- Scope categories: LOD heartbeat, MNPC, prepare, commit, work, moving houses, distance visuals; BoneFire/BoneOrb scan+animate, sway scan+render, windmill, flora, sockets/fireplace; character movement/camera, face/upper-body/actor attacks, track creation, typed asset preparation, overhead/status/bow. No server-side profiling in this patch.
- Existing M655 Access.ClientAllowed gates LD; local markers follow global option without waiting for replicated auth (read-only). OFF leaves only one cheap inactive Frame call on existing LOD heartbeat. Studio remains instrumented by design. No claim of measured native overhead.

## Acceptance

- Verify all scopes balance on early return/error, OFF returns callback identity, capture reset, bounded storage, nil/multiple return preservation.
- Studio/DEV physical phone: compare idle and spike HTML; ensure Game1/ labels available, LD works both manifest variants, no behavior regression; compare debug OFF/ON overhead; native NOT_RUN. GPU root cause remains open, and all further optimizations require evidence.

## M659 · socket local broadphase

Сохранены World.HouseSockets / World.FireplaceHUD, добавлен вложенный World.SocketSpatialQuery. LD boundary counts: registered groups/sockets/prompts и локальные groups/candidates обоих consumers; delta: queries, emptyQueries, checkedEnvelopes, candidates, reindexes, bucketChanges, activations/deactivations. OFF не запускает реестр; диагностика не сканирует мир дополнительно. Counts broadphase, не число доступных действий. Native performance NOT_RUN. `docs/workflows/M659_M660_SPATIAL_RUNTIME_SPEC_RU.md`.

## M660 · актуальный контракт

**M660 · LOD Runtime Optimization — CODE_COMPLETE, native acceptance NOT_RUN.** Location/Studio/tagged distance LOD uses CharacterSpatialRoot (custom root or HRP), no camera. Options → Static World LOD: `intervalMs` 500 (50–5000), `movementStuds` 2 (0–100, zero still skips exactly stationary). Gate accumulates 3D movement from last accepted sample. Initial/root swap/replicated warp and large discontinuity force observation. Static BVH 16-stud conservative envelope; cached threshold proof; dirty readiness/retry/cold sets and pending budget independent of gate. One shared path trie, cached house proxies, CFrame/appearance/door-motion events and bounded settling; no idle resident sweep. Queue ages by elapsed seconds (2 s), distance validity at accepted observation origin. MNPC and native Roblox streaming/render unchanged. See `docs/workflows/M659_M660_SPATIAL_RUNTIME_SPEC_RU.md`.
