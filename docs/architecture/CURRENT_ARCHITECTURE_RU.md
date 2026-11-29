# game1 — действующая карта архитектуры

**M676 · Place Registry Collision Approval (offline; native NOT_RUN).** При допустимой приближённой коллизии Scan сохраняет возможность Sync. Общий Collision.Prepare строит detached Parts; до записи Studio возвращает предупреждение и одноразовый approval token, привязанный к Scan, фазе, ключам и геометрии. Warning toast показывает затронутые объекты и превышение XYZ; отклонение отменяет всю операцию без журнала/Undo, принятие повторно проверяет геометрию перед записью. Остальные ошибки остаются блокирующими; Instance Manager, Runtime и исходный Blueprint не изменены. Логику распознавания Transform Sync M675 не изменяли.

**M675 · Place Registry Transform Sync (offline; native NOT_RUN).** Для проверенного статического Location Asset с одним прямым visual MeshPart и отсутствующей/неактуальной Collision Blueprint v2 Scan предлагает отдельный Transform Sync при несовпадении визуального Size/позиции с capture anchor. Действие сохраняет MeshPart Size/CFrame, вычисляет pivot из исходного anchor с per-axis offset, меняет только WorldPivot/PivotOffset и пересоздаёт owned collision общим генератором. Model:GetScale не меняется. Групповой Sync исключает предложенные Transform Sync; отдельный Sync without pivot остаётся доступен. Сложная и внешняя геометрия не деформируется автоматически. Проверка Wedge исправляет world rotation и допускает только близкие к ортогональным оси с доказанной границей 0.02 studs; большой shear требует прежнего Instance Manager review. Scan показывает причину отказа. Scan token, журнал и Studio Undo используются как прежде. Runtime compiler сохраняет реальные MeshPart Size/CFrame и model pivot без новых полей манифеста. См. `docs/workflows/M675_PLACE_REGISTRY_TRANSFORM_SYNC_RU.md`.

**M673 · Gameplay atlas bootstrap hotfix (offline; native NOT_RUN).** M672 Studio: `HudIcons` blocked the entire client bootstrap on missing replicated `GameplayIconRegistry`; server created Character but camera never started. Atlas lookup/require is deferred to first sprite mount, no registry wait on the boot path. One temporary observer repairs mounted sprites after late replication; diagnostic text if unavailable, no duplicate atlas/old icon art. ID and generated registry untouched; verify checks source mapping, actual Rojo sourcemap and fresh Studio Play required. См. `docs/workflows/M673_GAMEPLAY_ATLAS_BOOTSTRAP_RU.md`.

**M669 · Test hotfixes: uniform HUD icons, independent automatic attack and aim, attack-only backpedal (offline; native NOT_RUN).** `HudIconArt` / `HudIcons` — единые пропорциональные GUI paths без EditableImage, emoji fallback и CDN для основных кнопок, контекстных дверей/замков, debug, настроек, оружия, редактора внешности и resource feedback. Языковой список использует буквенные коды; предметные портреты/буффы уже детерминированы и не меняются. При смерти цели автоприцел единожды выбирает ближайшую доступную живую damageable MNPC в существующем диапазоне захвата (прежняя LOS); ручная отмена/stream-out не запускают поиск. Автоатака независимо проверяет текущий AttackRadius каждые 100 ms только во включённом состоянии; центр цели, BowRangeGeometry для bow, кеш одной подходящей цели. Нет цели — только automatic repeat OFF, текущая анимация и ручной ввод не прерываются, захват камеры не сбрасывается. Backpedal исключительно пока AttackMovementActive жив в текущем attack timeline; иначе обычное camera-relative движение и поворот в сторону движения на PC/Mobile. Без новых scheduler/remotes/Options; native Studio/Published DEV открыты. См. `docs/workflows/M669_TEST_HOTFIXES_RU.md`.

**M668 · Runtime Appearance A/B + collapsed debug dock (offline; native NOT_RUN).** Новый AP доступен в Studio и авторизованном Published DEV PC/Mobile; без нового AM. DBG по умолчанию скрывает все debug launchers, повторное нажатие закрывает панели, активные режимы сохраняются. AP white Plastic / no atlas, restore выбранного типа или экземпляра, reset / restore all; source-aware LOD/face, событийный lifecycle и cleanup. Terrain/свет/частицы не меняются, кеш GPU не гарантированно выгружается. Native streaming/replication и реальное восстановление проверяются в DEV. См. `docs/workflows/M668_APPEARANCE_DEBUG_RU.md`.

**M667 · Hitbox Runtime Only (CODE_COMPLETE; native NOT_RUN).** Расчёт исходной mesh-геометрии физически перенесён из `src` в Studio Edit Plugin. Character — только полное покрытие компонентными bounds, MNPC — готовое FULL определение. Runtime сохраняет binding, bone-local frames, SAT/ray/headshot и spatial index. При отсутствующей/несовместимой записи отказ сборки без oracle/fallback; предыдущий Character сохраняется, MNPC не получает AI/боевую регистрацию. Реестр v2 не изменён: в базовом дампе 34 записи для 6 identities; это не подтверждает все варианты native assembly. Preflight проверяет наличие identity, точную сигнатуру проверяет Attach. Capture прежними AM actions, Rojo sync перед Play/Runtime build. Нативная приёмка M666 и M667 совместно отложена владельцем; измерения не проводятся. См. `docs/workflows/M667_HITBOX_RUNTIME_ONLY_RU.md`.

**M666 · Door as one interaction (offline; native NOT_RUN).** Door — единственная регистрируемая интеракция (`door_01_handle_inside_socket`, прежние Activation/USE/AIM и hinge сохранены). Padlock удалён из AM/RS action pool, обе его кости — неинтерактивные mount markers. `HouseDoorActions` задаёт единую серверную политику: закрыта без замка E открыть / F навесить при наличии mount, открыта E закрыть, заперта E снять замок с ключом через тот же проём, движется — нет действий. `HousePadlockService` сохраняет прежнее начальное состояние навесного замка и проверку ключа (заглушка), `HousePadlockVisuals` — оба опубликованных визуала. Не создавать prompts/USE/AIM или отдельный remote route для Padlock. Незарегистрированная дверь не активирует замок. Никакого fallback. Пользовательский JSON и generated registry не входят в патч; verify валидирует manifest и точную проекцию. В дампе r1 имеется только Door, миграция не нужна; если пользователь успел установить отдельный Padlock, удалить эту устаревшую запись в старом редакторе до установки, не создавать зоны автоматически. M665 identity/revision исправления сохранены. Studio Play/DEV/PC/Mobile и физические визуалы ещё не приняты.

**M664 · Socket Authoring UX (offline; native NOT_RUN).** В RS три состояния: выбранный ассет со списком Activation/Interaction, подготовка Install, отдельный редактор одного черновика. Plot read-only, local House/Custom создаётся отдельно; USE/AIM выбираются цветными кнопками и редактируются нативными инструментами Studio. AM показывает те же группы и статусы, размеры и технические предупреждения раскрываются по запросу. Общий `SocketVolumeFrames.Anchors` разрешает каноническую петлю через уникальный inside handle под её Bone в rigid DoorAssembly; копии root hinge на отдельных skinned mesh допустимы только в этой сборке. Остальные дубли недопустимы. Без изменения формата реестра, геометрии, механик или fallback. Нативная проверка редактора и runtime открыта.

**M663 · Plot Activation Ownership (offline; native NOT_RUN).** Plot Volume принадлежит конкретному участку, не типу дома: `group="$plot"` ссылается на существующий `Workspace.Plots/NN/plot_NN_volume`. Для дома принадлежность определяется каноническим `Plots/NN/Houses/<model>`, для Location Asset — явным предком Plot. Существующий Part задаёт мировые CFrame/Size без масштаба дома. Один Plot group на участок, локальные House/Custom группы остаются на корне/кости ассета. USE/AIM, визуал и механики M662 не меняются. AM/RS различают existing Plot и Local; нет nearest/fallback или копирования Plot geometry. Если ранее был создан локальный Plot, явно переназначить сокеты и удалить ненужную группу, автоматических догадок нет. Native Edit/Play/DEV и авторская настройка открыты. См. `docs/workflows/M661_M662_SOCKET_VOLUMES_SPEC_RU.md` §9.

