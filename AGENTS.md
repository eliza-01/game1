# Engineering rules — all game1 code

**M758 · Studio history side effects (offline; native Studio NOT_RUN).** Water Tuner retains its draft on Undo/Redo, stops transient preview and requires existing Refresh geometry before Save/Delete; preview never hides saved top-face visuals. Fire Tuner no longer writes authored alignment in Heartbeat; use existing Align after rotating the owner. No selective Undo exemption, no Recovery, no toolbar additions or Runtime changes. Global Undo still applies to saved plugin edits. See `docs/workflows/M758_STUDIO_HISTORY_RU.md`.

**M757 revised · Workspace.system / Location taxonomy (offline; native Studio NOT_RUN).** Based directly on M755a.1; M756 recovery not installed or required. Five system folders migrate by Edit Command Bar using shared `WorkspaceSystemFolders.Migrate(workspace)`, with conflict preflight and original Instance identity preserved. No new toolbar button or Undo changes. Flora: water, grass; Structure: defence. See `docs/workflows/M757_WORKSPACE_SYSTEM_RU.md`.

**M755a.1 · Extra Range preview hotfix (offline; native Studio NOT_RUN).** Editor-only two-sided, always-on-top yellow/red volumes (transparency 0.75); independently valid draft boundaries remain visible during invalid water pair editing, with inline validation. Apply remains strict, saved values and Runtime unchanged.

**M755a · Extra Range / static landmarks (offline; native Studio/DEV NOT_RUN).** Independent saved Hide/Off for standalone static Parts and Light/Fire, water FULL → flat authored surface → Hide, yellow/red preview (editor-only), explicit small opt-in Persistent landmark Model with restore; existing visual/effect/water owners and schedulers, no global radius increase. Runtime XML preserves attributes/tags/model streaming mode, Preflight counts and fails on managed conflicts. M754 appearance remains unchanged; independent Material/Color flags and compiled registered Extra FULL/LOD1/LOD2 remain open in M755b. See `docs/workflows/M755A_EXTRA_LANDMARK_RANGE_RU.md`.

**M754 · Placement Appearance Override / Extra (offline; native Studio/DEV NOT_RUN).** Registered Location placement root owns explicit `Game1AppearanceOverride=true`; folder names are organization only. Studio Set Extra / Restore Standard (Edit, selection or folder, Undo), read-only Scan / Extra groups with per-mesh evidence, both Studio Sync paths preserve authored Material/Color/TextureContent/MaterialVariant/SurfaceAppearance; same-name bijective detached geometry migration, ambiguous mapping and different-type Replace fail closed. Semantic surface, physics, ID and normal catalog behavior remain independent. Authoring Play preserves appearance, Studio LOD Preview keeps Extra FULL; selected streaming Runtime compilation rejects Extra (including saved XML after Scan) until M755. No new frame loops or publication. See `docs/workflows/M754_PLACEMENT_APPEARANCE_RU.md`. M755 remains open.

**M753 · Water Tuner / arbitrary Top-face orientation (offline; native Studio/DEV NOT_RUN).** Rectangular Parts may be horizontal, inclined, vertical or inverted. Shared orthonormal surface-plane UV coordinates preserve horizontal world-XZ behavior and coplanar phase/ripples; noncoplanar faces share the profile/clock, not transient rings. Flow zero projects world +Z into the plane (near parallel to the normal: projected world down). No geometry, profile schema, texture cache, extra schedulers or fire changes. See `docs/workflows/M742_WATER_NATIVE_SURFACE_RU.md`.

**M752 · Fire Tuner on Part / MeshPart (offline; native Studio/DEV NOT_RUN).** Block Fire uses the selected Bone or BasePart for explicit create, edit, presets, align and remove. Same texture/profile/Undo; Part origin is its center with editable world offsets. Canonical tagged Part emitter uses the existing dirty/moving world-up controller and LOD, no new frame loop. Runtime XML preserves and validates Part fire; managed rig swap carries the tagged Attachment by exact physical path, no unrelated effects migrated. Firefly, native legacy Fire, gameplay heat and audio unchanged. See `docs/workflows/M713_BLOCK_FIRE_RU.md`.

**M751 · Linear spatial audio (offline; native Studio NOT_RUN).** Native `Enum.RollOffMode.Linear`, minimum distance 0, per-variant maximum distance (new default 100 studs) and neutral new volume 1. Existing saved profiles preserved; set Volume 1 / Distance 100 in Playback and Save settings for older sounds if desired. No extra attenuation loop, no listener relocation, no audio republishing or AI changes. See `docs/workflows/M748_SOUND_TIMELINES_RU.md`.

**M750 · Sound authoring workflow (offline; Roblox live NOT_RUN).** Event labels/filter default, latest compatible sound group and clip auto-selection, browser-visible publication polling (one request per 5s, backoff on errors, no Create retries), Unique identity verification against registered slug and exact numbered source-folder alias, optional name for event-only Unique files, Reassign with stable row/content/creator publication identity. Bound variants/groups require explicit removal/reassignment before moving. No runtime or schema changes. See `docs/workflows/M747_SOUND_REGISTRY_RU.md`.

**M749 · Sounds authoring UX / WAV import (offline; Roblox upload NOT_RUN).** Responsive register/library workspace, infer event from a whole filename token (canonical suffix takes precedence), primary event auto-included, optional tags collapsed, local validation and feedback at Register. Local registration independent of Open Cloud. RIFF mono/stereo PCM 8/16/24/32 and IEEE float 32/64 normalize to mono PCM16 at source 8–48 kHz; existing compliant WAV bytes unchanged, malformed/unsupported input rejected with reason. No runtime, timeline schema or publication changes. M748 test reads UTF-8 explicitly. See `docs/workflows/M747_SOUND_REGISTRY_RU.md`.

**M748 · Sound Timeline & Runtime (offline; native Studio/DEV NOT_RUN).** Sounds → Monsters: independent multi-marker timelines, existing Studio pose sampler with audio transport, read-only combat Hit, group or fixed variant, discrete gameplay cues. Approved creator-scoped Audio IDs only; animation revision changes invalidate old cues until reviewed. Client samples actual animation phase and existing lower-track source, bounded 32 nearby FULL actors / 24 local voices, no per-step remotes; optional discrete gameplay remote only when configured. Empty catalog creates no sound scheduler. AI, combat and rig ownership unchanged. See `docs/workflows/M748_SOUND_TIMELINES_RU.md`.

**M747 · Sound Registry & Publication (offline; Roblox upload / Studio NOT_RUN).** Sounds → Common Library / Monsters (registered animation bindings only). Immutable PCM WAV blobs by SHA256, canonical logical names `<name>_<event>_<variant>.wav` / `<monster>_<name>_<event>_<variant>.wav`, stable variant IDs, event tags and playback profiles. Creator-scoped Audio publication journal retains operation ID; uncertain create never retries automatically. Local preview and explicit status refresh; M748 owns sound timelines and Runtime. See `docs/workflows/M747_SOUND_REGISTRY_RU.md`.

**M746 · Published monster skeleton (Guardian native A/B confirms cause; patched runtime NOT_RUN).** Native clips fail after the unconditional synthetic RootBone reparent (A original lies, B bridged stands). Spawn, FULL reacquire, Studio hitbox/LOD capture and Native Layers preserve the authored hierarchy by default. Only Gremlin model `87741870449847` keeps its validated old adapter pending native migration; no other species or new publication inherits it. M745 is rolled back; death physics, timings, combat and NPC behavior unchanged. Recapture Guardian FULL hitboxes after installing; old topology signatures must be rejected. FULL LOD fingerprint changes for authored monster rigs. See `docs/workflows/M746_MONSTER_AUTHORED_RIG_RU.md`.

**M744 · Monster Mesh Appearance (offline; native Studio/DEV NOT_RUN).** Per-FBX-mesh Material + Color / Material + Color + Atlas / imported appearance in Monsters, same palette and StudioTextureAppearance binder as buildings. FBX inspection before registration, validated name-keyed SQLite overrides, no geometry publication for appearance-only changes. Sync applies to staging rig, existing template stays untouched on appearance failure. Runtime clones template; MNPC LOD FULL identity includes overrides and stale capture is rejected. Existing textures/IDs retained; NPC unchanged. See `docs/workflows/M744_MONSTER_MESH_APPEARANCE_RU.md`.

**M743 · Water Tuner / mixed elevations + shared Water/Fire color palette (offline; native Studio/DEV NOT_RUN).** Horizontal block Parts at different top Y may share a saved group; no automatic geometry changes. World texture phase remains shared; dynamic ripples carry their spawn elevation and project only onto matching levels (0.005 stud tolerance). Overlap warning is coplanar only. One editor-only color picker module (12 hues, saturation/value grid, HEX/RGB, Apply/Cancel, stale-target guard) is packaged by Game1Bridge and the standalone Fire Tuner installer; water texture rebuild only on confirmed color change. Water profiles, fire presets and runtime rendering otherwise unchanged. See `docs/workflows/M743_TUNER_PALETTE_RU.md`.

**M742 · Water Tuner / native full-face tiling, Preview 03 second layer, replace existing surface (offline tests; Studio/DEV NOT_RUN).** M741 finite tiled ImageLabel removed from base rendering; two shared native Texture layers with yaw compensation and common active-group clock, original Preview 03 directional spectrum/palette and moving ripple pattern, symmetric downstream arcs and full circles, optional existing dynamic pool. New/Add accepts decorated Parts and members of other groups; draft suppression restores on discard, Save replaces top-face visuals and transfers membership with Undo; other faces/objects preserved. Runtime rejects temporary native pattern. Native offset/rotation rasterization and seams require Studio acceptance. See `docs/workflows/M742_WATER_NATIVE_SURFACE_RU.md`.

**M741 · Water Tuner / named group workflow + arbitrary yaw (renderer and replacement superseded by M742; offline Lua/widget doubles; Studio/DEV NOT_RUN).** Saved water list → New water from selection → live draft → Save; open any saved group, incrementally add/remove selected Parts, discard, select all, confirm delete. Previously saved groups stay visible while editing the next group; unchanged renderers and procedural textures are reused. M740 v1 local direction is decoded to v2 world XZ direction using the original Part yaw. Horizontal coplanar block Parts may have different Y rotations and sizes; one clipped SurfaceGui per Part projects the same world-phase tiled base and shared group ripple pool. Real overlaps warn, not block; coplanar depth fighting and raster seams require Studio acceptance. Shared direction is world-space, not a curved flow field. No additional frame loops/remotes/physics/assets; far faces stop animation updates. See `docs/workflows/M741_WATER_GROUPS_RU.md`.

**M740 · Water Tuner / grouped water surfaces (authoring and orientation superseded by M741; offline Lua engine doubles and Runtime XML; Studio/DEV NOT_RUN).** Game1Bridge → Water Tuner: Preview 03 directional base, stochastic symmetric downstream arcs and full rings, shared world-projected phase and ripple pool across coplanar equally oriented block Parts, editable profiles and local presets, explicit Apply/Remove with Undo. Saved tags/attributes only; non-archivable preview, client procedural EditableImage cache, bounded distance-aware group animation. Runtime compiler preserves authored surfaces and rejects temporary preview objects. Published DEV needs Mesh/Image APIs enabled; allocation failure retains flat water. Swimming/fishing, terrain geometry and unrelated LOD unchanged. See `docs/workflows/M740_WATER_TUNER_RU.md`.


**M739 · Gameplay icon library / assignments (offline API, Chromium component and Lua engine doubles; Studio/DEV NOT_RUN).** Interface → Icons / Gameplay: 26 stable HUD consumers, visual selection, search, draft/save/discard/default reset, multi-atlas RGBA PNG import with grid slicing and empty-cell exclusion, canonical versioned filenames and explicit shared Atlas Registry publication. Existing gameplay atlas/ID preserved; default and overrides generated in HudIconArt, one preload per used Image and existing shared M738 readiness timer. Assigned atlas sources and published IDs validated at Runtime preflight; unused extra atlases not exported. Monsters/Buffs/Studio debug unchanged. See `docs/workflows/M739_GAMEPLAY_ICON_LIBRARY_RU.md`.

**M738 · Gameplay atlas late readiness (offline Lua engine doubles; Studio/DEV NOT_RUN).** `HudIcons` fallback at 8 s no longer discards unresolved sprites: shared readiness timer continues at 1 Hz after timeout, removes fallback on actual `IsLoaded` even without notification, drains on readiness/destruction. One non-blocking typed ImageLabel preload per client session on first unresolved atlas sprite; no duplicate requests from buttons, no frame callbacks or remotes. Invalid registry/rect remains fail-closed; permanent CDN failure retains text and shared low-rate checks while unresolved views exist. Existing atlas ID, art, interaction and QA status contract unchanged. See `docs/workflows/M738_GAMEPLAY_ATLAS_READINESS_RU.md`.

**M737 · Bow contact authority (offline Lua engine doubles; Studio/DEV NOT_RUN).** World LOS excludes entire encountered actor models (including HumanoidRootPart, corpses, invulnerable/LOD rigs), with the existing bounded 12-ray filter budget, fail-closed on exhaustion. Actor embedding requires a confirmed accepted DamageService hit; rejected contacts cannot attach, even through stale client references. Full authored body bounds replace the projectile-only 0.90 shrink; head ellipsoid and nearest-contact ordering retained. Accepted zero damage displays 0 through the existing feedback channel (bow only); Miss/Far comes from the shot record, with a far-only remaining-segment query if no near actor or wall. Ordinary successful shots keep one hitbox query. M735 Release/prediction, melee, stats, world collision and surface refinement unchanged. No new frame loops, remotes or physics; actual timing and Studio/DEV acceptance pending. See `docs/workflows/M737_BOW_CONTACT_AUTHORITY_RU.md`.

**M736 · Ranged monster attack timing hotfix (offline Lua fixture; Studio/DEV NOT_RUN).** Owner M735 log: 6/6 bow releases on_time, 0 ms server release delay; repeated MonsterAttackExecutor:58 nil ResolveRuntime. Ranged recovery refit now uses the existing ActorAttackTiming.Resolve with the same native-length provider as initial resolution, preserving authored Hit timing, NPC proxy fallback and the original cycle budget; if refit cannot resolve, retain the original valid timing/percent and do not reserve a fictitious recovery window. Melee, bow, aggro, navigation and optimization scope unchanged. No new loops/remotes. Place-owned Script:8 CreateToolbar, Cloud/asset warnings are separate; no Place changes.

**M735 · Bow Release synchronization (offline Lua engine doubles; Studio/DEV NOT_RUN).** Удалён клиентский lead 100 мс M314/M315/M317. Авторский Release из общей шкалы атаки — один post-pose callback в существующем PlayerPosePipeline, текущий луч камеры и socket лука. Сервер не выполняет Hitscan до собственного Release; ранний пакет ≤200 мс удерживает только validated aim/nock offset, grace 350 мс, без подстановки начального прицела. Shooter создаёт одну косметическую стрелу и подтверждает/корректирует её через BowShotVisual по shooterUserId + clientAttackId; остальные клиенты получают обычный авторитетный полёт. Неподтверждённая стрела не закрепляется и исчезает при reject/timeout (1 с). Авторитет урона/Headshot, range/LOS, bone contact и melee сохранены. Два локальных косметических Raycast на выстрел, без новых remotes/кадровых подписок. Нативный Animator остаётся не обязательным условием игрового тайминга; extreme frame stalls и RTT требуют Studio/DEV. Этап оптимизации не открывается заново; см. M735_BOW_RELEASE_RU.md.

## Действующий приоритет · 02.12.2026 · после M730