**M656 · Client Performance Probe.** KBN-0035 P0: мобильный DEV regression (Galaxy A30, graphics 1 manual, первый 128-frame capture: 23.59 ms mean, 199.53 ms max; Game1Client и engine waits видны, GPU root cause не доказана). Общий `PerformanceProbe`: статические `Game1/…` MicroProfiler scopes в существующих синхронных callback, без нового scheduler. Studio / published debug ON; OFF возвращает исходные функции. `LD → Start capture / Stop capture` собирает ограниченные elapsed aggregates + heartbeat histogram и boundary scene counts даже без Runtime manifest; при наличии manifest сохраняет M624 LOD capture. Native overhead/Published verification NOT_RUN; никаких изменений LOD/физики/качества. См. `docs/workflows/M656_CLIENT_PERFORMANCE_PROBE_RU.md`.

**M655 · Global Published Debug.** `Options → Debug / TestPlace → Enable debug / test buttons`: одна глобальная галочка `debugUi.showPublishedControls`, независимо от Place ID, устройства, владельца и ранга. Все подключённые игроки опубликованного Place (включая compiled Runtime) при ON получают server-owned authorization; OFF не запускает опубликованные debug-сервисы и блокирует debug-вызовы. Studio и отдельные Studio-only инструменты GP/AG/Buffer сохраняют прежний контракт. Перед публичным релизом выключить debug: ON предоставляет тестовые полномочия всем игрокам. Миграция прежних PC/Mobile flags — OR, Place ID удаляется; default OFF для новой конфигурации. Нативная Published-приёмка открыта. Приоритет: диагностика регрессии GPU/CPU (владелец сообщил 25 → 125 ms GPU в покое), не снижение качества. Причина пока неизвестна. См. `docs/workflows/M655_GLOBAL_PUBLISHED_DEBUG_RU.md`.

**M654 · Animation Playback Reliability (KBN-0039-T07): CODE_COMPLETE, Published acceptance NOT_RUN.** Владелец M653: Character 11 components accepted / 125 boxes, 0 mesh reads, weapon-equipped → ready 8 ms; отдельное расследование 125/128 отложено по решению владельца до общей Runtime/Published приёмки. В Published при вставании после смерти наблюдается RestPose. M654: один существующий AnimationTrackCache/CharacterAnimationController, readiness Length > 0.01 перед Play, поздний Animator повторно обнаруживается на существующем PreAnimation, Death/Revive используют один терминальный latch, удержание до готовой locomotion с полной начальной весовой долей; prewarm не меняет playing track. Return-to-town curtain локально до следующего PreAnimation после Play или ограниченного fallback; старые RemoteEvent handoff привязаны к Model. Revive load timeout 8 s — явно degraded visual, не terminal success; Death сохраняет строгий terminal edge, при невозможности загрузить клип остаётся Dying и повторяет попытки. Нет изменения attack timeline, LOD, hitboxes, publish registry. Priority Animation Prewarm отложен до проверки. См. `docs/workflows/M654_ANIMATION_PLAYBACK_RELIABILITY_RU.md`.

**M653 · Character Hitbox Precompute (KBN-0039-T02/T03): CODE_COMPLETE, native capture open.** M652 Studio log: Gremlin, Guard, Warsmith accepted; 0 MNPC source reads in startup; Character 11 reads / ~5.6 s. M653: Characters → Combat hitboxes · Character components → Capture Character hitboxes · Studio. Detached canonical CharacterAssemblyBuilder + CharacterRigService placement, shared publication loader and authenticated Edit bridge; default assembly + one choice at a time (7 assemblies in current catalog), no Cartesian product. Same oracle per MeshPart, strict MeshId/scale/used-bone/head-plane signature; unpadded head union then single padding/min-axis, original body order, conservative broad radius. Capture compares composed bounds against whole oracle before import. Atomic scoped registry replacement preserves 4 MNPC rows and other archetypes. Runtime all-or-nothing component lookup before geometry; fallback retained for unsupported/mismatched variants. Real Character captures, native hitbox parity, latency/RAM and GP coverage NOT_RUN; no changes to damage, physics, animation, LOD. См. `docs/workflows/M653_CHARACTER_HITBOX_COMPONENTS_RU.md`.

**Актуальный статус · 28.11.2026 · M645 (после M644):** владелец подтвердил функциональную приёмку MNPC в обычной одиночной игре («да, всё работает»). Monster и NPC используют общий entity-first lifecycle; FULL / LOD1 / UNLOADED, красный статический dummy при отсутствии опубликованного LOD1, реальная выгрузка рига и восстановление боя приняты. M645 синхронизирует FULL-порог и гистерезис через `MnpcLodPolicy`, учитывает фактическую дальность оружия каждого игрока, сохраняет 5 s hold и gameplay pins; сервер держит риг, если он нужен хотя бы одному игроку. Options → MNPC LOD → Server rig demand (`mnpcDemand.enabled`, default OFF; включено при проверке). Настройки FULL 100 / Unload 200 / hysteresis 10 studs: выход FULL после 110, возврат до 90 при отсутствии боевых исключений. Никаких консольных команд для настройки.

**M646–M647 · Overhead UI Pool: функциональная приёмка владельцем подтверждена («все нормально»). T05 выполнена; полная ресурсная A05 и количественные замеры остаются NOT_RUN.** Общий `MnpcOverheadController`, FULL-ready реестр, отдельная policy, общий ленивый пул и rebind `HealthBarView`. 8 свободных GUI, TTL 5 с, не более 4 новых GUI за общий тик 0,1 с; активного hard cap нет. Старые два контроллера удалены. M647: late mesh bounds и защита от старых folder callbacks исправлены, профильные тесты актуализированы; Overhead функционально принят; после M648: Hitbox Precompute → Priority Animation Prewarm → Player Attack Sampler. Не возвращаться к MNPC без конкретного дефекта. Настоящие LOD1, строгая изоляция Animator двух клиентов, teleport/debug-range edge cases и количественный профиль остаются открытыми. A07 — NOT_RUN, A08 — PASS только для одиночного M645. Profiler/стресс-тесты, Incremental Studio Preview и Socket & Door до переработки взаимодействий отложены. См. `docs/workflows/M646_OVERHEAD_UI_POOL_RU.md` и `docs/workflows/M647_OVERHEAD_INTEGRATION_RU.md`.

**M648 · Character Creation Prewarm (KBN-0039-T05): CODE_COMPLETE.** Два реальных default preview имеют приоритет; дополнительные опубликованные компоненты прогреваются в фоне после bootstrap (до 24 уникальных публикаций, 20 с, один занятый слот). Один ограниченный серверный каталог типизированных MeshPart без скелетов и общий клиентский typed cache. Дополнительных сборок и блокировки экрана нет. Native Studio/DEV/Mobile и измерения NOT_RUN. Следующий этап после функциональной приёмки — Hitbox Precompute, затем Priority Animation Prewarm и Player Attack Sampler. См. `docs/workflows/M648_CHARACTER_ASSET_PREWARM_RU.md`.

**M649 · Hitbox Asset Contract & Geometry Lifetime (KBN-0039-T01): CODE_COMPLETE, миграция открыта.** Сессионные готовые bounds и версионированный server-only registry проверяются до EditableMesh; вершины и веса освобождаются после последнего расчёта. Studio-only capture фактического oracle и Control Center compiler v1, реестр пустой до настоящей миграции. SAT/headshot/AI/MNPC не изменены; native parity, coverage и performance NOT_RUN. Следующий этап M651 — authoring workflow, реальные записи и приёмка, затем удаление migration oracle после полного покрытия. M648 native acceptance отдельно открыта. См. `docs/workflows/M649_HITBOX_ASSET_CONTRACT_RU.md`.

**M650 · Near-first Asset Loading (KBN-0037-T03): CODE_COMPLETE, native acceptance open.** Владелец M649 подтвердил попадания, но снова наблюдал дальние объекты раньше ближнего забора. Сервер строит единый порядок шаблонов Location/House по минимальной дистанции до поверхности от enabled SpawnLocation; клиент сохраняет существующую очередь с кольцами 32 studs от персонажа и ждёт typed mesh/image fetch перед atomic commit. Общий `AssetMeshPreloader` перенесён из Character Creation (один кэш, 4 общих слота, 1 фоновый), все потребители мигрированы. 25 s deadline на staged bundle, 30 s grace для неизвестной/ожидаемой зависимости, 4 s после staging для отсутствующей заявки; активный ближний прогресс удерживает кольцо. Failure/timeout — диагностируемый native fallback, не подтверждённая готовность. Native replication/CDN/GPU и SurfaceAppearance packs не гарантируются. Без новых Heartbeat/remotes, изменения LOD-порогов, AI, коллизий или manifest. M651 — отложенный Hitbox Asset Pipeline; затем Priority Animation Prewarm, Player Attack Sampler. M648 native acceptance и M649 migration parity открыты. См. `docs/workflows/M650_NEAR_ASSET_LOADING_RU.md`.

**M651 · Hitbox Asset Pipeline (KBN-0039-T02): MNPC authoring CODE_COMPLETE, native migration open.** LOD Manager → MNPC → Capture all FULL hitboxes · Studio / отдельный Capture hitboxes. Существующий Edit bridge, отсоединённая сборка через MnpcEntityLifecycle, NPC equipment/animation root, Monster runtime bone root; общий свежий oracle и JSON roundtrip, без регистрации в бою, Workspace и Cloud writes. Контракт v2: отдельный asset key без размеров world AABB, canonical mesh-relative signature с реальным центром/up-axis RootCollider; session key прежний. Изменённые mesh/scale/pose/root center не совпадают. v1 captures требуют повторного захвата. Atomic merge, FULL fingerprint проверяется до/после, fallback не импортируется. Нативные модели не захвачены в контейнере; реестр пуст до действия владельца, coverage всех yaw/GP/rise и вариантов Character остаётся NOT_RUN. Runtime migration fallback сохраняется до подтверждённого покрытия; анимации, бой, физика и LOD не меняются. M652 — закрытие Character/фактического coverage и только затем удаление миграционного пути; Priority Animation Prewarm/Player Attack Sampler остаются в очереди. См. `docs/workflows/M651_HITBOX_ASSET_PIPELINE_RU.md`.

**M652 · Hitbox Cache Compatibility (KBN-0039-T02/T03): CODE_COMPLETE, native coverage open.** Свежий дамп `game1_diag_2026-11-28_17-27-55.zip` содержит 4 реальных v2 captures; лог Studio M651: 31 mesh read (14 guard, 5 gremlin, 1 warsmith, 11 Character), 3 asset mismatch, попадания/headshot/death подтверждены владельцем и логом. Один владелец compact session/asset definitions, session key не зависит от world AABB RootCollider; структура, MeshId, scale и bone mapping строго совпадают, frame tolerance 2 единицы v2 quantization (0.0002), root center меняет только консервативный broad radius. Неоднозначные/несовместимые записи отклоняются с причиной. Registry v2 и 4 записи не изменены. Native parity NOT_RUN; Runtime oracle сохранён, Character capture и полное coverage остаются следующей задачей, не удалять fallback до приёмки. См. `docs/workflows/M652_HITBOX_CACHE_COMPATIBILITY_RU.md`.

**История M627–M645:** подробная последовательность и контракты сохранены в MNPC LOD Spec и отдельных milestone-отчётах. Следующие записи M635–M637 описывают исторические состояния, не текущие задачи.

**M635: Studio Edit capture из зарегистрированного FULL template и опубликованного idle KeyframeSequence; общий Monster/NPC контракт, weapon mount, точная авторская keyframe около phase 0.35, снимок mesh/texture IDs, rest/posed bone frames и root-relative transforms. Снимок привязан к FULL/equipment/idle fingerprint; атомарная запись, предыдущий снимок сохраняется при ошибке. Не native Animator benchmark, не FBX/UV/bake; Studio NOT_RUN, Runtime FULL. Следующий этап M636 — геометрия, skinning и объединение атласов из снимка.**

**M636: общий Studio Edit capture фактических posed vertices/triangles/corner UV через EditableMesh (все веса, bind guard), local color atlas body/equipment с SHA-проверкой, UV remap/padding, M634 decimation/FBX round-trip и M633 staging/Atlas Registry. Capture & bake UI, captured idle provenance и stale-idle guard. Нативная геометрия, UV/масштаб, Blender/Cloud/Studio не приняты; material/PBR/alpha и bridge limits описаны. Runtime FULL, A07 NOT_RUN. Далее M637 — Studio import/alignment verification и runtime asset contract.**

**M637: Studio Edit read-only import published Model; detached single static MeshPart, native Mesh ID and root-space alignment from immutable M636 FBX. Bidirectional vertex-set fit with 24 proper axis rotations, uniform scale, translation; ambiguous/mismatch fails closed. Revision-pinned geometry alignment metadata in shared registry, no new Cloud upload or Place mutation. UV/color/native visual acceptance and runtime asset export/client LOD still open; Runtime FULL, A07 NOT_RUN.** См. `docs/workflows/M637_MNPC_IMPORT_ALIGNMENT_RU.md`.


**Аудит по коду:** 2 ноября 2026, `game1_diag_2026-11-02_02-52-50.zip` (M188), с декомпозицией Python stores M189.
**Источник инженерных ограничений:** [`AGENTS.md`](../../AGENTS.md).
**Историческое обоснование:** [аудит 14 октября](../ARCHITECTURE_AUDIT_2026-10-14_RU.md). Его старые размеры файлов и список «следующих этапов» не актуальны.

## Текущий приоритет · Performance P0

**Исторический порядок M613 (актуальная очередь выше):** Решение владельца 27.11.2026 (M613): временно отложить новые измерения и общий Performance Profiler. Сначала точечный рефактор критических модулей по подтверждённым дефектам статического аудита. Профилирование и итоговая приёмка остаются открытыми; не требовать baseline как блокирующую предпосылку рефактора. M613 — [общий пул sampler NPC/Monster](../workflows/M613_ACTOR_SAMPLER_POOL_RU.md). M614: серверный Combat broad phase переведён на NativePartSpatialIndex (GetPartBoundsInBox по существующим RootCollider, без новых Parts/циклов); точные проверки и дальность лучей сохранены. 300 сравнений кандидатов с полным перебором в Lua mock; Studio/DEV и замеры открыты. Следующие потребители — LOD, AI и сокеты. [M615](../workflows/M615_ACTOR_AI_SCHEDULER_RU.md): общий ActorAIScheduler для Monster/NPC с очередью deadlines; интервалы 0,1 с, Aggro 0,3 с и существующие боевые события сохранены. Experimental Navigation, Rescue Routes, BlockedWait и все таймеры не изменены. M616: локальный PlayerSpatialIndex (XZ, ячейка 32 studs, один ленивый снимок на пакет scheduler; порядок GetPlayers и точные policy сохранены). 1200 сравнений с полным обходом в Lua-модели; NPC остаются retaliation-only. M617: opt-in Adaptive AI LOD (Options → AI Performance): активные 0,1 с; агрессивный Idle сохраняет дедлайн Aggro 0,3 с, пассивный Idle и закреплённый NPC дома — контроль 0,3–2 с, событийное пробуждение до 0,1 с. Глубокий сон агрессивных отложен до гарантированного обнаружения входа в Aggro без потери реакции; навигация и боевые решения неизменны. Далее ComputeAsync budget (Legacy/NPC); Studio/DEV и замеры открыты.