**Решение владельца: этап активной оптимизации закрыт.** Кодовая база M730; M730a — только документация и Kanban. Единственная оставшаяся обязательная работа перед развитием мира — минимальная функциональная приёмка свежего опубликованного DEV Runtime на физическом телефоне ([KBN-0041](docs/kanban/specs/KBN-0041.md)). После неё — разработка мира и контента по [KBN-0031](docs/kanban/specs/KBN-0031.md). Не начинать новый performance-спринт, расширенную матрицу, A/B или нагрузочные замеры; исправлять только конкретные блокирующие дефекты. Закрытие этапа не означает DONE всех карточек или доказанный прирост FPS.

KBN-0035–0039, KBN-0003 и KBN-0010: ON_HOLD; исходные задачи, зависимости и фактические результаты сохранены. **Native Animation LOD / согласование процедурной позы с Animator.EvaluationThrottled — [KBN-0040](docs/kanban/specs/KBN-0040.md), ON_HOLD бессрочно**, без реализации и срока. Полная выгрузка чужих скелетов, собственная репликация, реальные LOD1-меши/анимации, тени и универсализация механик моделей также не входят в текущую работу. Возврат к оптимизации только отдельным решением владельца или подтверждённым блокирующим дефектом. [Итог M730a и минимальная приёмка](docs/workflows/M730A_OPTIMIZATION_CLOSEOUT_RU.md).

**M734 · Monster Spawns list navigation (offline picker event fixture verified; Studio NOT_RUN).** Live case-insensitive substring search by displayed name (ASCII case folding); Name and numeric Level (min) ascending/descending for grouped species, saved zones use their actual level. Shared controls also cover legacy identity selection; session-local filter/sort survives navigation. Only existing row visibility/LayoutOrder changes on input; catalog, IDs, draft, marker, Database and Runtime contracts unchanged.

**M733 · Database column preferences / internal spawn map key (offline browser fixture and schema verified; Studio NOT_RUN).** Main data tables reuse a single view-only column controller: drag grips, Alt+arrow, numeric/text/boolean sorting, independent local preferences including existing Monsters preferences. Cell/row nodes retain their editing handlers, stable IDs and original saved array order; cumulative Levels XP uses level-owned cells. Spawn Zones displays Place only; Studio no longer exposes Map Key, new records default to `main` and existing map keys remain intact. Action columns stay fixed; Character forms, History and Logs are not column tables. KBN-0041 and deferred optimization statuses unchanged.

**M732 · Monster Spawns — live placement / species-owned aggro (offline verified; Studio/DEV NOT_RUN).** Placement has independent gesture ownership: live draft edits, cancel via Esc or button, commit position on viewport click and save only on Apply. Turquoise spawn ring and amber Home Leash ring (absent in Death Chase), editor-only adornments. Zone aggro radius removed from Studio, Database, manifest and generated registry; startup migration backs up existing manifest, preserves all other values; runtime reads current monster balance/model behavior and acquires targets from monster root. Aggressive and pursuit zone settings unchanged. KBN-0041 and deferred optimization statuses unchanged.

**M731 · Monster Spawns — compact level labels (Studio authoring; native NOT_RUN).** Species buttons display actual distinct Database levels in ascending order (`Gremlin Lvl 1/2/4`), not the number of level rows. Same label in legacy zone identity selection; individual level/type/readiness selection, balance IDs, saved zones and Runtime remain unchanged. KBN-0041 mobile acceptance and all deferred optimization statuses unchanged.

**M730 · Remote Character Presentation LOD (offline; native NOT_RUN).** LOD Manager → Characters stores one validated faceFull/faceMedium/faceFar/hide/hysteresis profile (15/35/60/200/10 studs). Existing Studio preview and Runtime manifest transport; no new bridge or server loop. Remote custom players only: nearest camera/body, weapon reach on both sides pins visibility, missing root/camera fails open. 4 Hz observation in LocationWorldStreamer; FULL geometry with reduced procedural face cadence, HIDDEN beyond hysteresis hides existing parts and embedded effects locally, retires observer attack/aim and face display copies, restores from current server phase and streamed geometry. ActorPresentationMask/ActorLocalVisibility replace MNPC-specific names and are shared; native Animator, replicated skeleton, physics, collision, gameplay and replication remain engine/server-owned. No player LOD1 assets, no Blender, no claim of native Animator/network/RAM savings. See docs/workflows/M730_REMOTE_CHARACTER_LOD_RU.md; KBN-0037.

**M729 · Runtime Performance (offline; native NOT_RUN).** Idle invisible Monster shells may suspend grounded physics and cancel idle wander workers beyond the authored hide+hysteresis+12 and aggro envelope; M728 wakes before visibility, on combat/demand or disabling policy. NPCs retain existing stationary policy. One shared client SpatialEnvelopeGrid for MNPC LOD, overhead and autoaim candidates; moving roots refresh on query, exact consumer rules unchanged. Facial expression full/15/5/0 Hz at 15/35/60 studs; head follow stays frame-rate. Detached LOD prototypes: idle cap 24, TTL 90 s, maintenance every 5 s; active keys pinned. ActorFacingTracker disconnects when idle, skips exact duplicate goal writes. Existing radius-scoped combat FX retained. No new server loops/remotes/assets, no Blender or LOD animation changes. See docs/workflows/M729_RUNTIME_PERFORMANCE_RU.md; KBN-0036/0037/0038/0039.

**M728 · Spatial AI & World Effects (offline; native NOT_RUN).** Adaptive AI включён по умолчанию и в текущем options.json; дальний idle использует пространственное пробуждение в существующем ActorAIScheduler, контроль 2 с, активный бой сохраняет cadence. MNPC demand учитывает FULL и реальную дальность оружия. Windmill 350 studs / 30 Hz, только активные роторы и переходы двери. Landscape Sway / Firefly используют событийную регистрацию и локальный SpatialEnvelopeGrid, сохраняют LOD и лимиты. См. docs/workflows/M728_SPATIAL_AI_WORLD_EFFECTS_RU.md; KBN-0036/0037/0038.

**M727 · Database Spawn Zone Show (offline; native NOT_RUN).** Database → Main → Spawn Zones: per-row Show uses the existing actor-spawn Select bridge, validates exact Place/map/SpawnId and one owned registered monster marker in Studio Edit; selects the existing model and focuses the camera with zone-radius-aware distance. Missing/duplicate markers require Restore markers; no creation, manifest/registry write, balance save, runtime changes or new loop. Unsaved Database edits are preserved; NPC selection keeps the existing behavior. KBN-0033.

**M726 · Database Spawn Zone Delete (offline; native NOT_RUN).** Database → Main → Spawn Zones: per-row Delete with confirmation, revision guard, exact Place/map/SpawnId and owned registered marker required; no mutation if Studio is unavailable, running Play, wrong Place or marker missing. Existing spawn bridge stages marker detachment, commits manifest + generated registry under the spawn lock only after a validated result, restores markers on rejected commit. Lost acknowledgement reconciles from the authoritative catalog; if unavailable, conservatively restores and instructs Refresh Database / restore markers. Not distributed ACID across process crashes or lost connectivity; save Place after successful deletion, Rojo connected before Play. Existing Studio authoring and NPC paths unchanged; no runtime loop or remote. KBN-0033.

**M725 · Database monster visuals / stub.** Database → Main → Monsters: Model is a row-ID → monster slug assignment, with a unique English-name match when unassigned; Stub model is a separate namespaced monster/NPC reference (initially monster:gremlin). Gremlin → monster_011; absent/unready direct model uses only the configured ready stub. Existing zones retain balanceId/placement, type, stats and rewards. Legacy slug zones use the first explicit row; GP test keeps its own Gremlin proxy. No new runtime scheduler. `MonsterVisualResolver` selects assets, `MnpcVisualIdentity` separates visual kind/slug from gameplay kind, shared Catalog resolves compatible clips, existing MNPC lease owns rig/equipment/LOD/hitboxes. NPC visual proxy stays a Monster, reuses NPC equipment, alignment and shared actual-clip-length midpoint fallback where no authored timeline exists. New native attack tracks owned only by FULL proxy binding. Studio list shows READY/STUB/PENDING; Versioned registry view search/sort are non-mutating. One-time SQLite migration M725 raises existing attack radius <9 to 10, preserves 9 and higher; all current Database monster rows already ≥10. No recurring clamp; defaults and future registrations unchanged. Offline checks only; Studio/DEV model sync, asset permissions, rig/hitbox/animation/weapon and respawn/LOD acceptance NOT_RUN. Restart Host Agent, reinstall game1 plugin, sync Rojo, restart Studio. See KBN-0033.

**M706 · DEV QA access / gameplay atlas readiness.** Owner requested QA for all admitted DEV players: remove separate tester UserId allowlist, reuse existing PublishedDebugAccess global switch. Retain capture bounds, save budget, DataStore isolation. Fresh dump records Gameplay Image 128023808304158, Reviewing (historical status, not live verification). Interface / Icons Refresh reads existing Image moderation via Open Cloud without upload; Runtime preflight requires valid compiled HUD atlas ID and reports it; QA boundaries export client fetch/render status. Approved is not proof of DEV experience permission. Owner must verify Creator Dashboard permission and published client render. No combat/Jump changes.

**M705 · Published Runtime acceptance (offline; native/cloud NOT_RUN).** M704 owner log: 13 Bow starts, zero handoff/sampler (M703 4/23); specific ground Idle/Walk test PASS, full matrix open. Existing LD → QA runs eight manual scenarios on published DEV (idle/route/sword/bow/MNPC/observer/density/recovery), reuses PerformanceProbe/LOD snapshots, scoped client/server log buffers and native/sampler acquisition/proxy counts. Published debug (M706 removes the separate tester allowlist), 120 s capture, capped payload, idempotent case save to separate diagnostic DataStore; PC read-only Open Cloud ZIP exporter. Studio never writes Cloud. No gameplay, Jump, LOD, animation ID or authoring changes. Real phone, two-client, comparable profiling and legacy-removal gate remain open. See `docs/workflows/M705_PUBLISHED_RUNTIME_ACCEPTANCE_RU.md`.

**M704 · Paired Crossfade Weight Ownership (offline implementation; Studio acceptance pending).** M703 owner log: 23 Bow native starts, four ground handoffs (three `pair_weight`, one `total_weight=1.425926`); IDs and durations accepted. Independent engine fades on reused tracks start from unequal current weights. `NativePlayerLocomotionBlend` owns one normalized vector of submitted scalar weights across at most three pairs; cache admission cancels residual fades with identical absolute weight commands; interruption starts from last submitted vector, 150 ms unchanged, per-frame scalar commands only while transitioning in the existing PreAnimation pipeline. Native Animator still mixes bones; existing strict gates, phase/speed, M700 Aim, attack timing, observer read-only and Jump fallback retained. No new asset/Animator/scheduler. Native repeated Bow idle/walk/run/reverse acceptance and multiplayer/profiling open.