M618: Native Navigation Budget только для Legacy Monster и NPC: FIFO, 2 одновременных ComputeAsync и 8 стартов/с (Options → AI Performance; диапазоны 1–8 и 1–30). Experimental Navigation и Rescue Routes не участвуют. Результат применяется только в текущем шаге навигации после проверки актуальности, ожидание не считается физическим застреванием. Studio/DEV и измерения открыты. [M618](../workflows/M618_NAVIGATION_BUDGET_RU.md).

M619: Runtime LOD этап 1 — StaticPlacementIndex (BVH по 3D snapshot pivot и hide+hysteresis), LocationLodCandidates (локальная область + прежние desired/actual до выгрузки). Только реальные переходы сортируются; при равной дистанции — порядок manifest. Policy, интервалы, fallback, сборка, HouseVisualAdapter, Studio Preview, server physics и AI сохранены. Composite effects пока обслуживаются отдельным проходом; threshold queue, cache, incremental budget и Real Estate ещё открыты. Studio/DEV и замеры не выполнены. [ТЗ Runtime LOD](../workflows/RUNTIME_LOD_STREAMING_REFACTOR_SPEC_RU.md).

M620: Runtime LOD этап 2 — LodThresholdCache (запас до порогов ±h, смещение от последнего resolve, точные границы и смена камеры) и LodTransitionQueue (одна заявка на placement, отмена/замена, сортировка только при изменении приоритета). При неподвижной камере BVH и стабильные дистанции не пересчитываются; fallback/proxy/effects продолжают обслуживаться. Aging 8 ticks; тяжёлая просроченная Location-заявка может получить полный бюджет на чётном tick, нечётный сохраняет резерв House. Policy, интервал и визуальный контракт сохранены. Кэш готовности, порционная сборка, Real Estate и Studio/DEV/профиль открыты.

M621: Runtime LOD этап 3 — shared LodPrototypeCache по Instance identity/generation/variant/contract, event-driven readiness missing/incomplete/ready/invalid, две bounded retries, late cache folder/Ready, frozen metadata/bounds и FULL component map. LocationWorldStreamer продолжает работу при отсутствующем/позднем template folder; stale generations обновляют visual атомарно. HouseVisualAdapter использует shared readiness cache для LOD1 и rebuild при замене шаблона, остаётся отдельным distance adapter. M619–M621 code/oracle checks готов; incremental assembly budget, common House queue/index и Studio/DEV/профиль открыты. [ТЗ](../workflows/RUNTIME_LOD_STREAMING_REFACTOR_SPEC_RU.md).

M622: Runtime Location stage 4 — `LodAssemblyJob` / `LodRuntimeWork`: detached incremental assembly (single mesh, multipart LOD, composite FULL); 12 build + 8 cleanup operation groups/frame, separate atomic commit reservation up to 132 groups, 16 queue checks/category/frame, one active job (≤64 visual meshes), at most two retired bundles. Commit revalidates proxy identity/current CFrames, preserves previous visual until swap and keeps effects tied to actual. Desired/prototype generation/root changes cancel staging; cleanup is incremental. Old Location cost clamp removed. House keeps independent 8/tick reservation pending stage 5; Studio Preview multipart drains the same job synchronously. Counts are not a hard CPU deadline; native streaming, effect traversal and Studio/DEV/Mobile profiling remain acceptance items. T03/A03 open.

M623: Real Estate stage 5 — every house part is a record in the common static BVH, threshold cache, aging transition queue and `LodRuntimeWork`. House influence uses a conservative sphere around scaled snapshot bounds; exact policy remains `ResolveHouse` with surface distance and per-part hide/LOD1. FULL acquisition (`HouseMeshRequests`) has four combined in-flight/ready slots, 15 s retry, generation and moving-proxy identity checks; async completion cannot publish. Detached result enters the common job, old actual survives until atomic commit, failure or absent preferred prototype preserves old actual; cold missing LOD1 can fall back to FULL. Missing unpublished part LOD1 retains FULL→UNLOADED. Shared unload/retirement handles committed geometry. Discard of a stale raw async MeshPart is immediate (bounded by four slots), outside the staged assembly counters. Only active moving parts are followed each frame; lost proxy detaches the owned mesh and removes DoorRaycast binding, stream-in rebinds using current CFrame and appearance. Static active parts refresh proxy color/material during local observation. Server physics, manifest, sockets and authority unchanged. Lua mocked lifecycle and mixed spatial/async oracles; actual Studio/DEV/Mobile, House5 interactions/two-client and profiling remain NOT_RUN. Preview still synchronous; T03/A03 open.

M624: opt-in Runtime LOD diagnostics (authorized Studio/DEV debug dock, PC/mobile), bounded capture with heartbeat/callback elapsed, queue/desired→actual latency, local candidates, sorts/cache/async/work counters, peaks and client memory at boundaries; no telemetry or new scheduler. Studio Preview teardown now disconnects Workspace subscriptions, restores authored visibility and destroys local folder. Authoring assembly remains synchronous; composite/tagged passes are measured, not eliminated. Actual Studio/DEV/PC/Mobile, two-client and A/B acceptance NOT_RUN; T03/A03/A06 remain open. See docs/workflows/M624_RUNTIME_LOD_ACCEPTANCE_RU.md.

M625: `LocationCompositeEffects` replaces the periodic global composite pass with shared manifest-path prefix subscriptions (`ChildAdded/Removed`) and scoped root `DescendantAdded/Removing`. Initial discovery once per resident root; actual LOD commit/native detach controls cached effects, not desired. Hidden authored Enabled state is restored on show, stream-out and Stop; late descendants and replacement roots are handled. Compiled paths are static (runtime rename unsupported). Observable external Enabled=true while hidden is suppressed and retained; false writes indistinguishable from the local false cannot be observed without an authoritative separate state, so dynamic server-controlled effects are not newly opted in. No new Heartbeat/remotes/manifest changes; doors, rotors, House effects and tagged visual pass unchanged. Owner deferred incremental Studio Preview as optional tooling. Real Studio/DEV/physical Mobile and A/B acceptance remain NOT_RUN; T03/A03/A06 open.

M626 · Near-first Runtime LOD: после публикации M625 владелец подтвердил обычную работу без заметного ухудшения, но на слабом телефоне ближние ограждения догружались позже дальних домов. `LodLoadPriority` использует позицию HumanoidRootPart игрового персонажа (камера в меню/при отсутствии root), минимальную surface distance по authored bounds Location/House, кольца по 32 studs. Camera-based visibility/LOD thresholds и пространственный индекс не меняются. В общей очереди: unload отдельно, затем ближайшее кольцо, cold перед upgrade, aging только внутри класса и кольца. Ближайшее незавершённое кольцо ограничивает admission сборок даже при ещё отсутствующем template/proxy; 4 секунды без прогресса разрешают следующие кольца, поздний ассет остаётся приоритетным. При respawn/телепорте порядок обновляется без ожидания очередного 0,25 s sample; активная недопустимая сборка отменяется. Четыре async FULL slots и прежние бюджеты сохранены; при нехватке слотов для ближнего FULL разрешено освободить один готовый дальний detached result, не отменяя in-flight вызов. Без новых Heartbeat, массового PreloadAsync, remotes, изменений серверной физики, манифеста и Preview. Порядок управляет клиентской сборкой/публикацией и house FULL requests, а не гарантирует порядок native Roblox replication, CDN fetch или GPU render. Профилирование/стресс-тесты отложены по решению владельца; ближайшая практическая проверка — обычный вход в игру на слабом телефоне. T03/A03/A06 формально открыты.



M606a закрепляет обязательный цикл [KBN-0035–0039](../kanban/README.md#текущий-фокус--27112026--performance-review-m605). Это целевая архитектура оптимизации, не описание уже реализованных модулей. Новые механики отложены до приёмки цикла; исключения — блокирующие дефекты и необходимые для приёмки работы.

- **Диагностика:** единый контракт агрегированных измерений client/server, scopes MicroProfiler, ограниченная память и очистка. OFF по умолчанию без диагностических циклов, постоянных аллокаций и RPC; доступ только через действующий Debug-контракт. CPU/GPU/frame time, RAM и сеть не смешивать.
- **Пространственная инфраструктура:** общий алгоритм индекса, отдельные серверные и клиентские владельцы данных; статические placements и динамические существа обновляются по своим lifecycle. Broad phase не заменяет точную проверку и серверную авторизацию. Эквивалентность запросов сверять с полным перебором в тестах, не оставлять параллельный legacy runtime.
- **Клиент:** общий строгий бюджет sampler для NPC/Monster, native Bone RigidConstraint для жёсткой экипировки (M609, функционально принят, без follower), бюджет подготовки и сборки World Streaming, локальная выборка сокетов и кэш дверных мешей без периодического переключения CanQuery, ограниченный пул Overhead UI с cleanup. Сохранять позы, коллизии, точное наведение и правила видимости.
- **Сервер:** пространственный combat broad phase (melee, bow, headshot), общий планировщик AI с безопасным пробуждением и справедливым бюджетом ComputeAsync; авторитетный бой, агро, leash, blocked wait и rescue routes сохраняются. Экспериментальная навигация остаётся opt-in/OFF в опубликованном Runtime.
- **Asset pipeline:** версия готовых bone-local bounds привязана к mesh revision/rig/scale; предрасчёт в Control Center, миграция с parity и откатом, отсутствие скрытого fallback. Приоритетная загрузка уникальных клипов/ресурсов вместо массовой репликации вариантов внешности, с дедлайном, отменой и сохранением Death/DeathIdle.

Исключение владельца: M607 (KBN-0037-T02) первым; M613 — рефактор критических модулей до новых замеров, затем остальные задачи цикла. Не создавать отдельные глобальные циклы и индивидуальные несогласованные лимиты для каждого контроллера. Измерять каждый этап в одинаковых условиях; синхронно обновлять производителей/потребителей контрактов и доказательства приёмки в Kanban. Точные бюджеты и частоты утверждаются по измерениям. Подробные границы и критерии — в пяти спецификациях, статический аудит не означает подтверждённый выигрыш.

## M612 · Remote Player Attack

AttackPresentationState публикует серверный snapshot принятой атаки, AttackPresentationPhase определяет фазу, RemotePlayerAttackController подписывается на lifecycle удалённых персонажей. AttackUpperBodyComposer переиспользуется через независимые контексты и общий scheduler только активных атак. Локальное процедурное наведение остаётся локальным; урон и движение не меняются. Общий бюджет sampler и фактические замеры открыты в KBN-0037.

## M611 · Network Motion Owner

NetworkMotionOwnerCapture запускается только в авторизованном DEV при запросе наблюдателя, прекращает RenderStepped по завершении окна или таймауту. Существующий RemoteEvent передаёт один старт и один агрегированный отчёт цели; сервер проверяет отправителя, ID сессии, окно времени, конечные числовые поля. NetworkMotionCapture измеряет dt монотонными локальными часами; синхронизация окна остаётся по серверному времени.

## M610 · Network Motion diagnostics

NetworkMotionStatistics — ограниченный числовой агрегатор; NetworkMotionCapture — чтение одного NavigationRoot в согласованном окне времени; NetworkMotionDiagnosticService — авторизованная серверная сессия с cooldown и общим лимитом; NetworkMotionDiagnosticView — существующая Camera Debug панель, ручной запуск, вывод отчёта. Никаких постоянных измерительных циклов, изменений CFrame или потока координат. Общий Profiler продолжить после записи baseline.

## M609 · Equipment socket contract

`RigidEquipmentMount` восстанавливает прежнюю семантику: P — анимированная родительская Bone, L — authored CFrame сокета, R — поправка ориентации. Желаемая world-поза grip = P*L*R. Attachment1 имеет локальный frame grip*(L*R)^-1; Attachment0 — родительская Bone (для верхнего уровня identity Attachment на MeshPart). Вспомогательные Bone M608 и исключения из карт скелетов удалены. Weapon lookup возвращён к прежней области Visual; hair readiness использует rig_carrier. Timeline и аналитическая точка выпуска стрелы используют endpoint frame. Никакого покадрового follower. Владелец подтвердил работу M609 в Runtime и на физическом телефоне. Контракт принят для жёсткой экипировки; полная матрица регрессий и замеры CPU/Physics/frame time ещё открыты. Следующий этап — общий Performance Profiler. Не возвращать follower или вспомогательные Bone.

## M608 · Equipment socket contract (отклонённый эксперимент)

`RigidEquipmentMount` создаёт и переиспользует маркированную identity Bone под каноническим сокетом. RigidConstraint связывает дочернюю Bone и скорректированный grip. Вспомогательная Bone не участвует в картах композиции/сравнении NPC-скелетов; bow release использует исходную animated Bone. Timeline использует joint frame при явном семплировании. Не меняются корневая физика, число constraints, исходные FBX и публикации. M607 и M608 не прошли визуальную приёмку; M608 удалён в M609.

## M607 · Equipment mounting (исходный контракт)

`RigidEquipmentMount` — общий контракт hair/weapon, `BoneModelMount` — только статическое выравнивание. `CharacterAssemblyBuilder` и `WeaponEquipService` создают по одному RigidConstraint на предмет; NPC используют EquipVisual. Составные части свариваются внутри предмета; без коллизий, touch/query, с Massless и низким RootPriority. Нет runtime-перемещения предметов по кадрам. Timeline WorldModel отдельно применяет уравнение joint при явном семплировании позы. Нативное следование и стоимость Physics требуют приёмки на физическом телефоне.

## M605 · HUD / Animation readiness

`HudButtonTheme` — общая подложка Wallet и touch controls; `HudSvgIcons` — единый кэш SVG raster payload для House и Mobile (перенесён из HouseInteractionStateIcons). `MobileLayout` сохраняет масштаб CoreUISafeInsets, мобильные combat/weapon слои имеют общий физический правый DeviceSafeInsets край. `WorldAnimationPreloader` — один клиентский content fetch без per-actor Animator, `CharacterAnimationController.WaitForPrewarm` наблюдает существующий cache job, `CharacterCreationController` владеет curtain и отменой. Death оставляет серверный track owner и terminal hold, а клиентский compositor освобождает sampler до записи позы.

## M602 · Camera-relative backpedal

`MovementController` — единый владелец world-space travel и reversed gait для PC и touch. Удалена root-relative/RMB ветка; `cameraRelativeDirection` использует текущую камеру, `cameraForwardDirection` задаёт facing при backpedal, существующие explicit facing locks сохраняют приоритет. Новых контроллеров и RPC нет.

## M601 · Weapon corner / binding

`WeaponSelectionController` отделяет мобильный DeviceSafeInsets от desktop. `MobileWeaponSlots` измеряет CoreUISafeInsets через GuiService и использует общий MobileLayout; остальные HUD не перемещаются. Database JSON остаётся источником binding, BalanceRegistry — его проекцией. `WeaponEquipService` и серверная авторизация не меняются.

## M599 · Mobile debug and equipment shortcuts

`DebugDockProfile` разделяет наборы launcher и используется bootstrap и layout. `MobileWeaponQuickSelect` владеет жизненным циклом touch slots; `WeaponSlotCatalog` выбирает slug из серверного каталога. `WeaponSelectionController` остаётся владельцем RPC, mobile ветка возвращается до создания desktop picker. Серверные границы не изменены.

## M598 · Mobile HUD geometry

`MobileLayout` вычисляет пропорции и полярные координаты Skill относительно Attack, а также фактические границы контекстной области. `HudCornerLayout` задаёт единый footprint Settings / Debug; `StudioDebugDock` учитывает размер weapon grid на touch. Ввод и RPC M597 неизменны.

## M597 · Mobile action routing

`AttackRepeatInput` хранит источники удержания и автоматический режим; `AttackController` использует существующий RenderStepped и timeline lock. `MovementController` владеет jump hold, ground sensor и импульсом. `MobileActionRegistry` регистрирует UI action surfaces, `MobileActionTouches` хранит независимые пальцы и отличает tap от drag; `MobileInputController` единственный маршрутизатор камеры/джойстика. `MobileLayout` задаёт shared safe-area контракт, `MobileControlsView`/`MobileWeaponSlots`/`SettingsLauncherView` только рисуют UI. `WeaponSelectionController` по-прежнему единственный клиентский владелец DEV equip RPC. [M597](../workflows/M597_MOBILE_HOLD_HUD_RU.md).

## M596 · Character Roster

`CharacterCreationGateway` владеет стадиями и общей блокировкой запросов; `CharacterRosterGateway` управляет списком/выбором/удалением. `CharacterProfileRoster` — чистые операции над схемой v2, `CharacterCreationProfileStore` — миграция, CAS UpdateAsync и выбранная запись. `CharacterProgressionService` по-прежнему работает с `Profiles.Get(player)`, теперь это выбранный ID. `CharacterRosterView` отвечает за UI выбора, `CharacterCreationController` — за RPC, epoch и превью. Отдельных циклов нет. [M596](../workflows/M596_CHARACTER_ROSTER_RU.md).

## Слои и направления зависимостей

```text
Blender/FBX, atlas files
      ↓
system/asset-manager/ + system/control-center/{api,services,stores,real_estate}
      ↓          ↘ Open Cloud / local Host Agent / SQLite
assets/manifests + src/shared registry exports
      ↓
system/studio-plugin/ modules  →  Studio templates / placed models
      ↓
src/shared {contracts, policies, calculations, registries}
      ↙                                        ↘
src/server {authority, actors, house, combat}   src/client {input, presentation, debug}
```

Studio Plugin/Host Agent — **authoring plane**, не клиентский игровой runtime. Реплицируемые RemoteEvents не становятся источником истины о положении, владении предметом или уроне.

## Фактически выделенные компоненты

| Направление | Текущая граница | Проверено в исходниках |
| --- | --- | --- |
| Server bootstrap | `src/server/bootstrap/ServiceCatalog.luau`, `ServiceBootstrap.luau` | Список критичных/необязательных сервисов, dependencies, startup health; `init.server.luau` — тонкий entrypoint |
| HTTP Agent | `system/control-center/host_agent.py`, `api/read_dispatch.py`, `api/write_dispatch.py` | Роутинг вынесен; конструирование stores и dependency wiring всё ещё централизованы |
| Monster runtime | `src/server/monster/MonsterSpawnerService.luau`, `MonsterAIService.luau` и узкие modules | Population/AI/navigation/attack/lifecycle выделены; их не следует собирать обратно в один сервис |
| Combat | `src/server/combat/AttackService.luau`, `EntityHitboxService.luau`, spatial/session modules | Server authority, attack session и hitbox geometry разделены частично |
| Studio Bridge | `system/studio-plugin/Game1Bridge.server.luau`, `modules/Studio*` | Команды, Timeline, scene placement, Real Estate и validation разделены |
| Real Estate | `system/control-center/real_estate/{store,contracts,studio_sync,jobs,...}.py`, StudioRealEstate* | Авторинг и mesh revisions отдельно от sync; `store.py` всё ещё крупный |
| FBX | `system/asset-manager/model_publication.py`, `bone_weight_survival.py` | Общая подготовка скиннинга; независимо от ассетной категории, включая проверку покрытия вершин |
| Atlas | Registry + consumers Location/Real Estate | Shared Image ID у варианта; legacy inheritance поддерживается для существующих записей |
| Characters (M189, R3) | `character_store.py` + `character_core/{archetype_contract,model_workflow,registry_export}.py` | Основной фасад удерживает SQL access, stats/active identity; регистрация/публикация FBX и runtime export отделены; текущие API и ID не менялись |
| Monster/NPC Animations (M189, R3) | `monster_animation_store.py` + `monster_animation_core/{schema,bindings,publication}.py` | Схема/миграции, mutation привязок, публикация отделены от scan/read/export; Character Animations (`animation_core/`) не затронут |
| Verification (M164–M171) | `system/verify/verify.py` → `system/verify/validators/` | Вынесены source-only, project layout, Monster registry/spawn, Actor runtime и Combat Contact/Headshot, Character, Animation, Weapon, Studio Debug, Death, Attack Timeline и Rojo/Animation Speed tooling, Location/Deco/Environment/Texture Sync (M169), Combat foundation/Hitbox/Studio Character Bridge/registered attack clips (M170). `verify.py` содержит только orchestration; M171 устранил пропуск ошибок M54/M55/M128 при расчёте exit code. R2 завершён |
| House runtime | `HouseSocketContract`, `HouseElevatorPolicy`, `HouseSocketService`, `HouseDoorService`, `HousePadlockService`, клиентский Prompt, Studio debug | USE/AIM, модельный pivot двери, server authorization; детальнее в [ТЗ](../spec/CURRENT_PROJECT_SPEC_RU.md) |

## M594 · навигация и авторинг (сверка 27.11.2026)

| Ответственность | Источник / модули | Граница |
| --- | --- | --- |
| Баланс и общие эффекты | `config/balance/gameplay.json` → `BalanceRegistry` → `Balance.Skill` | Database Main; Buffer и HUD не содержат независимых численных параметров |
| Spawn Zones | `StudioMonsterSpawnAuthoring` / `game-balance.js` → `monster_spawn_store.py` → `assets/manifests/monster-spawns.json` → `MonsterSpawnRegistry` | Studio создаёт, перемещает, удаляет; браузер меняет параметры существующей записи через revision-guarded API; маркеры не источник runtime |
| Pursuit policy | `MonsterDeathChasePolicy` → AI, experimental navigation, ranged retreat | Death Chase и Home Leash взаимоисключающие; territory optional; калибровка отдельно |
| Navigation dispatch | `MonsterNavigationDispatch` → `MonsterExperimentalNavigation` либо `MonsterChaseNavigation` | Studio A/B; опубликованный Runtime opt-in (enabled + runtimeEnabled, default OFF); Legacy и NPC сохранены; боевой таймлайн отдельно |
| Recovery geometry | `MonsterRecoveryGeometry` | Верхний/нижний луч, выход через пятки + основной луч, локальный обход и физический подъём; нет резервных sweep для щелей |
| Blocked pursuit M591 | `MonsterExperimentalNavigation` → `MonsterBlockedPursuit`, `MonsterBlockedRetreatGeometry`, `MonsterNavigationSpeed`; `MonsterNavigationDispatch` → AI/Presentation | Отступление/ожидание после NoAccessiblePlan, один владелец движения, ожидание запускает таймеры, геометрия отдельно; Options → GameOptions → Config; множители движения/анимации без перемножения, M592: максимальная дальность лука из Balance.Weapons с боевыми ограничениями, независимо от экипировки цели. |
| Blocked wait combat M594 | `MonsterTargetPolicy` → `MonsterBlockedPursuit.IsWaiting`; `MonsterAIService.onDamaged` → `MonsterNavigationDispatch.NotifyDamage` → `MonsterBlockedPursuit` | Ожидание не запрещает обычную атаку; проверка цели/LOS сохраняется; событие урона от текущей цели или приближение будит навигацию без фонового поиска. Активная навигация и отдельная политика специальных действий сохраняются. |
| Rescue graph | `StudioRescueRoutes` → Place `Game1RescueRoutes` → `MonsterRescueGraph`; `rescue_route_store.py` → manifest | Place — источник координат графа; Database — зеркало; M590: Graph оркестрирует Topology → Routes → Entries → Paths → Exits; Connections — отдельные переходы только от свободных концов целой линии, с перепадом высоты ≤ Options routeConnectionHeight (2 studs по умолчанию), Sampling — 20/4 по длине линии; Segments — геометрия, Queries — per-search кэш и observer; Geometry — физика. Приоритет маршрута по цели, выхода внутри линии по высоте; каталог только метаданные |
| Trace | `MonsterNavigationTrace` | Studio Server Output, опциональный фильтр; без дополнительных кастов |
| Debug bootstrap | `ServiceCatalog` / `init.client` → `PublishedDebugAccess` | GP/AG/Buffer только Studio (compiled Draft только при Start in Hub), прочие debug в Studio или при глобальном `debugUi.showPublishedControls` (M655, любой published Place включая compiled Runtime); при OFF в published исключены до require/start. Shared test contracts сохраняются. |
| Search cost M593 | `MonsterRescueSampling`, `MonsterExperimentalNavigation` | Свободная проекция без сетки, отсев линий вне радиуса, ожидание без callback/повторной записи таймера; остальное под профилированием. |

[Полный контракт и открытые проверки](../workflows/M570_GAMEPLAY_INFRASTRUCTURE_RU.md). Не объединять authoring, боевые решения, политику преследования и граф в один сервис. Производительность и физика эксперимента требуют измерений.

## M541 · gameplay test / прогрессия (сверка 26.11.2026)

| Ответственность | Модуль / поток | Граница |
| --- | --- | --- |
| Баланс | `config/balance/gameplay.json` → `BalanceRegistry` → `Balance` | Общий источник XP, порогов, экипировки, monster stats; не менять формулы ради стенда |
| Размещение | `GameplayWorldHuntingPlan` → `GameplayTestLayout` | Данные охотничьих карманов отделены от построения площадок; 6 зон + 2 calibration annexes |
| Жизненный цикл | `GameplayTestService`, `GameplayTestPanels`, `GameplayTestLoadout` | Один Studio-владелец; enter/exit/respawn, server checks, stock selection; временные данные отдельно от профиля |
| Награды | `ActorDamageSignals` → `CharacterProgressionService` | Сервер выбирает обычную ветку либо GP Reward; GP-событие никогда не проваливается в профиль |
| Проекция | `CharacterProgressionView.Publish` → `CharacterStatsService.SetProgressionLevel` | Общая функция отображения XP/Gold/уровня и пересчёта HP; не writer профиля |
| Hub | `GameplayTestService` → `GameplayTestHubRunMultiplier` → клиентское движение/анимация | Сервер определяет границы, клиент применяет ×3; не постоянный RunSpeed и не полная серверная проверка перемещения |
| Авторинг | `OptionsStore` → `options.json` → `GameOptionsRegistry` | `debugUi.startInHub` — boolean, default false; в обычном Studio ручной Hub доступен; в compiled Draft Studio GP/AG/Buffer только при Start in Hub |
| Design | `KanbanStore` + KBN-0031, SVG UI | Продуктовый план и ссылки на иллюстрации, не источник runtime-спавнов; ревизии/SHA/история сохраняются |

См. [M541 workflow](../workflows/M541_HUB_WORLD_PROGRESSION_RU.md). Исторические размеры модулей и карта архитектуры M189/M439 ниже не являются новым сквозным аудитом. Studio/Android-приёмка остаётся открытой.

## M439 · актуальная схема World LOD и House Mechanics

| Владелец | Фактические компоненты | Правило |
|---|---|---|
| Source registrations | `services/location_lod_resource.py`, Atlas Registry, Real Estate stores | Asset ID/SHA/slug/revision принадлежат своим Stores, не клиенту |
| LOD profiles | `services/location_streaming_config.py`, `services/house_part_distances.py`, `services/house_runtime_profile.py` | Дистанции на каждый ассет/House part; общие только hysteresis и native Workspace profile |
| Studio Preview | `services/lod_studio_preview.py` → `StudioLodPreviewContract` → Studio Bridge → `StudioLodPreviewAdapter` | Preview schemaVersion=2, сохранённые изменения приходят в Play без Runtime rebuild |
| Runtime Build | `services/location_runtime_build.py`, `LocationRuntimeManifestContract`, `LocationLodTemplateService` | Offline `.rbxlx` + backup + marker, `publishAllowed=false` |
| Client visuals | `LocationWorldStreamer`, `HouseVisualAdapter`, `LocationCompositeVisual` | Визуалы локальные, серверные коллизии остаются в мире |
| House interactions | `HouseSocketContract`, `HouseSocketService`, `HouseDoorService`, `HouseElevatorService`, `HouseFireplaceService` | Server-owned actions/timers, клиент только визуал и ввод |
| Mechanics docs | `mechanics/catalog.py`, `mechanics/house.py`, `api/mechanics.py` | Read-only source allowlist; `cooking_pot_socket` — вложенная точка модели котла |
| Development Kanban | `kanban_store.py`, `docs/kanban/cards`, `specs`, `history` | SHA256+revision+history атомарны; приёмку Studio не синтезировать |

Эта таблица проверена по проектным файлам на срезе M438a; ей **не** присваивается статус Studio Play/полевого теста. См. [актуальный Kanban](../kanban/STATUS_2026-11-22_M439.md).

## M449 · единый контракт радиусов сокетов

`OptionsStore` — единственный writer постоянных `socketRanges` (`options.json` → `GameOptionsRegistry`). `HouseSocketContract` и `CampfireSocketContract` применяют их к серверному USE и клиентскому AIM через существующие сервисы; HS Studio Debug использует только временные атрибуты игрока. В Mechanics остаются тайминги и эффекты камина/костра, но не редактируемые диапазоны взаимодействия. См. [M449](../workflows/SOCKET_RANGES_OPTIONS_M449_RU.md).

## Опасные устаревшие предположения

- **Не считать** `StudioRealEstateSocketRecovery` действующим механизмом: M133 описывает удалённый в M153 workaround. Текущий Studio Bridge проверяет фактические Bones.
- **Не считать** `M146` текущими клавишами: единая `F`-подсказка заменена более поздними M155/M159/M161 правилами.
- **Не считать** AIM зоной курсора на экране: после M161 луч идёт из центра прицела, проверяется occlusion. Старые описания M160 — снимок предыдущей реализации.
- **Не считать** `TextureID` у каждого потребителя отдельной независимой публикацией: M125/M162 используют Atlas Registry и адаптеры наследования.
- **Не делать** реставрацию автора в Studio при потере костей и не вводить компенсационное масштабирование Model без сравнения Blender/FBX/Roblox.
- **Не обобщать** «завершено» на всё MMO: в коде есть placeholder chest/lock/key, а опубликованные ID и приватные данные вне dump не переоцениваются.

## Зоны ответственности, ещё требующие декомпозиции

Текущие размеры: `verify.py` **~187 строк после M171** (2986 до M164), `MovementDebugController` ~1009, `TestLoadoutController` ~987, `monster_animation_store.py` 469 после M189 (946 ранее), `real_estate/store.py` 822, `character_store.py` 250 после M189 (834 ранее), `location_asset_store.py` 691 строк. **Размер лишь триггер аудита, не доказательство неправильных границ.** Для каждого этапа нужен анализ read/write ownership, API и тестов.

- Python stores: хранение + публикационный workflow + совместимость legacy/manifest могут смешиваться; выносить через service/repository с сохранением внешних методов.
- Клиентские debug UI: повторяющиеся элементы и управление inputs, но не выносить gameplay ownership из server.
- NPC на monster-инфраструктуре: это существующая внутренняя совместимость, не контракт будущего `Actor` API.
- `HouseSocketService` и большой debug controller: дополнительно распределять state, eligibility, effect и UI при росте функционала.
- `verify.py`: M164–M170 вынесли 23 валидатора (source-only, project layout, Monster, Actor runtime, Combat Contact/Headshot, Character, Animation, Weapon, Studio Debug, Death, Attack Timeline и authoring tooling, Location authoring, Location Assets, Deco Studio, shared texture variants, environment bounce, published texture sync, categories). Фасад уже стал тонким координатором; дальнейшего дробления ради количества строк не требуется. В M171 устранён дефект прежнего CLI: M54/M55/M128 теперь учитываются единственной проверкой `if errors`; при ошибке код завершения `1`, при успехе `0`. Подтверждено независимыми end-to-end тестами. R2 закрыт; сохранять CLI и регрессионные тесты при будущих изменениях.

## Статус первоначального рефакторинга

M85–M105 **реализовали** значительную декомпозицию bootstrap, Host Agent, Monster lifecycle, Combat/Hitbox и Bridge. До M162 появились другие доменные модули. Старый текст `Planned decomposition (not yet implemented)` в AGENTS был устаревшим. Нынешний список и последовательность с критериями — [REFACTOR_ROADMAP_RU.md](REFACTOR_ROADMAP_RU.md).

## Порядок обновления этой карты

При изменении сервиса, store, контрактов Remote или schema обновлять: (1) текущую карту/ТЗ, (2) область проверки и ограничения, (3) исторический milestone-отчёт при крупном изменении. Не переписывать задним числом старые выводы. Наличие README или unit test не равно авторскому подтверждению Studio runtime.


### M203 · Атласы и потребители

Real Estate и Location Assets не владеют Image Asset и не публикуют его сами. Варианты и исходники принадлежат Atlas Registry; в `texture_atlas_bindings` — только ссылки `consumer_type/consumer_id → variant_id`. M203 удаляет исторические owner-ссылки/retained-slug механизм миграцией двух баз. Проекции `textureAssetId` в runtime реестрах не являются ownership. Weapon/Monster/NPC texture slots пока отдельный старый контур — не приписывать его к этому контракту без миграции. Подробнее: `docs/workflows/ATLAS_INDEPENDENCE_M203_RU.md`.

### M216: безопасность синхронизации Location Assets

`DecoPlacedAssetSync.RefreshIds` — исключительно редакторская замена двух Image ID
свойств на существующих MeshPart для **одного** `Game1DecoAssetSlug`, плюс
метаданные Model Asset reference. Обновление самой FBX-геометрии/физики не входит
в Sync Studio. `StudioDecoSyncCommands` принимает только schemaVersion=3, Host
Agent валидирует target slug и сохраняет append-only журнал изменений ID через
`LocationAssetSyncHistory`; общий Atlas Republish не запускает Studio Sync.
См. `docs/workflows/LOCATION_ASSETS_SAFE_ID_SYNC_M216_RU.md`.

### M217: постоянный аудит замен всех ассетов

`MySqlAssetReplacementAudit` — единственный writer нормализованных audit-таблиц
MySQL 8.4. `SqliteAssetAuditImporter` проецирует store-owned publication tables
в общий журнал без изменения SQLite. `LocationAssetSyncHistory` отдельно
координирует Studio WAL и per-instance результат (`instanceId`, path, old/new
IDs). Ошибка MySQL блокирует audit-sensitive publish/delete/Sync, но не запуск
остальных Host Agent сервисов. См.
`docs/workflows/ASSET_REPLACEMENT_AUDIT_M217_RU.md`.


## M447 · Граница авторского хранения и runtime state (23.11.2026)

[Матрица всех Mechanic-карт и их долгов](../workflows/MECHANICS_RUNTIME_GAPS_M447_RU.md) уточняет ownership без изменения кода: Project Stores/генераторы (`OptionsStore`, `mechanics.settings`, реестры и spawn manifests) владеют **authoring**; серверные `HouseFireplaceService`, `NpcSpawnerService`, `MonsterPopulationController`, `CharacterService` владеют **live session**; клиентские `InformativeWindowDock` и feedback-контроллеры владеют только представлением. Наличие первого слоя не означает DataStore для второго. Будущий persistent world/player adapter должен быть отдельной ответственностью, с безопасным восстановлением при новом Server/Streaming/re-register, без копирования save-кода в каждый service. Studio Play и compiled Runtime Build acceptance остаются открытыми.

## M533 · Направленные статусы

`MonsterTargetPolicy.CanBeginTargetedCast` проверяет допустимость, дальность и LOS до начала; `MonsterSkillCast` применяет зафиксированный навык без повторной hit-геометрии, сохраняя life/isolation/serial guards. `SkillEffects` остаётся владельцем длительности и модификаторов. `CharacterAnimationController` использует существующий cache и social resolver для stun, `AttackController` завершает aim/movement presentation, `StatusEffectVisuals` владеет локальным attachment и VFX. Схема Database и Remote-контракты не меняются. См. M533 workflow.

## M600 · House interaction presentation

HouseSocketService реплицирует состояния и проверяет действие/дистанцию. HouseSocketPromptController использует прежний 10 Hz цикл; DoorInteractionRaycast связывает runtime proxy с визуальным мешем через HouseVisualAdapter. Вне USE-зоны луч не запускается. HudSvgIcons кэширует растеризованные SVG на клиенте. NpcDisplayNameFormatter работает только на границе UI.


**M638: владелец утвердил red dummy при отсутствии LOD1. Общий клиентский Runtime FULL / LOD1 / UNLOADED для Monster и NPC, runtime registry с M637 identity/alignment, красный статический Part без collide/query/touch/Animator, native weld к root, замена verified mesh после async readiness. Hysteresis, player distance, combat pin, local visibility/effects, attack sampler binding и overhead gate; existing world Heartbeat, отдельная capped MNPC lane. Реплицированный native FULL маскируется, но не гарантирует прекращение Animator; M632 остаётся Studio-only OFF, production shell-only/demand, strict native isolation и A07 NOT_RUN. Реальные LOD1 не блокируют продолжение. См. M638_MNPC_RUNTIME_LOD_RU.md.**

**M639–M645 · действующий runtime contract:** общий opt-in Runtime demand (Options → MNPC LOD → Server rig demand, `mnpcDemand.enabled`, default OFF с M640) заменяет Studio-only M632 pilot. Оба спавнера допускают initial shell-only после квалификации ранее готового FULL того же типа/шаблона; обычный первый spawn, GP/rise и неподдержанные конфигурации сохраняют прежний путь. M645: общий `MnpcLodPolicy.Resolve` и фактический AttackRadius каждого игрока для клиентского LOD и server demand; FULL exit F+h, enter F−h, без отдельных prewarm/release margins и глобального debug reach. Сервер сохраняет риг при потребности хотя бы одного игрока или активном gameplay pin; hold 5 s, near-first admission, placeholder до ready/full. Код server demand доступен в опубликованном Runtime; одиночное восстановление и бой приняты владельцем после M645 (A08 PASS). Телепорт и строгая изоляция реплицированного Animator при нескольких игроках не подтверждены; полная A07/T08 остаётся открытой. Без opt-in действует M638 visual LOD. Реальные LOD1 не обязательны. См. M639_MNPC_RUNTIME_DEMAND_RU.md.

## M659 · Spatial Socket Activation

Один событийный клиентский SocketSpatialRegistry для E/F и Fire HUD; SpatialEnvelopeGrid — mutable XZ broadphase, точная 3D USE/AIM и серверная авторизация сохранены. Статические frames кешируются; двери используют консервативные bounds. Группы локальны клиенту; chimney остаётся fuel-bound ambient. M660 — отдельная ревизия (500 ms / 2 studs, player root, без камеры), реализовано в M660. Полный контракт, ограничения и цепочки зависимостей: `docs/workflows/M659_M660_SPATIAL_RUNTIME_SPEC_RU.md`.

## M660 · актуальный контракт

**M660 · LOD Runtime Optimization — CODE_COMPLETE, native acceptance NOT_RUN.** Location/Studio/tagged distance LOD uses CharacterSpatialRoot (custom root or HRP), no camera. Options → Static World LOD: `intervalMs` 500 (50–5000), `movementStuds` 2 (0–100, zero still skips exactly stationary). Gate accumulates 3D movement from last accepted sample. Initial/root swap/replicated warp and large discontinuity force observation. Static BVH 16-stud conservative envelope; cached threshold proof; dirty readiness/retry/cold sets and pending budget independent of gate. One shared path trie, cached house proxies, CFrame/appearance/door-motion events and bounded settling; no idle resident sweep. Queue ages by elapsed seconds (2 s), distance validity at accepted observation origin. MNPC and native Roblox streaming/render unchanged. See `docs/workflows/M659_M660_SPATIAL_RUNTIME_SPEC_RU.md`.