**M703 · Native Animation Coverage (diagnostic-only; Studio NOT_RUN).** M700 owner visual PASS, M701 common MNPC combat/crossfade PASS, M702 guard terminal pose PASS (owner). Jump mechanics and their existing fallback explicitly retained by owner; do not extend native Jump or remove its sampler. M703 logs Studio per-attack path (`[M703][animation-coverage]`: native / sampler / plan_skip / prepare_failed / handoff) and exact failed runtime predicate, base/Lower/attack IDs, actual/target weights, phase, speed and lengths at committed failure. No new scheduler, asset, track, pose writes, tolerance or timer changes. Existing three-consecutive-miss gate retained. Bow ground fallback root cause remains open; compare stationary, run/stop and backpedal Bow + 1hs on same rig. Remove only unused legacy after coverage and multiplayer/performance acceptance. See KBN-0037 and `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M702 · MNPC terminal pose replication.** M701 owner confirms pursuit and player crossfade; Guard02 death still resets. Server HELD 4.772/4.792, speed=0, playing=true; client playing=false, weights .944/.722/.167/0 and posed bones 37→0/75. Shared DeathAnimationPolicy.HoldTerminalPose exposed; MNPC publish DeathAnimationAssetId before Start. One client ActorDeathPoseController watches life state and only steps Dying/DeathIdle FULL actors, latches existing local replica near terminal, reasserts authoritative phase when stopped or drifted; late observer may load one owned death track on existing Animator, yields to arriving replicated track and destroys its own on release. No change to attack, root physics, corpse timing, clip IDs, or publication. Native Play/streaming/two-client acceptance pending. Separate M696 bow fallback seen in log remains open.

**M701 · Shared MNPC combat / death lock / player crossfade.** M700 owner visual PASS. NPC retaliation/home policy remains separate; normal one-shot attacks, pursuit, target geometry and navigation backend shared with monsters. Missing NPC Hit timeline uses midpoint of loaded source duration (existing timing rule); no guessed clip length. Shared death physics anchors root and disables collision/query before terminal-pose latch; guard death visual acceptance pending. Player native Idle/Walk/Run base and Lower pairs crossfade 0.15 s with independent speeds, bounded active pairs and weighted bridge correction; M700 pose pipeline unchanged. No new asset publication. Studio acceptance of NPC chase, guard death, rapid state transitions and replication pending. Unused former NPC navigation/target helper files have no live consumers; historical test compatibility retained.

**M700 · Player Pose Pipeline (M699 visual FAIL; M700 Studio NOT_RUN).** Свежий дамп 19:38:39. Устранена зависимость Aim от порядка двух кадровых callbacks: один `PlayerPosePipeline` для local/observer composition, Aim снимает свой delta перед Animator и применяется единожды после composer. `AimAngleState` сохраняет live response=26, но отдельный cosmetic exit yaw/pitch теперь непрерывно возвращается за общий 0.30 s (не задерживает бой); death/stun/respawn reset. Studio-only однократный bounded `[M700][pose-trace]` по Workspace attribute, 120 кадров; root / raw / corrected / final pose и actual/target track weights. Реальная причина рывка ещё не подтверждена; root/locomotion transitions и observer replication остаются на проверку. Никаких изменений Lower, Animator IDs, боевого таймера, MNPC, дополнительного sampler или публикации. См. `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md` и KBN-0037.

**M688 · Native Layers automatic authoring (M687p owner PASS).** 30.11.2026 Studio Output: published Human Male 1hs Attack 01 Upper `114221271663070`, Approved, PUBLISHED_PARITY_PASS, 105 phases × Run/Walk, corrected bridge ≤0.063°. Animations → Native Layers enables/pause one persistent Host Agent queue; Studio Edit reads live current manifests (no per-animation plugin rebuild or RBXM export). One source-scoped Upper per player Attack, one Lower per compatible actor Run/Walk target; exact sparse-content dedup within target rig + native cloud revalidation for each source/consumer, pilot journal adopted instead of re-upload. Source revision/partner/visual/policy fingerprint invalidates old acceptance; durable create journal refuses blind retry; verified registry `assets/manifests/native-animation-layers.json` stores source, derived ID, curves, consumers and evidence. 18 jobs/29 available pairs/5 missing in current catalog; female Hands malformed source remains blocked. MNPC lower mask now resolved in neutral pose before native trial; cloud Lower uses 630 samples, player Upper 105 per pair. Automatic work only in Studio Edit after explicit enable; no gameplay activation. Unpublished sources, unsupported Common authoring rig/shared locomotion or incompatible NPC equipment are explicit coverage blockers; in-place same-ID source replacement observed by worker requires fresh Studio session before Retry. M688 native/cloud batch NOT_RUN; Runtime cutover, idle/fades/aim and performance remain open. See `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M687p · Single-animation publication pilot (M686 draft PASS).** M687 archive/batch proposal withdrawn, do not install. Owner gate: automate exactly one `human_male__weapon__1hs__attack__01__upper` publication before full Animations integration. Studio Edit `Layer Pilot` uses the existing compiler and two registered Run/Walk pairs, serializes the validated KeyframeSequence using native SerializationService and sends it to the authenticated loopback Host Agent (no manual export or archive). Existing Open Cloud publisher, durable creator/source journal, no blind create retry. Direct `rbxassetid://` reload checks markers, priority, loop, duration and 105 pose pairs per locomotion slot. `PUBLISHED_PARITY_PASS` is the pilot gate, not Runtime migration. Native serialization/cloud acceptance NOT_RUN; no gameplay changes. Full automatic derivation/revision/dedup/registry workflow and live performance remain open. See `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M686 · Validated publication draft.** M685b owner log: 28/29 available PASS, 1 source topology BLOCKED, 5 missing locomotion, all 10 MNPC pairs direction PASS; 1hs attack 02 bridge ≤0.056° at 240 Hz, no fetch failures. Female hands normalized diagnostic clone native parity ≤0.0396° / 0.000002 stud at 35 phases, but canonical source 82219458610259 still needs repair/reimport. Explicit Studio Edit `Prepare Layers` reuses the exact validated sparse clips and offline curves, stages deduplicated Player upper and MNPC lower layers with provenance and consumer manifests in ServerStorage/__Game1NativeLayerPublicationDraft; normalized original is separate SourceRepairs, not an approved layer. No upload, original ID changes or Runtime mutation. Unexpected failures discard draft; known source repair and missing pairs are explicit. Native draft NOT_RUN, publication/registry/cutover/performance open. Export the folder to a local RBXM, then remove staging before saving/publishing Place. See `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M685b · Adaptive player bridge / face source diagnostic.** M685a owner log: 24 PASS / 4 bridge FAIL (~0.684° на 1hs attack 02 обоих полов, Run/Walk) / 1 topology BLOCKED / 5 missing locomotion; cache 31 requests / 27 hits / 58 copies / 0 failed IDs, все 10 MNPC pairs direction PASS. Player bridge curves now select first tested 60/120/240/480 Hz meeting independent 35-phase 0.1° error budget; preserve 0.5° combined and 0.005 stud guards. Female hands asset 82219458610259 exact catalog revision: isolated diagnostic clone reattaches exactly four detached active face leaves to face_head, retains transforms, timing and easing; compare original and normalized native poses at 35 phases and mixed pose parity, report per-control evidence. Strict compiler and source gate remain unchanged; diagnostic candidate is BLOCKED pending canonical source correction, no publishing or Runtime mutation. Native M685b NOT_RUN. См. `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M685a · Batch clip ownership.** M685 owner log: 8 PASS / 20 fetch BLOCKED / 1 topology BLOCKED / 5 missing locomotion. Повторные запросы тех же ID после уничтожения provider sequence возвращали пустые ключи; общий StudioTimelinePreview отдаёт только clone, batch cache получает каждый ID один раз, каждой паре выдаёт отдельную копию и очищает только собственные sequences. Failed ID не запрашивается повторно внутри batch; следующий запуск повторяет запрос. Строгий face hierarchy guard сохранён, ошибка компиляции сообщает detached roots (expected parent, keys, active, nonIdentity, children). Native catalog revalidation NOT_RUN; Runtime/publication unchanged.

**M685 · Catalog-wide Native Layer validation (M684e owner sample PASS).** Human Male bridge 0°, Gremlin 54/54 travel samples, world ≤0.040°; Gremlin curve 240 Hz meets separate 0.1° budget (120 Hz 0.242°). `Native Layers` in Studio Edit now checks all 17 registered attack bindings against Run/Walk across six rigs: 29 available pairs, 5 missing locomotion pairs, no invented fallback. NPC uses actual equipment compatibility and animation root alignment; separate source carrier for locomotion. CASE per pair, RESULT totals, availablePass, catalogPass, problems; missing pairs are explicit and do not count as pass. M685 native NOT_RUN; isolated pose validation only, no published derived assets, Runtime changes, migration approval or performance claim. См. `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M684e · Native MNPC travel / curve isolation.** M684d owner Output: 54 samples, local 0.028°, uncorrected 0.040° compares BEFORE AlignToMovement (не travel parity), corrected 1.966° FAIL. M684e сохраняет реальные ActorLowerBodyPose и порог 0.5° / 0.005 stud, отдельно измеряет travel effect, exact-reference alignment и ошибку baked curve. 35 независимых фаз, выбор минимальной проверенной частоты 60/120/240/480 Hz при бюджете 0.1°; max 1200 intervals. Нативная приёмка M684e, полная игровая эквивалентность и performance NOT_RUN; Runtime не меняется. См. `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M684d · Native MNPC lower overlay (M684c native local PASS ×2).** Лог владельца: Human Male и Gremlin 9/9 фаз, upper ≤0.028°, ноги world 0; raw bridge 95.79° / 43.46°, Human Male bridge correction 0°, позиция сохранена. Это не подтверждает полную игровую эквивалентность. Для MNPC сохраняем owner полнотелой атаки, компилируем Run только на нижние каналы из действующего ActorSkeletonMap и проверяем Action3 поверх Action2. Studio Edit сравнивает с текущим ActorLowerBodyPose (изолированный reference из снимков Run), 54 комбинации фаз/веса 0.5 и 1/направлений 0°, 90°, 180°, подавление combat RootBone translation, кривые ориентаций независимых корней нижних ветвей. M684d native NOT_RUN; публикация и Runtime cutover заблокированы, gameplay/Published/performance открыты. Кнопка Native Layers после обновления плагина; см. `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M684c · Native Layers (M684b local Human Male PASS; Gremlin BLOCKED).** Лог владельца: 9 фаз, upper 0.0396°, untouched 0.028°, legs world 0; bridge world 97.44° / 0.642 studs. Gremlin остановлен на активном `RootBone`. Studio trial передаёт компилятору проверенную live hierarchy вместо authored manifest-only, неизвестные узлы не разрешаются; ошибки включают полный pose path. Human Male: эксперимент authoring-only с кривой ориентации bridge в host-local space (60 Hz, максимум 1200 интервалов), независимая проверка 3×3 фаз вне сетки, коррекция только bridge rotation с сохранением позиции и ног. Local parity и bridge correction — разные проверки; M684c native NOT_RUN, travel yaw MNPC, gameplay и performance ещё открыты. Runtime, ID и публикации не меняются; batch без live topology по-прежнему не принимает неизвестный moving RootBone. Переустановить Game1Bridge и нажать Native Layers в Edit. См. `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M684b · Native Layers (Studio Edit; native NOT_RUN).** Диагностика M683 заменена кнопкой Native Layers в Game1Bridge. Изолированные Human Male/Gremlin, существующие assembly/template и Timeline fetch, этапы с ограничением ожидания облачных запросов, native Animator stepping, 3×3 фаз и итоговый RESULT; временные объекты удаляются. Старый Client Command Bar больше не используется. Local pass не разрешает миграцию: world parity, gameplay и performance открыты. Runtime и публикации не изменены. Требуется переустановка Studio Plugin; Rojo сохраняет сессию. См. `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M684a · FBX source carrier compatibility (Studio trial BLOCKED → retest).** Лог владельца M683: оба клипа получены, компилятор остановился на активных внешних FBX Pose `human_male_armature` / `metarig`. Общий compiler принимает только зарегистрированный source armature как внешний wrapper, сохраняет его путь с Weight=0/identity в производном кандидате, проверяет дочернюю topology и регистрирует active/nonidentity keys; неизвестные активные Pose и конфликт с live Bone/Motor6D по-прежнему запрещены. Batch берёт armature владельца исходного клипа, включая shared Guard, ключи кандидатов обновлены (`upper-v2`). Нативное смешивание ещё не измерено; публикация, Runtime cutover и удаление sampler заблокированы. См. `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M684 · Native Layers / подготовка миграции (offline; native gate NOT_RUN).** `native_layer_batch.py`: manifest-driven инвентаризация всех зарегистрированных attack bindings (17 / 16 исходных ID / 6 ригов), детерминированные source+target+mask+compiler ключи, batch staging через существующий M683 compiler в Studio Edit. Guard reuse учитывает целевой скелет; Female 2hs/dualswords отмечены как missing bindings. Не публикует и не меняет Runtime/registry. Нативный M683 результат отсутствует; cutover и удаление visual sampler заблокированы до проверки. См. `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M683 · Sparse Native Animation Layers / Validation (offline; native NOT_RUN).** Выбор владельца: частичные native AnimationTrack на одном Animator вместо визуальных sampler. Подготовлен изолированный Studio-only trial Human Male 1hs + Gremlin: mask по текущей authored hierarchy, clone KeyframeSequence с сохранением timings/markers и zero-weight ancestors, сравнение 3×3 фаз, локальная и world диагностика. Важные контракты M210 bridge rotation и M613 travel yaw требуют нативной эквивалентности. Runtime, registry, asset IDs, sampler и M654 life policy не менялись. M684 — миграция и удаление visual legacy только после gate. См. `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.

**M682 · Mobile action order + weapon badges (offline; native NOT_RUN).** Заменяет порядок M681: замок слева, дверь справа; фиксированные слоты сохраняются для одиночного действия. Четыре быстрых слота оружия используют `badge.dagger`, `badge.sword`, `badge.bigsword`, `badge.bow` из существующего атласа; индикатор выбранного оружия круглый. Размеры, input ownership, press feedback, Coins, desktop prompts, ID и данные атласа без изменений. Mechanics обновлён; только Host Agent при необходимости актуализации каталога, Rojo сохраняет сессию.

**M681 · Mobile action row + wallet icon (offline; native NOT_RUN).** По разметке владельца мобильные door/lock размещаются горизонтально над skill arc: дверь слева, замок справа, два зарезервированных слота сохраняют позицию одиночного действия. На коротких экранах избегаем weapon slots. Coins: 28 → 56 px по обеим осям; AmountBackground 32 px и шрифт 17 px сохранены, выравнивание по центру и ширина по тексту. Desktop prompts, fallback, press feedback, Atlas ID и механики без изменений. Только клиентский Luau; Control Center/Studio Plugin не перезапускаются.

**M680 · HUD icon cleanup + press feedback (offline; native NOT_RUN).** Спрайт и fallback взаимоисключающие: при наличии валидного ID текст скрыт с начала загрузки, один ограниченный 8-секундный readiness check страхует пропущенное событие IsLoaded, при таймауте только fallback (поздний IsLoaded восстанавливает спрайт). TextButton.TextTransparency и TextStrokeTransparency = 1 для иконок. Wallet: подложка только AmountBackground. HouseDoorActions показывает результат действия (open/close, unlock/lock), мобильный вертикальный стек над skill arc с неизменной нижней позицией; без общего фона и повторного overlay. На коротких экранах отступ от weapon slots/ограничение размера, без переноса в боковой dock. Общий HudPressFeedback: UIScale 0.90/1, 70/120 ms, только визуал, input ownership/удержание не изменены; cleanup при отпускании, cancel, потере фокуса, destroy. Debug-глифы, атлас/ID, gameplay/LOD не изменены. См. `docs/workflows/M680_HUD_ICON_CLEANUP_RU.md`.

**M679 · Gameplay atlas stable client data (offline; native NOT_RUN).** После M678 владелец видит текстовые fallback Attack/Jump/Coins/weapon slots. В дампе ID и 20 rect сохранены; отдельный shared registry не разрешается в live client либо был недоступен/невалиден. M679 объединяет скомпилированные данные атласа и существующие glyphs в уже используемом `HudIconArt` (один exporter, авторский template `assets/authoring/ui/hud_icon_glyphs.luau`, прежний AtlasRegistry/ID). Удалён standalone GameplayIconRegistry и observer репликации. Fallback остаётся до ImageLabel.IsLoaded; одна диагностика fetch status при задержке, без polling/Heartbeat/нового preloader. В DB дампа moderation_state=Reviewing — актуальный cloud status не проверен. Для миграции один `control-center.ps1 -restartagent -nobrowser`, свежий Play; Rojo/Docker/Studio Plugin без принудительного restart. См. `docs/workflows/M679_GAMEPLAY_ATLAS_CLIENT_DATA_RU.md`.

**M676 · Place Registry Collision Approval (offline; native NOT_RUN).** При допустимой приближённой коллизии Scan сохраняет возможность Sync. Общий Collision.Prepare строит detached Parts; до записи Studio возвращает предупреждение и одноразовый approval token, привязанный к Scan, фазе, ключам и геометрии. Warning toast показывает затронутые объекты и превышение XYZ; отклонение отменяет всю операцию без журнала/Undo, принятие повторно проверяет геометрию перед записью. Остальные ошибки остаются блокирующими; Instance Manager, Runtime и исходный Blueprint не изменены. Логику распознавания Transform Sync M675 не изменяли.

**M675 · Place Registry Transform Sync (offline; native NOT_RUN).** Для проверенного статического Location Asset с одним прямым visual MeshPart и отсутствующей/неактуальной Collision Blueprint v2 Scan предлагает отдельный Transform Sync при несовпадении визуального Size/позиции с capture anchor. Действие сохраняет MeshPart Size/CFrame, вычисляет pivot из исходного anchor с per-axis offset, меняет только WorldPivot/PivotOffset и пересоздаёт owned collision общим генератором. Model:GetScale не меняется. Групповой Sync исключает предложенные Transform Sync; отдельный Sync without pivot остаётся доступен. Сложная и внешняя геометрия не деформируется автоматически. Проверка Wedge исправляет world rotation и допускает только близкие к ортогональным оси с доказанной границей 0.02 studs; большой shear требует прежнего Instance Manager review. Scan показывает причину отказа. Scan token, журнал и Studio Undo используются как прежде. Runtime compiler сохраняет реальные MeshPart Size/CFrame и model pivot без новых полей манифеста. См. `docs/workflows/M675_PLACE_REGISTRY_TRANSFORM_SYNC_RU.md`.

**M673 · Gameplay atlas bootstrap hotfix (offline; native NOT_RUN).** M672 Studio: `HudIcons` blocked the entire client bootstrap on missing replicated `GameplayIconRegistry`; server created Character but camera never started. Atlas lookup/require is deferred to first sprite mount, no registry wait on the boot path. One temporary observer repairs mounted sprites after late replication; diagnostic text if unavailable, no duplicate atlas/old icon art. ID and generated registry untouched; verify checks source mapping, actual Rojo sourcemap and fresh Studio Play required. См. `docs/workflows/M673_GAMEPLAY_ATLAS_BOOTSTRAP_RU.md`.

**M656 · Client Performance Probe.** KBN-0035 P0: мобильный DEV regression (Galaxy A30, graphics 1 manual, первый 128-frame capture: 23.59 ms mean, 199.53 ms max; Game1Client и engine waits видны, GPU root cause не доказана). Общий `PerformanceProbe`: статические `Game1/…` MicroProfiler scopes в существующих синхронных callback, без нового scheduler. Studio / published debug ON; OFF возвращает исходные функции. `LD → Start capture / Stop capture` собирает ограниченные elapsed aggregates + heartbeat histogram и boundary scene counts даже без Runtime manifest; при наличии manifest сохраняет M624 LOD capture. Native overhead/Published verification NOT_RUN; никаких изменений LOD/физики/качества. См. `docs/workflows/M656_CLIENT_PERFORMANCE_PROBE_RU.md`.

**M655 · Global Published Debug.** `Options → Debug / TestPlace → Enable debug / test buttons`: одна глобальная галочка `debugUi.showPublishedControls`, независимо от Place ID, устройства, владельца и ранга. Все подключённые игроки опубликованного Place (включая compiled Runtime) при ON получают server-owned authorization; OFF не запускает опубликованные debug-сервисы и блокирует debug-вызовы. Studio и отдельные Studio-only инструменты GP/AG/Buffer сохраняют прежний контракт. Перед публичным релизом выключить debug: ON предоставляет тестовые полномочия всем игрокам. Миграция прежних PC/Mobile flags — OR, Place ID удаляется; default OFF для новой конфигурации. Нативная Published-приёмка открыта. Приоритет: диагностика регрессии GPU/CPU (владелец сообщил 25 → 125 ms GPU в покое), не снижение качества. Причина пока неизвестна. См. `docs/workflows/M655_GLOBAL_PUBLISHED_DEBUG_RU.md`.

**M654 · Animation Playback Reliability (KBN-0039-T07): CODE_COMPLETE, Published acceptance NOT_RUN.** Владелец M653: Character 11 components accepted / 125 boxes, 0 mesh reads, weapon-equipped → ready 8 ms; отдельное расследование 125/128 отложено по решению владельца до общей Runtime/Published приёмки. В Published при вставании после смерти наблюдается RestPose. M654: один существующий AnimationTrackCache/CharacterAnimationController, readiness Length > 0.01 перед Play, поздний Animator повторно обнаруживается на существующем PreAnimation, Death/Revive используют один терминальный latch, удержание до готовой locomotion с полной начальной весовой долей; prewarm не меняет playing track. Return-to-town curtain локально до следующего PreAnimation после Play или ограниченного fallback; старые RemoteEvent handoff привязаны к Model. Revive load timeout 8 s — явно degraded visual, не terminal success; Death сохраняет строгий terminal edge, при невозможности загрузить клип остаётся Dying и повторяет попытки. Нет изменения attack timeline, LOD, hitboxes, publish registry. Priority Animation Prewarm отложен до проверки. См. `docs/workflows/M654_ANIMATION_PLAYBACK_RELIABILITY_RU.md`.

**M653 · Character Hitbox Precompute (KBN-0039-T02/T03): CODE_COMPLETE, native capture open.** M652 Studio log: Gremlin, Guard, Warsmith accepted; 0 MNPC source reads in startup; Character 11 reads / ~5.6 s. M653: Characters → Combat hitboxes · Character components → Capture Character hitboxes · Studio. Detached canonical CharacterAssemblyBuilder + CharacterRigService placement, shared publication loader and authenticated Edit bridge; default assembly + one choice at a time (7 assemblies in current catalog), no Cartesian product. Same oracle per MeshPart, strict MeshId/scale/used-bone/head-plane signature; unpadded head union then single padding/min-axis, original body order, conservative broad radius. Capture compares composed bounds against whole oracle before import. Atomic scoped registry replacement preserves 4 MNPC rows and other archetypes. Runtime all-or-nothing component lookup before geometry; fallback retained for unsupported/mismatched variants. Real Character captures, native hitbox parity, latency/RAM and GP coverage NOT_RUN; no changes to damage, physics, animation, LOD. См. `docs/workflows/M653_CHARACTER_HITBOX_COMPONENTS_RU.md`.

**Scope:** These rules apply to every language and surface in this repository: Luau (server/client/shared), Python, JavaScript, SQL, PowerShell, Studio plugins, generated manifests and test/support tooling. They are not specific to Roblox Studio. This document is the in-repository source of truth for future changes. Treat these rules as review criteria, not an excuse for an unsafe wholesale rewrite.

## Historical project priority — Performance P0 (2026-11-28, M645; superseded by M730a)

**Актуальный статус · 28.11.2026 · M645 (после M644):** владелец подтвердил функциональную приёмку MNPC в обычной одиночной игре («да, всё работает»). Monster и NPC используют общий entity-first lifecycle; FULL / LOD1 / UNLOADED, красный статический dummy при отсутствии опубликованного LOD1, реальная выгрузка рига и восстановление боя приняты. M645 синхронизирует FULL-порог и гистерезис через `MnpcLodPolicy`, учитывает фактическую дальность оружия каждого игрока, сохраняет 5 s hold и gameplay pins; сервер держит риг, если он нужен хотя бы одному игроку. Options → MNPC LOD → Server rig demand (`mnpcDemand.enabled`, default OFF; включено при проверке). Настройки FULL 100 / Unload 200 / hysteresis 10 studs: выход FULL после 110, возврат до 90 при отсутствии боевых исключений. Никаких консольных команд для настройки.

**M646–M647 · Overhead UI Pool: функциональная приёмка владельцем подтверждена («все нормально»). T05 выполнена; полная ресурсная A05 и количественные замеры остаются NOT_RUN.** Общий `MnpcOverheadController`, FULL-ready реестр, отдельная policy, общий ленивый пул и rebind `HealthBarView`. 8 свободных GUI, TTL 5 с, не более 4 новых GUI за общий тик 0,1 с; активного hard cap нет. Старые два контроллера удалены. M647: late mesh bounds и защита от старых folder callbacks исправлены, профильные тесты актуализированы; Overhead функционально принят; после M648: Hitbox Precompute → Priority Animation Prewarm → Player Attack Sampler. Не возвращаться к MNPC без конкретного дефекта. Настоящие LOD1, строгая изоляция Animator двух клиентов, teleport/debug-range edge cases и количественный профиль остаются открытыми. A07 — NOT_RUN, A08 — PASS только для одиночного M645. Profiler/стресс-тесты, Incremental Studio Preview и Socket & Door до переработки взаимодействий отложены. См. `docs/workflows/M646_OVERHEAD_UI_POOL_RU.md` и `docs/workflows/M647_OVERHEAD_INTEGRATION_RU.md`.

**M648 · Character Creation Prewarm (KBN-0039-T05): CODE_COMPLETE.** Два реальных default preview имеют приоритет; дополнительные опубликованные компоненты прогреваются в фоне после bootstrap (до 24 уникальных публикаций, 20 с, один занятый слот). Один ограниченный серверный каталог типизированных MeshPart без скелетов и общий клиентский typed cache. Дополнительных сборок и блокировки экрана нет. Native Studio/DEV/Mobile и измерения NOT_RUN. Следующий этап после функциональной приёмки — Hitbox Precompute, затем Priority Animation Prewarm и Player Attack Sampler. См. `docs/workflows/M648_CHARACTER_ASSET_PREWARM_RU.md`.

**M649 · Hitbox Asset Contract & Geometry Lifetime (KBN-0039-T01): CODE_COMPLETE, миграция открыта.** Сессионные готовые bounds и версионированный server-only registry проверяются до EditableMesh; вершины и веса освобождаются после последнего расчёта. Studio-only capture фактического oracle и Control Center compiler v1, реестр пустой до настоящей миграции. SAT/headshot/AI/MNPC не изменены; native parity, coverage и performance NOT_RUN. Следующий этап M651 — authoring workflow, реальные записи и приёмка, затем удаление migration oracle после полного покрытия. M648 native acceptance отдельно открыта. См. `docs/workflows/M649_HITBOX_ASSET_CONTRACT_RU.md`.

**M650 · Near-first Asset Loading (KBN-0037-T03): CODE_COMPLETE, native acceptance open.** Владелец M649 подтвердил попадания, но снова наблюдал дальние объекты раньше ближнего забора. Сервер строит единый порядок шаблонов Location/House по минимальной дистанции до поверхности от enabled SpawnLocation; клиент сохраняет существующую очередь с кольцами 32 studs от персонажа и ждёт typed mesh/image fetch перед atomic commit. Общий `AssetMeshPreloader` перенесён из Character Creation (один кэш, 4 общих слота, 1 фоновый), все потребители мигрированы. 25 s deadline на staged bundle, 30 s grace для неизвестной/ожидаемой зависимости, 4 s после staging для отсутствующей заявки; активный ближний прогресс удерживает кольцо. Failure/timeout — диагностируемый native fallback, не подтверждённая готовность. Native replication/CDN/GPU и SurfaceAppearance packs не гарантируются. Без новых Heartbeat/remotes, изменения LOD-порогов, AI, коллизий или manifest. M651 — отложенный Hitbox Asset Pipeline; затем Priority Animation Prewarm, Player Attack Sampler. M648 native acceptance и M649 migration parity открыты. См. `docs/workflows/M650_NEAR_ASSET_LOADING_RU.md`.

**M651 · Hitbox Asset Pipeline (KBN-0039-T02): MNPC authoring CODE_COMPLETE, native migration open.** LOD Manager → MNPC → Capture all FULL hitboxes · Studio / отдельный Capture hitboxes. Существующий Edit bridge, отсоединённая сборка через MnpcEntityLifecycle, NPC equipment/animation root, Monster runtime bone root; общий свежий oracle и JSON roundtrip, без регистрации в бою, Workspace и Cloud writes. Контракт v2: отдельный asset key без размеров world AABB, canonical mesh-relative signature с реальным центром/up-axis RootCollider; session key прежний. Изменённые mesh/scale/pose/root center не совпадают. v1 captures требуют повторного захвата. Atomic merge, FULL fingerprint проверяется до/после, fallback не импортируется. Нативные модели не захвачены в контейнере; реестр пуст до действия владельца, coverage всех yaw/GP/rise и вариантов Character остаётся NOT_RUN. Runtime migration fallback сохраняется до подтверждённого покрытия; анимации, бой, физика и LOD не меняются. M652 — закрытие Character/фактического coverage и только затем удаление миграционного пути; Priority Animation Prewarm/Player Attack Sampler остаются в очереди. См. `docs/workflows/M651_HITBOX_ASSET_PIPELINE_RU.md`.

**M652 · Hitbox Cache Compatibility (KBN-0039-T02/T03): CODE_COMPLETE, native coverage open.** Свежий дамп `game1_diag_2026-11-28_17-27-55.zip` содержит 4 реальных v2 captures; лог Studio M651: 31 mesh read (14 guard, 5 gremlin, 1 warsmith, 11 Character), 3 asset mismatch, попадания/headshot/death подтверждены владельцем и логом. Один владелец compact session/asset definitions, session key не зависит от world AABB RootCollider; структура, MeshId, scale и bone mapping строго совпадают, frame tolerance 2 единицы v2 quantization (0.0002), root center меняет только консервативный broad radius. Неоднозначные/несовместимые записи отклоняются с причиной. Registry v2 и 4 записи не изменены. Native parity NOT_RUN; Runtime oracle сохранён, Character capture и полное coverage остаются следующей задачей, не удалять fallback до приёмки. См. `docs/workflows/M652_HITBOX_CACHE_COMPATIBILITY_RU.md`.

**Patch workflow (M677):** stop Studio Play before runtime edits; keep healthy Rojo running for ordinary source patches. After tests, `& .\sync.ps1` ensures the listener only for runtime changes; `-status` reports server health, `-restart` is explicit for a managed listener (e.g. manifest/tool version changes). Do not kill all Rojo processes. Static AM files are bind-mounted read-only; refresh the browser, not the services. `& .\control-center.ps1 -restartagent -nobrowser` only for host Python/startup-export changes; `-buildweb` for proxy/image changes. Full `control-center-stop.ps1` only for deliberate shutdown. Docs/Kanban changes do not require service restarts unless they affect startup-only data. Never restart during publication/capture. Do not require console commands for ordinary gameplay settings.

### Historical priority decisions M606a–M617

Historical decision before M730a (no longer an active gate): the owner made completion of KBN-0035 through KBN-0039 the highest project priority. Read `docs/README Read First!.md`, the Performance P0 sections of the current specification and architecture, and the [Kanban queue](docs/kanban/README.md) before changing code. Owner-approved exception M607: native equipment mounting (KBN-0037-T02) is first; then resume the remaining tasks in dependency order: profiler/baseline → spatial index → client → server → asset pipeline. All five cards are mandatory; the last card's P1 is only relative sequencing. Defer new mechanics and content expansion until all five cards meet their acceptance criteria; exceptions are blocking defects and work needed for acceptance. Keep prior cards and evidence intact.

Use small verified patches, shared infrastructure, measured before/after evidence, and explicit cleanup/budgets. Do not trade combat correctness, server authority, collision fidelity or visual correctness for unmeasured gains. CODE_COMPLETE is not DONE: record real Studio/DEV and physical mobile acceptance in Kanban; never turn static analysis into measured FPS/CPU claims. M605 is the pre-optimization baseline; M607 replaces rigid hair/weapon followers with native Bone RigidConstraint, no asset republish. M607 failed visual acceptance (jump equipment separation, NPC Idle sword offset). M608 failed visual acceptance too. M609 removes auxiliary Bones, restores pre-M607 authored socket frame and uses native joint on its animated parent, no follower. Owner confirmed M609 works in published Runtime and on a physical phone. KBN-0037-T02 implementation and owner functional acceptance are complete; the full regression matrix and quantitative CPU/Physics/frame-time comparison remain open under A02/T06. Current owner decision M613: defer new measurements and the full Profiler; refactor confirmed critical modules first (shared NPC/Monster sampler pool, then Spatial Index and critical consumers). M614: server combat uses shared NativePartSpatialIndex over existing queryable RootCollider parts; preserve exact narrow phase and no melee limit on headshot rays. Native query and performance acceptance remain open. M615: общий ActorAIScheduler для Monster/NPC с очередью deadlines; интервалы 0,1 с, Aggro 0,3 с и существующие боевые события сохранены. Experimental Navigation, Rescue Routes, BlockedWait и все таймеры не изменены. M616: локальный PlayerSpatialIndex (XZ, ячейка 32 studs, один ленивый снимок на пакет scheduler; порядок GetPlayers и точные policy сохранены). 1200 сравнений с полным обходом в Lua-модели; NPC остаются retaliation-only. M617: opt-in Adaptive AI LOD (Options → AI Performance): активные 0,1 с; агрессивный Idle сохраняет дедлайн Aggro 0,3 с, пассивный Idle и закреплённый NPC дома — контроль 0,3–2 с, событийное пробуждение до 0,1 с. Глубокий сон агрессивных отложен до гарантированного обнаружения входа в Aggro без потери реакции; навигация и боевые решения неизменны. Далее ComputeAsync budget (Legacy/NPC); Studio/DEV и замеры открыты. Keep measurement/acceptance tasks open. Capture M609 as the current baseline for subsequent changes; reproduce M605 separately for equipment A/B, without reverting the live DEV build.

## Domain boundaries and ownership

1. **One clear responsibility per module.** A service coordinates a use case, not rendering + persistence + networking + validation + simulation in a single implementation. Split by responsibility, not arbitrary line count. A module exposes a small named public interface; its internal data and helper functions remain private.
2. **Depend inward.** Shared contracts and deterministic algorithms must not depend on server implementations, client UI or tooling. Server owns authoritative simulation, combat validation, progression, persistence and spawning. Client owns presentation, local input and visual interpolation. Editor/plugin/Host Agent own authoring; they must not become gameplay dependencies.
3. **Reuse through contracts, not copies.** Common actor navigation, facing, collision, hit validation, animation choice and equipment attachment belong in deliberately shared modules. Character / Monster / NPC adapters specify different policies and lifecycles. Avoid `if name == 'warsmith'`-style special cases and don't reuse a monster store's vocabulary as a public NPC API.
4. **Separate policy, orchestration and mechanisms.** Configuration describes *what* (weapon type, state, speed). A resolver picks policy. A mechanic executes. A presentation module renders. Avoid mixing all four.
5. **Explicit ownership of runtime state.** For each actor, declare which service is the sole writer of each state/attribute. Use intentional state transitions, not inferred timers that compete with AI or animation tracks. Subscriptions, tasks, connections, temporary instances and spawned NPCs must have cleanup ownership and be safe under respawn/reinit.
6. **Stable, versioned contracts.** Every HTTP endpoint, RemoteEvent/RemoteFunction payload, Studio Bridge command and registry schema has documented identity, validation, schema version, error semantics and compatibility policy. Prefer thin transport adapters → application services → repositories. A handler must not directly own unrelated domains.
7. **One source of truth for data.** Use explicit migrations for SQLite and generated manifests; maintain backward compatibility or an idempotent upgrade path. Preserve identity and published IDs unless the user intentionally changes them. Generated content must be reproducible and must not silently overwrite editor-owned data. No secrets, media or heavyweight assets in diagnostics.
8. **Security and failure isolation.** Validate all untrusted input, particularly client-supplied combat data and Host Agent/Studio commands. Restrict debug mutations to Studio. Use least privilege, bounded work and timeouts. An optional debug service or single NPC should not prevent unrelated server services from starting. No arbitrary filesystem reads from web paths.
9. **Performance at MMORPG scale.** Avoid per-actor full-Workspace scans, unnecessary per-frame remote messages, creation of new tracks or physics constraints in tight loops, and unbounded registries. Define caches, memory/network budgets and cleanup. Explicitly distinguish server simulation rate from client render interpolation.
10. **Code review quality bar.** Descriptive names, strict Luau types where possible, pure helpers for calculations, narrow constructor inputs/dependency injection for testing, short cohesive files, no dead workarounds or hidden fallback behavior. Document intentional compatibility exceptions with ownership and removal plan.

## Required change workflow

1. Read current sources and contracts, identify the minimal responsible modules, and define observable acceptance criteria *before* touching runtime.
2. Separate behavior-preserving extraction from behavior changes. Never rewrite combat movement, animation and storage in one step without isolation tests.
3. Add or update focused unit and contract tests. Include real behavior/transition cases where possible; source-string assertions alone are insufficient. Test all affected entity types and the published game versus Studio-only mode.
4. For data changes, write reversible/idempotent migrations, create backup, test upgrade on a copy of actual manifests/SQLite data, and show rollback or recovery procedures.
5. Run `python system/verify/verify.py` and `python -W error::ResourceWarning -m unittest discover -s system/verify -p 'test_*.py' -q`, plus language/tool-specific checks. For movement/physics/animation/network changes, do a Roblox Studio Play regression; static tests cannot validate these.
6. Verify `git apply --check` against the actual supplied project version. Deliver changes as a patch from the game1 project root with one single PowerShell block; restart **only** services affected. Do not restart Rojo or open new consoles by default.
7. In every handoff describe boundaries changed, migrations, observed tests, untested runtime scenarios and any regressions/risks. Never claim full Studio validation from static tests.

## Current documentation and remaining decomposition (M189 baseline; M541 gameplay review 2026-11-26)

- Current gameplay source baseline: M541 (`game1_diag_2026-11-26_19-42-21.zip` + M541 patch); documentation-only M542 does not bump RuntimeVersion. See [`M541 Hub / World GP`](docs/workflows/M541_HUB_WORLD_PROGRESSION_RU.md) and [Design KBN-0031](docs/kanban/specs/KBN-0031.md).
- GP rewards are transient and restricted to owned ordinary zone kills in Studio. Never route them to account persistence; Guided/Group/Skilled must remain reward-free. Keep `CharacterProgressionView` shared rather than duplicate progression formulae. Hub ×3 is a temporary location policy, not a permanent stat. No class lock; release goals in Design are proposals, not published content.

M189 separates Character and Monster/NPC Animation Python store responsibilities without changing public contracts; see `docs/workflows/CHARACTER_ANIMATION_STORES_R3_M189_RU.md`. R3 is not finished. The M83 audit is **historical**. M85–M105 implemented the bootstrap, Host Agent, Monster AI/Spawner, Hitbox/Combat and Studio Bridge extraction steps. Do **not** repeat their original "not yet implemented" work. The live documents are:

- [`docs/README Read First!.md`](docs/README Read First!.md) — documentation index, current vs historical.
- [`docs/kanban/STATUS_2026-11-22_M439.md`](docs/kanban/STATUS_2026-11-22_M439.md) — current Kanban code evidence and unverified Studio/mobile acceptance for all 17 cards.
- [`docs/spec/CURRENT_PROJECT_SPEC_RU.md`](docs/spec/CURRENT_PROJECT_SPEC_RU.md) — current product/technical contracts.
- [`docs/architecture/CURRENT_ARCHITECTURE_RU.md`](docs/architecture/CURRENT_ARCHITECTURE_RU.md) — module ownership and boundaries.
- [`docs/architecture/REFACTOR_ROADMAP_RU.md`](docs/architecture/REFACTOR_ROADMAP_RU.md) — still-pending refactor steps, acceptance and non-goals.
- [`docs/workflows/DEVELOPMENT_AND_VALIDATION_RU.md`](docs/workflows/DEVELOPMENT_AND_VALIDATION_RU.md) — test and handoff procedure.

Kanban specs and cards must retain matching SHA256/revision/history; `verify.py` now checks this read-only via `KanbanStore` (M439). Historical reports in `docs/history/` are snapshots, not normative contracts. Maintain the historical M83 audit at its existing path because a regression test pins that file. These rules remain binding; a newer document cannot silently waive them.

## M203 · Real Estate / Location Atlas independence

Model slug cannot own or reserve atlas identity. New authoring calls `AtlasRegistry.adopt_file/bind/ensure_published`; old owner references and retained texture snapshots migrate into independent variants on startup; see `docs/workflows/ATLAS_INDEPENDENCE_M203_RU.md`. This does not migrate unrelated Weapon/Monster/NPC texture slot stores; they remain a separate architectural debt and must not be represented as compliant.

## M208 · plot × house placement authoring

`real_estate/placement.py` owns persisted `(plotIndex, houseSlug)` CFrame/scale bindings; Studio reads the selected Model and existing Plots catalog through `StudioHousePlacementCapture.luau`. This is not the gameplay purchase/spawn service. See `docs/workflows/REAL_ESTATE_PLOT_HOUSE_PLACEMENT_M208_RU.md`.

## M213 · native atlas formats

`AtlasRegistry.adopt_file` validates Pillow's actual source format; WebP even with
`.png` suffix is staged as a real PNG, and PNG/JPEG suffixes in storage match
actual bytes. Unsupported or unreadable images still fail closed. See
`docs/workflows/REAL_ESTATE_ATLAS_NATIVE_FORMAT_M213_RU.md`.

## M216 · Critical Location Assets Studio Sync safety contract

A Studio Sync MUST target exactly one explicitly selected Location Asset slug.
Never replace/destroy/re-parent a placed Model or MeshPart. No PivotTo, ScaleTo,
ApplyMesh or changes to CFrame/Size/physics/bones. The published Model Asset ID
is reference metadata, NOT the writable MeshPart.MeshId. Atlas Sync may only
update MeshPart.TextureID and existing SurfaceAppearance.ColorMap. Always
record changes to per-placement and Host Agent ID histories; all publications
of shared atlases require per-consumer explicit Sync. Reject legacy global
Studio Bridge commands. See docs/workflows/LOCATION_ASSETS_SAFE_ID_SYNC_M216_RU.md.

## M218 · Read-only Database / Asset History

The Asset Manager Database → Asset History view consumes the existing M217 audit through `GET /api/asset-replacements`; it never mutates Studio, asset IDs or authoring DBs. Display independent shared atlas publications as variant identities, not as belonging to an arbitrary model. Studio model_reference changes are metadata, not geometry replacements. See `docs/workflows/ASSET_HISTORY_DATABASE_M218_RU.md`.

## M219 · Location Assets row-scoped Studio Sync UX

Each Location Asset library row owns `Edit` (shared modal shell, original authoring form) and `Sync Studio` (explicit slug argument). Switching atlas variants must not silently invoke Studio Sync. `studio-sync.js` is the shared client dispatcher for Location Assets and Real Estate; backend and Studio operations remain domain-specific and must keep M216 non-destructive rules. See `docs/workflows/LOCATION_ASSETS_ROW_SYNC_EDITOR_M219_RU.md`.

## M220 · Location Assets resource workflow (supersedes M219 editor)

Location Asset registration is create-only, `Edit` is a dedicated resource workflow
with separate `Identity`, `Model · FBX`, and `Texture · atlas` operations.
Real Estate and Location Assets share editor tab/step presentation and common
Atlas Registry transport, not duplicated authoring pipelines. Publishing FBX
creates a NEW Roblox Model Asset ID and preserves the previous publication
in the append-only audit. Shared atlas republish never silently Syncs its
consumers. Studio Sync remains strictly scoped and non-destructive under M216;
updating reference metadata DOES NOT update an existing MeshPart's geometry.
See `docs/workflows/LOCATION_ASSETS_RESOURCE_WORKFLOW_M220_RU.md`.

## M221 · Explicit in-place FBX sync supersedes ONLY M216 ApplyMesh ban

Under an explicitly slug-scoped schemaVersion 4 Studio Sync, a guarded, shared
`StudioMeshInPlaceSync` may call `ApplyMesh` **on existing MeshParts** after full
matching/local-frame preflight and creation of rollback snapshots. Never clone,
replace, re-parent, delete, PivotTo or ScaleTo a placed Model. Preserve each
MeshPart's CFrame and Size, model identity, links and place structure. A changed
FBX has unavoidable collision-geometry implications; skinned/wrapped or
incompatible parts MUST fail closed. Audit actual `model` changes, not just
reference IDs; no mutation outside the requested slug. Old M216/M220 plugin
commands are incompatible with schema 4. Studio verification on a backup Place
remains mandatory. See docs/workflows/LOCATION_ASSETS_INPLACE_GEOMETRY_SYNC_M221_RU.md.

## M222 · One Studio rig replacement mechanism for Estate and Location Assets

`StudioManagedRigSwap` is the single staged managed-child-rig replacement
transaction for BOTH Real Estate placed-visual sync and Location Assets FBX
sync. Domain adapters select roots, published rig contents, authored anchors and
metadata; the common module stages, commits and rolls back child-rig changes.
Never destroy/replace or move a placed *root* Model. Real Estate continues to
anchor at its `house` MeshPart; Location uses a unique published MeshPart
authoring pivot. Preserve skinned Bones/Wrap hierarchy by copying the whole rig
from the published Model, rather than `ApplyMesh` into an existing skinned part.
M221's `StudioMeshInPlaceSync` is REMOVED; its manual skinned-mesh rejection
and `ApplyMesh` path are superseded. Sync stays explicit and slug-scoped, with
full audit and conservative preflight before any Place mutations. M216 remains
the historical safety floor concerning root identity, placement scope and audit,
not a ban on the now-shared managed CHILD rig replacement. See
`docs/workflows/SHARED_PLACED_RIG_SYNC_M222_RU.md`.

## M223 · Central Atlas retirement / authored plot previews

`AtlasRegistry.retire_variant` is the sole writer of atlas retirement and binding
migrations; never physically delete retained images, published IDs or publication
history, never auto-select a different atlas key and never trigger implicit Studio
Sync after a retirement. All consumers must be rebound in a single transaction
and their revisions incremented. SQLite is authoritative when MySQL audit is offline.

Real Estate Plot Place/Clear operates ONLY on separately marked authored
previews in `Workspace.Plots/NN/Houses`. The saved Placement binding is the
sole source of coordinates, and plugin changes must participate in Studio Undo.
No gameplay purchases, no mutation of unmanaged Workspace models or templates.
Read `docs/workflows/ASSET_MANAGER_ATLAS_PLOT_PREVIEW_M223_RU.md` before changes.

## M224 · Placement anchoring and Atlas Library UI

`RealEstatePlacementStore` owns the persistent per-binding anchored flag, with an additive
SQLite migration and unchanged CFrame capture schema. Studio mutates only marked
authored previews (`Game1PlotHousePreview`), never arbitrary Workspace contents.
Anchor/Free must use the authenticated scoped placement bridge and Studio Undo.
Re-Place may replace managed previews on the same plot but never unmanaged objects.
Atlas Delete means active-registry retirement with source/ID/history preserved,
not deletion of files or published Roblox assets. See
`docs/workflows/ASSET_MANAGER_M224_PLACEMENT_ATLAS_HOTFIX_RU.md`.

## M227 · Bulk authored house previews

`Place all` uses one selected house slug and ONLY saved Real Estate bindings from the server; it must never accept browser-supplied positions. `Clear all` is intentionally global across managed authored previews and never touches unmanaged Place objects. Single Place/Clear and bulk Place/Clear must share Studio preflight, staged clone/anchor verification, managed-only replacement and one Undo recording per command. Do not implement bulk by running individual commands 50 times. See `docs/workflows/REAL_ESTATE_BULK_PLOT_PREVIEW_M227_RU.md`.

## M228 · In-range reticle melee target independent of weapon contact

`AttackDamageResolver` merges the first in-range server hitbox under the validated
center-screen reticle ray with all authored weapon-volume contacts. Range gates
ONLY the reticle hit (using the actual contact point from `RootCollider`); the
physical sword segment and existing radius extension remain unchanged. A shared
attack session `hitTargets` prevents duplicate damage, and `headshotTarget`
limits headshot to one explicitly aimed head per attack. `AttackAimGeometry`
owns the pure radius test; client poses, HitStart/HitEnd and bounce precedence
remain unchanged. See `docs/workflows/COMBAT_RETICLE_PRIMARY_MELEE_M228_RU.md`.

## M230 · Legacy Plot Placement compatibility

M229's author `house` pivot is mandatory for **new capture** but must not
invalidate old M208 plot-local CFrames. Preview accepts legacy rows with absent
`houseAnchorLocalCFrame` through the original Model-pivot semantics while
reusing `StudioRealEstateHouseFrame.Align`; calibrated rows retain exact house
pivot alignment. Never synthesize or persist an assumed historical anchor.
M230 Studio preview protocol v4 is mandatory. See
`docs/workflows/REAL_ESTATE_PLACEMENT_LEGACY_COMPAT_M230_RU.md`.

## M231 · Location FBX collider / glass / skeleton inspection

`fbx_mesh_inspection.py` is the shared Blender bone reader.
`services.mesh_authoring_policy` is the shared name-role classifier.
`src/shared/world/MeshPhysicsCore` (Studio alias `StudioMeshPhysicsCore`) is the single MeshPart property writer for Estate and Location.
Estate M207 Precise for collidable remains unchanged; Location COL_* uses Box.
Location registration via Asset Manager requests inspection; older registrations
can be inspected explicitly without republishing. Reports are SHA-bound.
Never auto-Sync all placed instances on analysis, and never move their roots.
See docs/workflows/LOCATION_ASSETS_FBX_COLLISION_SKELETON_M231_RU.md.

## M232 · Single FBX authoring contract (supersedes M231 collider Box)

Shared `fbx_blender_report`, `fbx_mesh_inspection`, `mesh_authoring_policy`,
`mesh-authoring.js` and `MeshPhysicsCore` are the ONLY general inspection and
MeshPart physics mechanisms. Both Real Estate and Location Assets invoke these
with domain-specific identities and publication rules. **CanCollide=true always
means PreciseConvexDecomposition**, including Location COL_ meshes. Box is the
default only for No Collide. Selected FBX must be analyzed and its editable
mesh/bone controls shown BEFORE Register/Save. Location per-mesh options are
SQLite-backed, exported to Runtime, and applied by scoped Studio Sync protocol
6; legacy records stay unchanged until edited, except the erroneous collider
fidelity. See docs/workflows/LOCATION_ASSETS_FBX_AUTHORING_M232_RU.md.

## M233 · Location Model publication must never carry textures

Location Assets `Republish Model` uses only the explicit `/publish-model` API and
shared `staged_model(texture_mode="geometry_only")`. Staging strips Blender
materials from the temporary FBX, exports without embedded/external bitmap
references, and fails closed unless the report proves no material slots remain.
Atlas Image IDs are published only through the independent Atlas Registry.
Other model consumers keep their existing texture policy; no implicit Studio Sync.
See `docs/workflows/LOCATION_ASSETS_MODEL_ONLY_PUBLICATION_M233_RU.md`.


## M234 · One shared Atlas editor and explicit Apply / Sync

Location Assets and Real Estate mesh editor MUST render their atlas bindings through
`static/asset-atlas-editor.js`, backed by one AtlasRegistry and a common read-only
preview/explicit publication flow (`services/atlas_source_review.py`). One active
consumer binding; several attached selectable variants. `attach`, `select`, and
`preview-source` NEVER upload or invoke Studio. Republish a shared atlas only after
old/new comparison and explicit consumer-impact approval. Location Model publication
is model-only. Both modals expose one bottom-level explicit scoped Studio Sync;
report the actual Bridge error inline. See
`docs/workflows/SHARED_ATLAS_EDITOR_APPLY_M234_RU.md`.

### M236 · Location Assets published-ID Studio sync
- Studio Sync performs read-only `Find Mesh IDs` (schema 7), then an explicit
  token-scoped `Replace Texture` / `Replace Mesh` / `Replace Texture + Mesh`
  based on actual differences. Never mutate Place during Find.
- Preserve separate immutable Model Asset ID and per-version MeshPart.MeshId
  inventories. Match older placed geometry by Mesh ID, not importer paths/names.
- Both domain adapters use StudioManagedRigSwap for managed-child replacement.
  Never recreate or move the placed root; abort on uncertain authored frame.
- See `docs/workflows/LOCATION_ASSETS_ID_HISTORY_TWO_PHASE_SYNC_M236_RU.md`.

## M237 · Per-MeshPart Location Studio Sync

The Location studio scan must compare managed visual MeshPart MeshId and
applicable TextureID / SurfaceAppearance.ColorMap against published IDs.
(M238 overrides this milestone's earlier collider-texture rule: COL is physics-only.)
Expose current published Model/Mesh/Atlas IDs, every managed part with separate
status, and external historic matches as non-selectable diagnostics. Studio
Sync accepts only explicit pending-part selections from the one-time scan token.
Texture-only selections mutate selected parts; any geometry selection invokes
shared StudioManagedRigSwap for its entire managed child rig (never the root).
Partial sync must not acknowledge the whole Atlas Registry binding.
See docs/workflows/LOCATION_ASSETS_MESHPART_REPORT_SELECTIVE_SYNC_M237_RU.md.

## M238 · Studio selection, physics-only atlas and authoring defaults

Studio Bridge protocol 8 adds read-only `select` (scanToken + partKey),
selecting one scanned Model in Studio. `Find` never changes Studio Selection.
Location collision MeshParts (`COL_*`, `_col`, `col_mesh`) have no atlas
contract: report no Texture status or stale warning and never assign a new
Atlas ID to them. Shared FBX/Real Estate/Location authoring defaults
`DoubleSided=false`, while explicitly saved true/false remains authoritative.
External historical Mesh ID matches are selectable in Studio Explorer but
remain ineligible for Sync until linked to the registered asset through
a separately authenticated, explicit `attach` authoring operation; never infer ownership from
one matching ID. All modal rerenders preserve scroll position.

## M239 · Model-grouped Location Studio diagnostics

Show Studio scan results grouped by placed root Model, not separate COL/visual
sync cards. COL is physics-only: render just collider presence (or a concise
missing-COL warning), never Texture IDs. Each managed Model has one scoped
Sync; Sync All always renders and is a no-op if all managed models are current.
There is no UI Sync selection state. `Select in Studio` selects a Model;
`Select All` selects all scanned Models (including historic unlinked references)
with one read-only Studio Bridge phase `select` (schema 9, `partKeys`). Selection
never modifies the Place or marks an atlas synchronized; external historic
matches are never eligible for Replace without explicit verified linking.
Registered Assets uses persisted current-version published `visualNames` and
Mesh IDs; it must not infer Mesh IDs from FBX part names or list COL IDs.
See `docs/workflows/LOCATION_ASSETS_MODEL_GROUPED_SYNC_M239_RU.md`.

## M243 · Location ownership parity and per-group Sync

Location Find and `DecoPlacedAssetSync` MUST share `StudioLocationPlacementOwner`: never
use a separate nested-Model exclusion policy at Sync time. A marked ancestor
may not claim the parts of a nearer differently marked placement; reject
geometry changes that would overwrite nested independent rigs. Place Registry
`Sync group` uses the existing authenticated, journaled Location-only Sync
operation with the normal explicit backup confirmation; Real Estate edit/sync
is unaffected. See docs/workflows/LOCATION_PLACE_REGISTRY_GROUP_SYNC_AND_OWNER_M243_RU.md.

## M244 · Location placement fidelity and stale ownership labels

Location Studio Find reports are retained across Sync; a consumed token is locked
and a new read-only Find is automatic after success or failure. When another
Find cannot run, the previous report is displayed but cannot authorize writes.
`StudioLocationPlacedGeometry` is the *single Location-only* policy shared by
scoped Location Sync and Place Registry Sync. For verified unrigged one-visual
publications preserve placed visual `CFrame`, `Size`, `PivotOffset` and map new
COL by the same per-axis transform; never silently drop manually customized
multipart/skinned geometry. The shared `StudioManagedRigSwap` remains unchanged.
A foreign `Game1DecoAssetSlug` attribute is not proof of a foreign owner: confirm
full historical Mesh ID inventory before blocking Repair. Explicit Repair must
correct stale published Model ID/SHA metadata. See
`docs/workflows/LOCATION_SYNC_PLACEMENT_STATE_M244_RU.md`.

## M252 · Location publication reconciliation and additive COL repair

Location Place Registry MUST compare the complete published MeshPart multiset,
not merely a visual MeshId: two immutable Model publications may reuse the
visual ID while adding COL. `StudioLocationPublishedGeometry` owns this read-only
policy; copied `Game1DecoPublishedModelAssetId` is trusted only after matching
its entire historical inventory. Location `Repair` may add a unique independent
COL to an anchored, verified same-visual mesh without replacing existing Bone,
Fire or other authored children, and MUST disable legacy visual collision while
preserving transforms and undo. Unknown joints or ambiguous provenance fail
closed. `Repair` does NOT apply Surface Material/Alpha; those are explicit Sync
operations. No-op and blocked operations must report truthful change counts.
See `docs/workflows/LOCATION_PLACE_REGISTRY_RECONCILIATION_M252_RU.md`.

## M255 · Imported RootPart normalization for Location Assets only

`StudioLocationImportRoot` is the sole guarded converter of Roblox FBX-imported
invisible RootPart rigs to visual MeshPart-owned Bones and explicit rigid COL
welds. New Location templates are normalized by `DecoAssetLoader` before
placement. Existing placed rigs require explicit, journaled Place Registry
Repair and are blocked from Sync until then. Preserve Bone rest/posed world
frames, all MeshPart CFrame/Size and Model pivot; reject unknown external
joints, multiple visual rigs and removal of the only physical collider.
Real Estate/Character assembly and immutable Open Cloud assets are unaffected.
See `docs/workflows/LOCATION_IMPORTED_ROOTLESS_M255_RU.md`.

## M265 · Shared Character / Location skinned MeshPart connection

Character and Studio Location must use the SAME `src/shared/rig/SkinnedMeshConnection.luau` source. The Studio plugin maps it directly from `src/shared` (no duplicated implementation). After canonical published Location rig validation and detached importer RootPart normalization, link only disconnected visual/COL MeshParts to the authored `rig_carrier`. Preserve valid importer Motor6D/Weld paths and never add a cycle or duplicate joint. This assembly completion is performed only on fresh, unplaced model clones; it never repairs existing Place geometry, changes source weights/Bones, touches Atlas/Model IDs, or creates synthetic carriers. See `docs/workflows/LOCATION_SKIN_CONNECTION_M265_RU.md`. Roblox Studio skin/physics smoke verification remains mandatory.

## M264 · Location placement float-tolerant verification

Location legacy rig alignment verifies post-`ScaleTo`/`PivotTo` CFrame and pivot
with the same bounded tolerance as `StudioManagedRigSwap` (0.025 studs and axis
dot 0.9999), never exact floating-point equality. Size tolerance remains 0.025.
The staged transaction still fails before commit on any material transform drift.
See `docs/workflows/LOCATION_PLACEMENT_FLOAT_TOLERANCE_M264_RU.md`.

## M263 · Roblox importer Motor6D assembly in canonical Location rigs

Roblox may add an inert `RootPart` and internal `Motor6D` joints while importing
a multipart skinned FBX. This alone is not legacy authoring evidence. On a
fresh detached `LoadAssetAsync` clone only, `StudioLocationPublishedRigNormalize`
may remove one verified inert importer RootPart, move its original root Bones
to the authored `rig_carrier`, and remove only verified joints to that root,
while proving Model pivot, MeshPart transforms and Bone world/pose frames did
not change. `StudioLocationRigCarrier` may retain a Motor6D only when both
endpoints are distinct manifest MeshParts inside the same skinned v2 Model;
static assets, unknown children/joints, external/missing endpoints, duplicate
pairs and cyclic assemblies fail closed. M262 then migrates the normalized
published child rig through `StudioManagedRigSwap`; placed legacy roots are
never normalized in situ. See
`docs/workflows/LOCATION_IMPORTER_MOTOR_ASSEMBLY_M263_RU.md`.

## M262 · Historical Location rig migration by immutable publication

Retained Location slug aliases are the same placement identity for scoped Find
and Sync. A legacy visual + COL publication must be grouped by its verified root
Model/Placement ID, not rendered as separate assets per MeshPart. With a
canonical current publication, explicit Sync may replace the complete verified
historical managed child rig through `StudioManagedRigSwap`; it must load the
new immutable Roblox Model rather than synthesize parts or use `ApplyMesh`.
Preserve the placed root Instance, parent, pivot, scale, Placement ID and visual
placement transform; migrate slug/Model metadata only on commit and roll it back
with geometry on failure. Unknown or edited historical hierarchies fail closed.
See `docs/workflows/LOCATION_LEGACY_RIG_PUBLICATION_MIGRATION_M262_RU.md`.

## M256 · Location rig carrier v2 (migration in progress)

The M255 single-visual Bone-owner fallback is superseded by the real FBX-authored `rig_carrier` contract. For Location assets, never synthesize carrier MeshParts in Studio or silently mutate imported `RootPart`; use the separate, explicit, transactional Place Registry carrier migration only with proven published manifests and visual/collider transforms. This is **not a completed catalog migration** until all source FBXs have been republished and Studio tests pass. See `docs/workflows/LOCATION_RIG_CARRIER_M256_RU.md`.

## M257 · Canonical FBX publication, no skeleton Repair

Legacy imported `RootPart` and missing/invalid `rig_carrier` are **FBX publication** issues. Never move Bones or install a carrier via Place Registry Repair. Reauthor and republish the Model FBX with real Blender-authored carrier; preserve existing atlas Image ID and immutable Model history. Place Registry Find/Scan show the publication requirement and disable structural Repair. Existing placements are not silently mutated; Studio Sync remains independently guarded. See `docs/workflows/LOCATION_RIG_CARRIER_M256_RU.md`.

## M260 · One Blender rig_carrier authoring mechanism

Character and skinned Location FBX must call `system/asset-manager/blender_rig_carrier.py`.
Never duplicate carrier geometry/weights by domain, synthesize one in Studio, or
require carrier for static Location assets. Blender entrypoints must explicitly
import shared modules independent of working directory. Publication failures
must remain visible and must not publish Atlas or modify placed instances.
See `docs/workflows/LOCATION_CARRIER_BLENDER_SHARED_M260_RU.md`.

## M280 · One authored Bone socket facing contract, solid face colors

Every **directional** Blender Bone socket uses Tail -> Head as its facing
axis: imported `-BoneFrame.UpVector`. An ordinary Attachment uses `LookVector`.
All such transforms belong to `src/shared/world/SocketFacing.luau`, with
`HouseSpawnOrientation.Upright` responsible only for avatar world-up projection.
Do not copy raw Bone CFrame onto front-facing items or add per-asset 90°
compensation. Hair builder/client share `FullFrame`, and compound extras remain
root-local. Static locator-only sockets (smoke, handles) are not forced into a
facing contract. See `docs/workflows/CHARACTER_BONE_SOCKET_AND_FACE_COLORS_M280_RU.md`.

Character Assembly eye/brow slots are **solid-color**, with `face_colors` per
side and no atlas picker/appearance. Shared CharacterColorBinder is the one
runtime tint mechanism also used by compound hair. Armor and head atlas
contracts remain unchanged. Never republish mesh/image assets just to tint.

M618: only Legacy Monster / NPC native path requests use NavigationScheduler; never enqueue Experimental Navigation or Rescue Graph. Preserve original combat ownership and deadlines. Queued results are consumed by the current navigator, never apply movement from a worker. See `docs/workflows/M618_NAVIGATION_BUDGET_RU.md`.


M619: Runtime LOD stage 1 only. StaticPlacementIndex is a conservative immutable BVH for Location snapshot pivot; never use it to decide LOD or change House bounds semantics. Keep previous desired/actual records until unload; preserve nil on first sample, logical UNLOADED for omitted records. Composite effects still run separately for late roots. Do not change server physics or AI. Continue with threshold queue. See `docs/workflows/RUNTIME_LOD_STREAMING_REFACTOR_SPEC_RU.md`.

M620: Runtime LOD stage 2. LodThresholdCache uses conservative clearance from the last resolve, not per-frame deltas. Keep queue reconciliation on stationary ticks for late prototypes/proxies; do not bypass fallback or actual ownership. LodTransitionQueue has one pending entry per placement; age after 8 ticks, unload-first, alternating house reservation for oversized aged entries. M621: shared LodPrototypeCache is keyed by Instance identity, generation, variant and FULL component contract; event-invalidated readiness states (missing/incomplete/ready/invalid), two bounded retry checks, late template-folder/Ready handling, cached immutable assembly metadata/bounds and atomic rebuild on replacement. Preserve fallback and local failedAssemblies semantics. Cache is shared with HouseVisualAdapter for LOD1 prototype readiness; House spatial/budget integration remains stage 5. Next: incremental assembly & work budget. Studio/DEV acceptance pending.

M622: Runtime Location stage 4 — `LodAssemblyJob` / `LodRuntimeWork`: detached incremental assembly (single mesh, multipart LOD, composite FULL); 12 build + 8 cleanup operation groups/frame, separate atomic commit reservation up to 132 groups, 16 queue checks/category/frame, one active job (≤64 visual meshes), at most two retired bundles. Commit revalidates proxy identity/current CFrames, preserves previous visual until swap and keeps effects tied to actual. Desired/prototype generation/root changes cancel staging; cleanup is incremental. Old Location cost clamp removed. House keeps independent 8/tick reservation pending stage 5; Studio Preview multipart drains the same job synchronously. Counts are not a hard CPU deadline; native streaming, effect traversal and Studio/DEV/Mobile profiling remain acceptance items. T03/A03 open.

M623: Real Estate stage 5 — every house part is a record in the common static BVH, threshold cache, aging transition queue and `LodRuntimeWork`. House influence uses a conservative sphere around scaled snapshot bounds; exact policy remains `ResolveHouse` with surface distance and per-part hide/LOD1. FULL acquisition (`HouseMeshRequests`) has four combined in-flight/ready slots, 15 s retry, generation and moving-proxy identity checks; async completion cannot publish. Detached result enters the common job, old actual survives until atomic commit, failure or absent preferred prototype preserves old actual; cold missing LOD1 can fall back to FULL. Missing unpublished part LOD1 retains FULL→UNLOADED. Shared unload/retirement handles committed geometry. Discard of a stale raw async MeshPart is immediate (bounded by four slots), outside the staged assembly counters. Only active moving parts are followed each frame; lost proxy detaches the owned mesh and removes DoorRaycast binding, stream-in rebinds using current CFrame and appearance. Static active parts refresh proxy color/material during local observation. Server physics, manifest, sockets and authority unchanged. Lua mocked lifecycle and mixed spatial/async oracles; actual Studio/DEV/Mobile, House5 interactions/two-client and profiling remain NOT_RUN. Preview still synchronous; T03/A03 open.

M624: opt-in Runtime LOD diagnostics (authorized Studio/DEV debug dock, PC/mobile), bounded capture with heartbeat/callback elapsed, queue/desired→actual latency, local candidates, sorts/cache/async/work counters, peaks and client memory at boundaries; no telemetry or new scheduler. Studio Preview teardown now disconnects Workspace subscriptions, restores authored visibility and destroys local folder. Authoring assembly remains synchronous; composite/tagged passes are measured, not eliminated. Actual Studio/DEV/PC/Mobile, two-client and A/B acceptance NOT_RUN; T03/A03/A06 remain open. See docs/workflows/M624_RUNTIME_LOD_ACCEPTANCE_RU.md.

M625: `LocationCompositeEffects` replaces the periodic global composite pass with shared manifest-path prefix subscriptions (`ChildAdded/Removed`) and scoped root `DescendantAdded/Removing`. Initial discovery once per resident root; actual LOD commit/native detach controls cached effects, not desired. Hidden authored Enabled state is restored on show, stream-out and Stop; late descendants and replacement roots are handled. Compiled paths are static (runtime rename unsupported). Observable external Enabled=true while hidden is suppressed and retained; false writes indistinguishable from the local false cannot be observed without an authoritative separate state, so dynamic server-controlled effects are not newly opted in. No new Heartbeat/remotes/manifest changes; doors, rotors, House effects and tagged visual pass unchanged. Owner deferred incremental Studio Preview as optional tooling. Real Studio/DEV/physical Mobile and A/B acceptance remain NOT_RUN; T03/A03/A06 open.

M626 · Near-first Runtime LOD: после публикации M625 владелец подтвердил обычную работу без заметного ухудшения, но на слабом телефоне ближние ограждения догружались позже дальних домов. `LodLoadPriority` использует позицию HumanoidRootPart игрового персонажа (камера в меню/при отсутствии root), минимальную surface distance по authored bounds Location/House, кольца по 32 studs. Camera-based visibility/LOD thresholds и пространственный индекс не меняются. В общей очереди: unload отдельно, затем ближайшее кольцо, cold перед upgrade, aging только внутри класса и кольца. Ближайшее незавершённое кольцо ограничивает admission сборок даже при ещё отсутствующем template/proxy; 4 секунды без прогресса разрешают следующие кольца, поздний ассет остаётся приоритетным. При respawn/телепорте порядок обновляется без ожидания очередного 0,25 s sample; активная недопустимая сборка отменяется. Четыре async FULL slots и прежние бюджеты сохранены; при нехватке слотов для ближнего FULL разрешено освободить один готовый дальний detached result, не отменяя in-flight вызов. Без новых Heartbeat, массового PreloadAsync, remotes, изменений серверной физики, манифеста и Preview. Порядок управляет клиентской сборкой/публикацией и house FULL requests, а не гарантирует порядок native Roblox replication, CDN fetch или GPU render. Профилирование/стресс-тесты отложены по решению владельца; ближайшая практическая проверка — обычный вход в игру на слабом телефоне. T03/A03/A06 формально открыты.

## Next after M626 · MNPC Visual LOD (planned, not implemented)

Owner accepted M626 loading functionally; formal profiling/stress acceptance and incremental Studio Preview are deferred. Socket & Door Optimization is deferred until a new floor-aware interaction design. Next task KBN-0037-T08/A07: read `docs/workflows/MNPC_LOD_SPEC_RU.md`. Entity-first: one shared lifecycle/navigation shell/pose readiness/presentation/LOD infrastructure for BOTH Monster and NPC, designed together from M628; domain adapters preserve existing AI, spawn, equipment and interaction behavior. No duplicate NPC/Monster lifecycle, scheduler, LOD queue or cache; no dependency of either domain on the other. Both real spawn/AI entrypoints must use the shared lifecycle and pass common contract tests before M628 is complete. Build stable server entity/navigation shell before visual; AI registration must not require Animator or ready visual presentation. Activate native authoritative pose only on actual server-wide demand (all relevant players and combat consumers), keep existing OBB algorithms and gameplay. Client presentation is independent per observer. Hiding a replicated FULL rig does not prove no animation evaluation. Exactly FULL / LOD1 (one static mesh per visual variant, zero visual rig animation/sampler, follows root) / UNLOADED. Reuse shared LOD admission/cache/work budget; dynamic actors are not static BVH placements. Keep AI/combat/server authority, M609 and M626 behavior. No stress-test prerequisite for normal development; record NOT_RUN honestly. Installation blocks for runtime patches end with agreed background Rojo restart via sync.ps1 after Control Center.

M627: read `docs/workflows/M627_MNPC_POSE_PILOT_RU.md` before changing MNPC Runtime. Isolated Studio-only pose probe (ordinary active Monster/NPC, no benchmark) compares skinned reference vs plain Bone carrier and private native evaluation, optionally observes two clients. No bootstrap registration or live actor changes. Owner Studio logs received: plain carrier matches sampled Gremlin/Guard poses; private native carrier did not meaningfully animate; replicated NONE client still sees active bones/tracks. M628 starts opt-in entity-first lifecycle foundation; strict per-observer native isolation and combat readiness must be proven before enabling dormancy/strict LOD. T08/A07 remain open. No custom pose evaluator or hitbox redesign without separately demonstrated blocker and owner decision.

### Engineering judgment

Treat owner implementation suggestions as hypotheses, not commands to implement blindly. Reject technically unjustified approaches directly, explain trade-offs and choose the smallest effective design. Do not drift from the agreed task or invent adjacent optimizations; distinguish proven benefit from assumptions, and preserve current working contracts.

M628 step 1: read `docs/workflows/M628_MNPC_ENTITY_FOUNDATION_RU.md`. Both production spawners now create the entity via `actor/MnpcEntityLifecycle` before cloning a template, using `MnpcNavigationShell` and `MnpcVisualRig`; remove no further combat dependency until its readiness/cleanup contract is implemented. `NpcRigFactory` retired; `MonsterRigBuilder` only preserves Monster RootBone bridge. `Game1MnpcRigReady` gates existing FULL binding; not a claim of independent AI or zero skeletons. M628 remains open: AI registration without pose, shell-only movement, safe attach/detach and demand readiness next. Do not change existing hitbox algorithms. Studio/DEV NOT_RUN.

M629 (M628 step 2): read `docs/workflows/M629_MNPC_AI_POSE_BINDING_RU.md`. Both AI entrypoints register without a ready native presentation; shared `MnpcPoseBinding` tickets guard stale completion, NPC `NpcMotionIntent` records movement/return state independently, real attack/cast requires a committed native pose. Production still FULL; do not enable detach/dormancy until shell/collider metadata and combat demand/release safety are proven. Keep T08/A07 open.

M630 (M628 step 3): read `docs/workflows/M630_MNPC_SHELL_GEOMETRY_RU.md`. Shared `MnpcRigGeometry` caches immutable template geometry (Instance/revision); `MnpcEntityLifecycle.PrepareShell` and `MnpcNavigationShell.CreateQueryCollider` prepare inactive RootCollider without visual clone. `MnpcVisualRig.Attach` rebases on current root and reuses collider. Both production spawners use the contract but still attach FULL immediately. No guessed bounds, new loops, or combat math changes. Unsupported metadata keeps FULL path. NPC equipment-independent context, autonomous production shell and demand/release readiness remain open. Studio/A07 NOT_RUN.

M631 (M628 step 4): read `docs/workflows/M631_MNPC_PRESENTATION_LIFECYCLE_RU.md`. Shared `MnpcPresentationLifecycle` lease owns exact attached rig/wrapper children, weld, and successful NPC weapon mounts; release preserves prepared shell after domain consumers and OBB are quiesced. Both production spawners use lease on terminal disposal only. NPC equipment context resolves before clone; effective mounted context retains previous validation/fallback. Do not confuse geometry reacquire oracle with full live pose rebind or per-client isolation; production still FULL, A07 NOT_RUN.


M632: read `docs/workflows/M632_MNPC_DEMAND_LIFECYCLE_RU.md`. Shared `MnpcDemandLifecycle` uses existing AI scheduler and PlayerSpatialIndex; reversible live release/rebind for both domains, separate generation-owned idle callbacks, same entity/HP/navigation and OBB algorithm. Studio-only opt-in, default off; pilot thresholds are NOT production combat reach or visual distances. Do not enable production until initial shell-only lifecycle, combat admission, client visual LOD and strict native isolation gates are solved. Native engine acceptance NOT_RUN.

M633: read `docs/workflows/M633_MNPC_LOD_AUTHORING_RU.md`. One MNPC authoring owner and shared AtlasRegistry/model publication; prepared static FBX only, immutable source and FULL/equipment fingerprint. Cloud Model ID is not Mesh ID; runtimeReady=false until native import/alignment/export. Do not claim auto bake, strict native isolation, or production LOD.

M634: read `docs/workflows/M634_MNPC_LOD_PREPARATION_RU.md`. Shared offline posed assembly + common UV atlas generator; no automatic native RBXM pose conversion or weapon assembly/multi-atlas bake yet. Generate & stage is not publication; preserve exact FULL/CAS and native validation gates. Production stays FULL.

**M635: Studio Edit capture из зарегистрированного FULL template и опубликованного idle KeyframeSequence; общий Monster/NPC контракт, weapon mount, точная авторская keyframe около phase 0.35, снимок mesh/texture IDs, rest/posed bone frames и root-relative transforms. Снимок привязан к FULL/equipment/idle fingerprint; атомарная запись, предыдущий снимок сохраняется при ошибке. Не native Animator benchmark, не FBX/UV/bake; Studio NOT_RUN, Runtime FULL. Следующий этап M636 — геометрия, skinning и объединение атласов из снимка.**

**M636: общий Studio Edit capture фактических posed vertices/triangles/corner UV через EditableMesh (все веса, bind guard), local color atlas body/equipment с SHA-проверкой, UV remap/padding, M634 decimation/FBX round-trip и M633 staging/Atlas Registry. Capture & bake UI, captured idle provenance и stale-idle guard. Нативная геометрия, UV/масштаб, Blender/Cloud/Studio не приняты; material/PBR/alpha и bridge limits описаны. Runtime FULL, A07 NOT_RUN. Далее M637 — Studio import/alignment verification и runtime asset contract.**

**M637: Studio Edit read-only import published Model; detached single static MeshPart, native Mesh ID and root-space alignment from immutable M636 FBX. Bidirectional vertex-set fit with 24 proper axis rotations, uniform scale, translation; ambiguous/mismatch fails closed. Revision-pinned geometry alignment metadata in shared registry, no new Cloud upload or Place mutation. UV/color/native visual acceptance and runtime asset export/client LOD still open; Runtime FULL, A07 NOT_RUN.** См. `docs/workflows/M637_MNPC_IMPORT_ALIGNMENT_RU.md`.


**M638: владелец утвердил red dummy при отсутствии LOD1. Общий клиентский Runtime FULL / LOD1 / UNLOADED для Monster и NPC, runtime registry с M637 identity/alignment, красный статический Part без collide/query/touch/Animator, native weld к root, замена verified mesh после async readiness. Hysteresis, player distance, combat pin, local visibility/effects, attack sampler binding и overhead gate; existing world Heartbeat, отдельная capped MNPC lane. Реплицированный native FULL маскируется, но не гарантирует прекращение Animator; M632 остаётся Studio-only OFF, production shell-only/demand, strict native isolation и A07 NOT_RUN. Реальные LOD1 не блокируют продолжение. См. M638_MNPC_RUNTIME_LOD_RU.md.**

**M639–M645 · действующий runtime contract:** общий opt-in Runtime demand (Options → MNPC LOD → Server rig demand, `mnpcDemand.enabled`, default OFF с M640) заменяет Studio-only M632 pilot. Оба спавнера допускают initial shell-only после квалификации ранее готового FULL того же типа/шаблона; обычный первый spawn, GP/rise и неподдержанные конфигурации сохраняют прежний путь. M645: общий `MnpcLodPolicy.Resolve` и фактический AttackRadius каждого игрока для клиентского LOD и server demand; FULL exit F+h, enter F−h, без отдельных prewarm/release margins и глобального debug reach. Сервер сохраняет риг при потребности хотя бы одного игрока или активном gameplay pin; hold 5 s, near-first admission, placeholder до ready/full. Одиночное восстановление и бой приняты после M645; полная A07/T08 открыта (телепорт, несколько наблюдателей, строгая изоляция). Без opt-in действует M638 visual LOD. Реальные LOD1 не обязательны. См. M639_MNPC_RUNTIME_DEMAND_RU.md.

**M642:** клиентский MNPC LOD и near-first окружения используют общий `CharacterSpatialRoot.Get(player)`, не предположение о наличии HumanoidRootPart. M641 native WAIT 20 локализован до отсутствия корня игрока; тест custom ControllerManager без Humanoid/HumanoidRootPart обязателен. Серверный demand не меняется.

M689 · M688 17/18 READY, 1 source defect, 5 missing pairs; pause old authoring. Owner selects common Lower + original full Attack, one read-only Human Male diagnostic before replacing M688. See `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`. Runtime inactive.

M690 · M689 owner LOWER_PILOT_PASS (105/105, world 0 studs / 0.056°, independent track speeds PASS). Common Lower only: 12 planned movement layers (4 player + 8 MNPC), 34 attack/movement consumer pairs. Existing 1hs Run/Walk are designated human sources unless an explicit Base Run/Walk is registered; one Lower per rig/slot, no per-attack Upper publication. Per-attack bridge curves are stored as data; cloud parity mandatory, old Upper history retained, old enable state not carried forward. Runtime inactive; actual speed settings, transitions, aim, remote pose and performance acceptance remain open. See `docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md`.


M691 · M690 owner confirmed 12/12 READY, 0 blocked, 0 coverage blockers. Current verified actor Lower entries are projected automatically to Rojo NativeActorLowerRegistry, keyed by kind/identity/original movement ID, with current creator/job/source/attack coverage. No cloud create. MNPC client uses existing visual Animator Action3 track and shared leg-root orientation curve, original pursuit speed and phase, FULL/LOD/death lifecycle. No per-bone copy or extra rig for verified native path. Existing sampler remains temporary fallback for missing/unready or incompatible layers and Studio A/B (set Workspace Game1NativeActorLowerDisabled=true before Play). Player Runtime unchanged: Combat Idle coverage and player transitions/aim still open. Native gameplay, multi-client and performance acceptance NOT_RUN; do not mark migrationApproved. Restart agent, sync Rojo, Play and inspect [M691][native-actor-lower] READY and fallback warnings.

M692 · M691 owner Play: Guard 02 fell back before native READY; exact cause not in old warning. Shared native Lower startup separates asynchronous Length readiness from Play, starts with real positive blend weight and waits an evaluation tick; preload current verified Lower IDs in existing world animation preloader. Failure includes asset, source key, actual/expected duration, state and playing; retry on later pursuit after 10s rather than permanent disable. No cloud changes. MNPC gameplay acceptance still open; Player Runtime unchanged.

M693 · M692 owner Play: 31/31 prewarm; Gremlin and Guard 02 native READY, no recorded fallback; damage works. Warsmith and full transition/performance matrix not observed. Player Common Lower authoring now covers Run, Walk, Combat Idle: 14 jobs (6 player, 8 MNPC), 46 consumers, no weapon-specific lower publications. Canonical idle sources 1hs Male 133422596292935 / Female 76353644425278; use current equipped-weapon movement as fade base when registered, common source only where unavailable. Existing 4 player layers require new weighted evidence but semantic content journal reuses unchanged IDs; MNPC jobs unchanged. Studio validates 105 full-weight + 315 partial-weight (0.25/0.5/0.75) pairs per consumer and independent speeds, bakes base-local and attack-host bridge rotations, uses shared PlayerBridgePose for one-bone correction. Version 3 curve evidence required; current verified player layers projected into NativePlayerLowerRegistry with interned curves and exact clip/base IDs, no activation yet. Native idle/fade acceptance NOT_RUN; actual runtime movement transitions, speed mapping, local/remote ownership, aim, bounce, lifecycle and A/B remain open. No manual exports. See docs/workflows/M683_NATIVE_ANIMATION_LAYERS_RU.md.

M694 · M693 owner Edit: current plugin loaded, common combat_idle and run both BLOCKED before publication on first Human Male 1hs attack; speed checks PASS in visible fragment. Studio warning truncates decisive pose/curve metrics. No confirmed root cause yet. M694 retains all M693 parity thresholds and adds compact FADE_GATE (full/fade/local/world/curve/speed) plus four FADE_PROBE worst-sample records (lower/bridge/upper/world), replaying the same phase/weight with isolated native base+attack, full lower overlay, exact bridge correction, and SLERP/NLERP comparisons. Diagnostics are not acceptance evidence; failures still block upload. Worker protocol 2 required before claim; older plugin receives 409 without a lease. Existing eight actor jobs, journals and Runtime unchanged. Player proof keys refresh due to trial change; unchanged sparse content retains existing IDs after successful validation. Close Studio, install, restart Host Agent, ensure Rojo connected, Retry blocked if needed. Send first FADE_GATE + FADE_PROBE lines; native cause, correction and player cutover remain open.

M695 · M694 owner Edit: full-weight and speed checks pass; fade local 6.315965° / world 6.160775° and 0.053889 studs versus legacy reference. Worst upper hand_r isolated native vs NLERP 0°, versus SLERP 6.315965°; lower and bridge probes match. Adopt native shortest-arc normalized quaternion interpolation for upper channels during fade, with independent reference from isolated source poses. Keep explicit one-bone bridge correction and its Lerp. Legacy upper rotation delta is telemetry only; native reference retains 105 full / 315 partial pairs, 0.5° / 0.005 stud local/world limits and 0.1° curve budget. Worker protocol 3 and explicit fade reference marker required by Host Agent. Only player proof keys change; reuse unchanged semantic asset IDs, eight MNPC jobs and Runtime unchanged. Native all-consumer/cloud acceptance NOT_RUN; do not activate player Runtime until 14/14 READY and subsequent Play acceptance. Visible fade behavior can differ from legacy during entry/exit; no per-bone Runtime correction to emulate SLERP.

M696 · M695 owner Edit confirmed all six player Common Lower PUBLISHED_PARITY_PASS (Male Idle 104878632487761 / Run 80228856342460 / Walk 104754481501168; Female Idle 137345076262170 / Run 92920397050123 / Walk 93324738918535). 72 FADE_PASS reports ×315 sampled combinations, max world 0.069° / 0.002685 studs against native reference; legacy transition delta up to 8.111°. Prior eight MNPC READY retained; Guard02 owner Play READY, damage normal. M695 actually created new Run/Walk IDs because validation policy was included in content key; M696 separates stable player semantic format (same current namespace) from validation revision, avoiding further proof-only duplicate uploads. No new cloud publication or hardcoded Runtime IDs.
M696 · Activate verified player grounded native path on the existing real Animator (original full Attack Action2 + common Lower Action3 + current validated full-body locomotion fade base). Exact identity/signature/attack/base consumers for all three slots required. Use existing track cache; optional three Lower prewarm does not block character reveal. Attack uses loaded source duration/authoritative playback interval, Lower uses original base track Speed × Lower.Length/Base.Length, including backward. Sync normalized phase on changes/drift only; no per-bone copy. Existing entry/exit weights and one bridge curve correction with aim last. During native attacks change base/Lower slot together without crossfade; actual smooth gait transitions not yet validated. Missing weapon base uses exact catalog-validated base source. Remote uses accepted server attack state and read-only detection of replicated native tracks, only active-state polling; never plays a second native track or seeks/stops observer tracks. Legacy proxy is temporary guarded fallback for unavailable/stale/unsupported, airborne attacks/jump handoff, delayed replication and A/B (Workspace Game1NativePlayerLowerDisabled=true before Play). No gameplay timing/damage authority changes. No change to authoring job fingerprints; generated registry untouched. Studio Play/remote priority and timing replication, jump handoff, death/stun, face/aim/bounce, crossfade visuals and performance remain NOT_RUN. Do not remove samplers or mark migrationApproved until acceptance. Restart Host Agent once, sync Rojo; no plugin reinstall/new dump/republish needed. Test moving/stopping during 1hs and bow attacks, backwards, bounce/jump, two clients; inspect M696 READY owner/observer and fallback reasons. Local 68 PASS / 1 SKIP (Lua mocks/Python), Luau leading-parenthesis guard and verify.py PASS; not full Roblox execution.

**M708 · QA guided capture (offline; native/published NOT_RUN).** LD → QA stays open on Start; Russian actions and expected results, fixed countdown and optional manual collapse with timer, explicit manual verdict after target time, early FAIL/SKIP, 120 s INCOMPLETE, no automatic next capture. Existing schema, case IDs, profiler, cloud exporter and access policy unchanged. See `docs/workflows/M705_PUBLISHED_RUNTIME_ACCEPTANCE_RU.md`.

**M709 · Published GP / remote attack aim / reverse cone.** GP uses existing authorized published debug policy (one transient arena owner; AG authoring stays Studio-only). Remote attack aim is cosmetic, bounded and applied by the existing pose pipeline. Reverse gait only within ±10° of opposite live attack heading; other travel stays forward gait. Native Studio/mobile/two-client acceptance NOT_RUN.

**M721 · Demand animation prewarm / cosmetic aim (offline; native NOT_RUN).** Replace global startup MNPC catalog prefetch with nearest FULL-demand profiles from the existing 4 Hz MNPC observer (including pending FULL rigs and pinned actors); one worker, batches of four, session asset-ID dedup, 15 s failure cooldown, discard departed demand between batches. No full-catalog world entry barrier; own character mesh/animation readiness and on-demand playback remain. Cosmetic AttackVisualAim retains 0.12 s rate limit, sends only after 0.15 stud / 0.35° delta or 0.5 s keepalive, new attack sends immediately; server suppresses redundant attribute writes. Authoritative melee/Bow aim, hit timing, player movement and replicated animation state untouched. Shadows and LOD animation deferred; manual combined decorative light via existing Fire Tuner/LOD, no automatic light merge. Native cold/warm, first fight, death, remote aim and bandwidth acceptance open. See `docs/workflows/M721_PRIORITY_PREWARM_RU.md`.

**M724 · Database-only character startup (offline; native NOT_RUN).** Database → Main → Character owns starting stats and explicit ready v2 Default / Studio admin assembly selection. HP edits the same level-1 row as Levels, progression starts at XP 0; existing XP/Gold and balance values preserved (baseDefense exposed at existing 0). Visual recipes no longer read/write/export test stats; historical SQLite rows retained, no gameplay fallback. Balance save and assembly Apply are independent; compact Database rows, inputs, filters and history. Studio/DEV new-character, existing-profile respawn and browser visual acceptance pending. Performance profiling follows; shadows and LOD animation remain deferred.

**M723 · Firefly authoring lifecycle (offline; native NOT_RUN).** Fire Tuner no longer keeps a deleted marker as authoritative. Explicit Create locates current Bone-owned marker, restores missing metadata/tag and enables it; repeated Create reuses it. Presets capture current normalized marker, including Enabled and LightEnabled; applying a Firefly profile resets omitted values to defaults (missing Enabled=true, LightEnabled=false). Selecting a preset with no orb removes only the Firefly marker, not unrelated effects. A distinct Remove Firefly action and selected-target hierarchy notifications support manual deletion/recreation, Undo and preset replacement; selecting a target remains read-only. Firefly preset processing is independent of Fire texture and Light creation; failures in other components are reported. Runtime retains its existing LOD scan/motion loop, one visible orb per Bone and recovers a missing local part. No new runtime scheduler, remote, light by default, or asset. Lua doubles exercise production authoring handlers and client lifecycle; actual Studio Edit/Play/DEV acceptance pending.

**M722 · Firefly light opt-in (offline; native NOT_RUN).** Fire Tuner → Firefly casts light defaults OFF for new and existing markers (missing `LightEnabled` is false) and old presets. Neon orb, motion, color and existing Firefly LOD remain. Edit preview and Runtime allocate a PointLight only for explicit true; switching OFF destroys it, ON restores the authored light parameters. Presets save the flag; runtime compiler and managed Bone-effect clone retain the original Attachment and attributes. No new frame loops, remotes or per-frame attribute reads in Runtime. Existing map lights, lantern attachments, VFX Low/High and Shadows stub unchanged. No automatic High opt-in. Studio/DEV visual and GPU timing NOT_RUN.

**M720 · World effects CPU (offline; native NOT_RUN).** `BoneFireController` aligns enabled static bone flames once on activation, then only on pose/profile invalidation; disabled or LOD-hidden sources release pose listeners and queue membership. One existing 30 Hz callback consumes dirty sources and enabled nonanchored/animated rigs (conservative fallback for poses without property signals), disconnects when empty. `BoneOrbController` caches authored motion/appearance and light handle on activation and attribute edits; hot path computes position only. Existing 32-orb cap, 1.25 s discovery, 30 Hz motion, distance profile, gameplay Enabled owner, colour debug semantics, lights and shadows unchanged. No extra frame loops or remotes. Shadows deferred; distant MNPC LOD is static geometry moving with entity, no skeleton/animation. Studio/DEV visual and actual CPU timing pending. See `docs/workflows/M717_WORLD_EFFECT_LOD_RU.md`.

**M719 · Lantern suspension rest sync (offline; native NOT_RUN).** Fire Tuner → Sync hanging lanterns: explicit Edit-only batch of LandscapePainter-owned sway-enabled tethered lanterns, same `LandscapeSuspensionPose` math as Runtime, saved model pivot and tether endpoints with Undo. No physics, extra cycles, light reparenting or LOD changes. Invalid/stale anchors skipped with diagnostics. Save → Scan → Runtime Build; newly authored lanterns need Sync again. See `docs/workflows/M717_WORLD_EFFECT_LOD_RU.md`. Owner deferred Shadows and animated LOD1; next optimization remains static/dynamic BoneFire and Firefly caching.

**M718 · Fire Tuner native lights (offline; native NOT_RUN).** PointLight / SpotLight / SurfaceLight on Bone or BasePart, read-only binding, explicit create/edit, shared controls plus Face/Angle, backward-compatible presets. Area SurfaceLight on Part uses nearest point of emitting face in existing WorldEffectLod; no new callbacks. Tuner-created Part lights transfer by unique named physical path during rig swap, ambiguity fails closed. Gameplay heat socket controls all authored native lights and creates fallback PointLight only if none authored. See `docs/workflows/M717_WORLD_EFFECT_LOD_RU.md`.

**M717 · World Effect LOD + Graphics (offline; native NOT_RUN).** LOD readiness → Light: независимые Light/Fire/Sway/Firefly 80/100/70/70 studs, общий ограниченный hysteresis; существующий settings/Studio preview/Runtime manifest. Один Enabled owner для мировых света/пламени совместно с actual composite gate и gameplay state, existing LOD readiness/observation, без нового frame callback. Graphics VFX Low/High (session, default High) только sway фонарей, Shadows stub. Свет остаётся на фонаре; объединение источников, тени и другие оптимизации не изменены. См. `docs/workflows/M717_WORLD_EFFECT_LOD_RU.md`.

**M716 · Gameplay Block Fire (offline; native NOT_RUN).** Campfire and house fireplace share the Fire Tuner native BlockFireProfile schema, two saved Workspace presets (open campfire / fireplace and under pot), shared texture ID. One reused emitter per source, lazy creation on ignition, no new frame loop. Gameplay switches profiles without restarting fuel; old Fire retired on gameplay socket registration in Play/Runtime. Light, fuel, cooking, smoke and steam unchanged; authoritative enabled attribute prevents LOD from resurrecting an extinguished flame. See `docs/workflows/M713_BLOCK_FIRE_RU.md`. Studio/DEV visual and cloud acceptance open.

**M715 · Fire Tuner normal authoring (offline; Studio NOT_RUN).** Restores selected-Bone Create Fire / Align / live controls. Removes bulk replacement and profile broadcast. Existing Block emitter is edited in place, including preset application. Explicit creation on a legacy socket retires only that socket’s old visual (Undo); published Image ID syntax is checked, no blocking cloud probe. Runtime contract unchanged.

**M714 · Block Fire texture validation (offline; Studio NOT_RUN).** M713 owner manually uploaded texture and saved ID; replacement rejected by untyped URI preload. Use an unparented Decal texture probe, always destroy it, report actual fetch status and preserve old Fire on failure. No upload, Runtime, LOD or effect changes. Actual cloud availability not verified. See `docs/workflows/M713_BLOCK_FIRE_RU.md`.

**M713 · Block Fire (offline implementation; Studio/DEV NOT_RUN).** Fire Tuner defaults to authored native ParticleEmitter on decorative torch Bones; shared published 32×32 mask, five-stage color/size/alpha curves, width/height/offset/motion controls and user presets. Explicit selected/bulk replacement removes old torch Fire after cloud texture preload; legacy controls collapsed at bottom. Existing BoneFireController handles world-up offset, existing rig transfer and composite LOD retain/control the same emitter. Runtime XML rejects temporary preview or duplicate Fire and checks emitter properties and published URI through compilation. Gameplay campfire/fireplace, light, orb and weapons unchanged. Requires explicit publication/approved Image ID, authoring Place save/rescan and Runtime acceptance. See `docs/workflows/M713_BLOCK_FIRE_RU.md`.

**M712 · Rear attack facing.** Supersedes M709 reverse cone: enter reversed Walk at travel/aim separation ≥135°, exit below 130°; existing gait state provides hysteresis. PC/mobile world travel and server hits unchanged. Both weapon types use one 135° moving torso limit; bounded joint offsets interpolate directly instead of wrapping through 180°. Native Studio/mobile/observer acceptance NOT_RUN.
