# game1

## Актуальная база · M817u · 16.12.2026

Дамп `game1_diag_2026-12-14_20-10-23.zip` подтверждает M817e в исходниках и манифесте сокетов (revision 19). M817f — индивидуальный масштаб камина и компактный World Interaction → Sockets; код и offline-проверки, Studio/Published Runtime NOT_RUN. [Контракт и приёмка M817f](docs/workflows/M817F_FIREPLACE_SCALES_SOCKETS_RU.md) · [KBN-0050](docs/kanban/specs/KBN-0050.md).

- M817u: Studio Sync / Real Estate скелетные door/windows: устранена ложная проверка `MeshPart.Size` против FBX v3 authored AABB при построении hinge-collision boxes. Размер и направление коллизий берутся из прежних `hingeBounds`; масштаб проверяется по расположению импортированных root Bone относительно исходных `matrixLocal` и общего `house_armature` pivot. Несовпадение Bone, отсутствие v3 bounds или некорректный scale по-прежнему блокируют Sync. No Collide не создаёт физические боксы. FBX, Model ID, Placement Bind, USE/AIM, анимация и Runtime без изменений. Требуется установка обновлённого Studio-плагина; native Studio Sync NOT_RUN.
- M817t: направление стандартных створок исправлено по нативному наблюдению L2 — ранее внутрь, теперь наружу (01 −135°, 02 +135° вместо +90°/−90°). Индивидуальные signed angles ±1–180° и скорость 0.1–5 с на каждый зарегистрированный сокет видны в отдельной секции **Asset Manager → Sockets → Real Estate → Shutter opening**, сохраняются через существующий SocketVolumeStore и требуют нового Play/актуального Rojo. Разные створки открываются без общего 0.45-секундного throttle даже одновременно; тот же hinge повторно не запускается во время собственного движения. Для дверей, сундуков, камина и других действий cooldown не изменён. FBX, веса, ID, Placement Bind, коллизии и USE/AIM не изменены. Offline PASS, Studio Play / Published Runtime NOT_RUN.
- M817s: M817r подтверждён владельцем для сундука. Дверь, сундук и ставни используют общий HouseHingeRig / клиентский active-only scheduler; сервер хранит подписанную метку времени и вращает только отдельные физические боксы. Дверь сохраняет E/F и замки. `window_NN_shutter_MM_socket` (NN 01–99, MM 01–02) — независимая интеракция E с House Activation и собственными USE/AIM; Sockets хранит signed angle ±1–180° и 0.1–5 с, defaults +90/-90° / 0.42 с. Нулевые веса двери/ставен автоматически относятся к неподвижному `rig_static`; для старой публикации нужен исходный FBX, без generated carrier. При mixed collidable mesh стационарная коллизия задаётся существующим Collision Blueprint, движущиеся Box — только по границам weighted vertices, без угадывания. Нативные skinned MeshParts исключены из статического Runtime LOD proxy. Studio Sync v5 сохраняет Placement Bind и меняет только managed rigs. Native Blender/Studio/Published Runtime для дверей и ставен NOT_RUN.
- M817r: жёсткие Location FBX с `*_hinge_socket` больше не получают веса ближайшей подвижной кости. Целиком неподвижный Mesh остаётся static; нулевые вершины смешанного меша получают только 100% на независимом техническом `rig_static` (один на rig, coverage через существующий rig_carrier). Авторские положительные веса нормализуются без добавления влияний; прежняя политика деревьев и персонажей неизменна. Real Estate: смешанный door Mesh блокируется, поскольку DoorAssembly вращается целиком; неподвижную петлю/косяк отделять в static Mesh. Исторический chest_01: 416 вершин изменены прежним planner; нужен исходный FBX и новая публикация. Native NOT_RUN.

- M817q: регрессия Block Fire в каминах домов — установка котла применяет масштаб 0.5 к размеру частиц и высоте столба текущего профиля `fireplace`, снятие возвращает 1.0; исходный профиль Fire Tuner и world offset не переписываются. Один emitter, без изменения таймеров, пара, света или уличного campfire (его прежнее переключение профилей сохранено). Native NOT_RUN.

- M817p: калибровка M817d/M817o допускает несколько Bind эталонного Plot после Prepare, использует последний проверенный capture относительно неизменной резервной копии. Отсутствие свежего Bind и все прежние проверки геометрии, публикации и остальных строк остаются блокирующими. Не повторять Prepare; продолжить существующий план через Apply. Native NOT_RUN.

- M817o: расширена существующая одноразовая миграция M817d для L2–L4 на общий authored pivot v3. В дампе 117 старых Bind (39/39/39); у L3 23 без mesh-anchor, отдельный эталон. Сохраняются текущие identity Bind и L1/L5; без изменений Place/Runtime. Перед миграцией требуется текущая v3 публикация и проверенный Studio Sync, затем эталонный Bind по каждой группе. Offline-проверки; Native NOT_RUN.

- M817n: единый Roblox visual material picker в Control Center (Real Estate, Location Assets default / MeshPart, Monsters, Character Assemblies). ★ справа от каждого материала; Favorites сверху, обе группы A–Z. Общая локальная UI-настройка браузера `game1.material.favorites`, не часть манифеста ассета; нативный select сохраняет значение и ограничения, звездочка не вызывает change/save. Object material (sound family), Roblox Studio и игровой character creation неизменны. Chromium offline renderer PASS; owner browser acceptance NOT_RUN.

- M817m: Real Estate → Manage Mesh → Texture · atlas: быстрый выбор опубликованных ★ Favorites из общего Atlas Registry, включая другие серии; существующий consumer-choice select, только выбранный MeshPart, без upload и автоматического Studio Sync. В FBX Reuse сохранён выбор опубликованных Favorites, текущая незавершённая привязка остаётся видимой. Browser/Studio acceptance NOT_RUN.

- M817l: Real Estate authoring/publication — `window_NN_shutter_01_socket` / `window_NN_shutter_02_socket` (NN 01–99) допускают жёсткий skinning створок. Независимые root Bone без дочерних костей, один MeshPart-владелец каждого шарнира; несколько створок в одном MeshPart допустимы. Неподвижная рама отдельно. Взвешенные шарниры не дублируются в rig_carrier и не входят в DoorAssembly. Для добавления/удаления шарниров — полная замена FBX. Существующие дома без ставен не требуют републикации. Только authoring и Studio Sync; открывание, USE/AIM, углы, LOD движущихся створок — следующий этап. Native NOT_RUN.

- M817k: Real Estate FBX v3 — плоские поверхности допустимы без искусственной толщины; имя меша и размер в диагностике AABB, вырожденные грани отклоняются. Studio AlignOrigin принимает плоские авторские bounds, но требует положительных размеров импортированного MeshPart. Pivot, геометрия, v1/v2 и Placement Bind не изменяются. Offline tests; native FBX/Studio NOT_RUN.

- M817j: Atlas → Versions: read-only preview current/candidate, actual dimensions, consumer impact and explicit approval, existing shared publish, historical Image ID restore without upload, domain exports. Raw ID / pinned MNPC LOD / Interface guards; explicit Studio Sync, Native NOT_RUN. [Контракт](docs/workflows/M817J_ATLAS_REVISIONS_RU.md) · [KBN-0052](docs/kanban/specs/KBN-0052.md).

- M817i: `chest_01` использует существующий `HouseSocketAssetMount.Spawn` (как дрова и котёл), `HouseSpawnOrientation.Upright` с clearance=0. Удалён отдельный `CloneAtSocket`; визуал padlock_02 по прежнему `CloneOnPivot`. Native NOT_RUN.
- M817h: устранение повторной регистрации дома при добавлении `chest_01` и других вложенных runtime-моделей; отложенная регистрация/очистка, проверка фактических привязок перед rebind. M817g не прошёл Studio Play (лог Maximum event re-entrancy depth exceeded); приёмка M817h открыта.
- M817g: `chest_01` монтируется на `chest_01_socket`, открытие крышки 55°, существующий padlock_02, отдельное состояние от двери, настройки Mechanics → House → Chests. В сохранённой базе нет публикации chest_01 и зарегистрированных chest USE/AIM; M817g Studio FAIL, Published Runtime NOT_RUN. Хранилище и реальное владение ключом ещё не реализованы. [Контракт и приёмка M817g](docs/workflows/M817G_HOUSE_CHEST_RU.md) · [KBN-0051](docs/kanban/specs/KBN-0051.md).
- Real Estate: опубликованы `house_level1_01` … `house_level5_01`; 197 сохранённых Placement Bind (40/39/39/39/40). У всех 40 L1 anchor local frame = identity (миграция M817d). Публикация модели не доказывает готовность механик.
- Сокет двери = `door_01_hinge_socket`; растения = `houseplant_NN_socket`. Сырой FBX inventory остаётся историей публикации, а не доказательством Studio Sync. На L2–L4 сохранён `chimney_01_socket`, но отсутствует `fireplace_01_socket`; в текущем реестре House USE/AIM камин зарегистрирован только для L5. Не создавать фиктивные маркеры.
- `config/mechanics/fireplace.json` → immutable Luau tuning: `HouseAttachmentScales` по полному slug дома; L2 fuel/pot = 0.5, остальные по умолчанию 1. Fuel включает дрова и угли. Костёр, размеры дома, Plot Bind, коллизии и таймеры неизменны.
- Следующий согласованный этап — M818 Land & Housing Foundation; M819 Player Arrival, M820 Procedural Settlement, M821 Inventory Persistence & Construction, M822 Respawn, M823 Real Estate Purchase — планы, не реализованные контракты. M804 NPC Dialog остаётся отложенным.
- Workflow: последняя подтверждённая база + патчи; единый PowerShell check/apply/reverse-check/tests/verify; перезапуск только изменённых сервисов, Rojo оставлять включённым при рабочей синхронизации, plugin install только при изменениях плагина. Native PASS только после реальной приёмки.

Ниже — исторические записи этапов; их baseline и статус не заменяют текущую сверку.

**M796 · Sound Engine & Mixer (KBN-0045, IN_PROGRESS; native NOT_RUN).** Sounds → Mixer сохраняет семь проектных gains в `sound-mixer.json` и генерирует `SoundMixerData`; defaults 100%. Общий клиентский SoundEngine переиспользует SpatialSoundPool: 24 one-shot + 6 loops + 2 music, приоритет Combat над ambience, один условный 30 Hz scheduler. Звуки монстров и старый optional wind cue проходят через движок, native SoundGroups, без новых remotes, emitter Parts или ID. Следующий этап M797 — Events/Zones, crossfade и реальные фоновые привязки. См. `docs/workflows/M796_SOUND_ENGINE_RU.md`.

**M795 · Sound workspace & Zones (KBN-0045, IN_PROGRESS; native NOT_RUN).** Sounds → Library (единый список Common/Unique, отдельные owner регистрации и фильтр), Animations → Monsters (метки клипов), Gameplay → Monsters (подтверждённые события). Черновики привязок сохраняются между разделами; Studio polling и WAV preview останавливаются при уходе. Environment (Events/Zones/Assets/Materials), Characters/NPCs, Interface/Mixer обозначены как будущие разделы, недоступны до реализации. Locations → Zones — только имя раздела, существующие Location ID, `/api/locations`, manifest, Studio markers и Runtime registry неизменны. Нет новой схемы, публикации, remotes, runtime scheduler или плагина. См. `docs/workflows/M795_SOUND_WORKSPACE_RU.md`.

**M794 · Fixed Monster Rarity Authoring (KBN-0042, IN_PROGRESS; native NOT_RUN).** Studio → Monster Spawns: компактный выбор всех шести tier, Base/Effective LVL; Database → Spawn Zones: все допустимые tier, редактирование нескольких зон одним Save. `/api/monster-spawns/catalog` отдаёт `monsterRarityLimits` и сохранённые `monsterRarityOffsets` из M792 вместо `tintProfiles`; Tint gate удалён из Studio и Database write paths. Одна запись зоны + существующий CAS/registry; смена base ID сохраняет rarity, новый/старый без tier — Origin, unbound legacy — только Origin. Никаких миграций, новых плагинов, Runtime циклов, remotes или ресурсов. M792–M794 код завершён; Studio/DEV/TTK открыты, procedural ON_HOLD. См. `docs/spec/MONSTER_EVOLUTION_RU.md`.

**M793 · Monster Rarity Runtime (KBN-0042, IN_PROGRESS; native NOT_RUN).** `MonsterInitialAttributes` один раз разрешает fixed tier через M792 до публикации модели: HP/BaseMaxHP/MaxHP, Damage, CritChance, RewardXP/RewardGold. `Level` и базовый ID/AI/скорости/радиусы сохранены, `MonsterEffectiveLevel` — диагностика; `MonsterRarity` принадлежит gameplay, Tint только читает его. OFF/missing/PBR/API fallback и визуальный stub не отменяют усиление; GP/Skilled и обычные NPC неизменны. Legacy slug без явно назначенной Database строки — только Origin. FULL/LOD/Dummy и respawn используют те же атрибуты/запись зоны; без новых циклов, remotes, ID или кэшей. M794 подключил Studio picker и снял authoring Tint gate; native QA открыта, procedural ON_HOLD. См. `docs/spec/MONSTER_EVOLUTION_RU.md`.

**M792 · Monster Rarity Balance Foundation (KBN-0042, IN_PROGRESS; native NOT_RUN).** Database → Monsters → Rarity Balance: шесть фиксированных смещений уровня 0/9/19/29/39/49 (Origin неизменяемый 0; строгий порядок, максимум 49). Schema 6, существующие 70 Monster ID и player cap 35 сохранены; числовое продолжение melee/ranged LVL 36–84 генерируется при экспорте из пяти последних переходов уровня, без новых видов. `Balance.ResolveMonsterRarity` возвращает только effectiveLevel/HP/ATK/Crit/XP/Gold; вызов спавнером и независимость от Tint подключены M793; Studio picker подключён M794. Процедурная редкость ON_HOLD. См. `docs/spec/MONSTER_EVOLUTION_RU.md`.

## Историческое решение · 02.12.2026 · закрытие performance-этапа M730

**Решение владельца: этап активной оптимизации закрыт.** На момент решения база M730; M730a — только документация и Kanban. Тогда оставалась обязательная работа перед развитием мира — минимальная функциональная приёмка свежего опубликованного DEV Runtime на физическом телефоне ([KBN-0041](docs/kanban/specs/KBN-0041.md)). После неё — разработка мира и контента по [KBN-0031](docs/kanban/specs/KBN-0031.md). Не начинать новый performance-спринт, расширенную матрицу, A/B или нагрузочные замеры; исправлять только конкретные блокирующие дефекты. Закрытие этапа не означает DONE всех карточек или доказанный прирост FPS.

KBN-0035–0039, KBN-0003 и KBN-0010: ON_HOLD; исходные задачи, зависимости и фактические результаты сохранены. **Native Animation LOD / согласование процедурной позы с Animator.EvaluationThrottled — [KBN-0040](docs/kanban/specs/KBN-0040.md), ON_HOLD бессрочно**, без реализации и срока. Полная выгрузка чужих скелетов, собственная репликация, реальные LOD1-меши/анимации, тени и универсализация механик моделей также не входят в текущую работу. Возврат к оптимизации только отдельным решением владельца или подтверждённым блокирующим дефектом. [Итог M730a и минимальная приёмка](docs/workflows/M730A_OPTIMIZATION_CLOSEOUT_RU.md).

**M667 · Hitbox Runtime Only (CODE_COMPLETE; native NOT_RUN).** Расчёт исходной mesh-геометрии физически перенесён из `src` в Studio Edit Plugin. Character — только полное покрытие компонентными bounds, MNPC — готовое FULL определение. Runtime сохраняет binding, bone-local frames, SAT/ray/headshot и spatial index. При отсутствующей/несовместимой записи отказ сборки без oracle/fallback; предыдущий Character сохраняется, MNPC не получает AI/боевую регистрацию. Реестр v2 не изменён: в базовом дампе 34 записи для 6 identities; это не подтверждает все варианты native assembly. Preflight проверяет наличие identity, точную сигнатуру проверяет Attach. Capture прежними AM actions, Rojo sync перед Play/Runtime build. Нативная приёмка M666 и M667 совместно отложена владельцем; измерения не проводятся. См. `docs/workflows/M667_HITBOX_RUNTIME_ONLY_RU.md`.

**M664 · Socket Authoring UX (offline; native NOT_RUN).** В RS три состояния: выбранный ассет со списком Activation/Interaction, подготовка Install, отдельный редактор одного черновика. Plot read-only, local House/Custom создаётся отдельно; USE/AIM выбираются цветными кнопками и редактируются нативными инструментами Studio. AM показывает те же группы и статусы, размеры и технические предупреждения раскрываются по запросу. Общий `SocketVolumeFrames.Anchors` разрешает каноническую петлю через уникальный inside handle под её Bone в rigid DoorAssembly; копии root hinge на отдельных skinned mesh допустимы только в этой сборке. Остальные дубли недопустимы. Без изменения формата реестра, геометрии, механик или fallback. Нативная проверка редактора и runtime открыта.

**M663 · Plot Activation Ownership (offline; native NOT_RUN).** Plot Volume принадлежит конкретному участку, не типу дома: `group="$plot"` ссылается на существующий `Workspace.Plots/NN/plot_NN_volume`. Для дома принадлежность определяется каноническим `Plots/NN/Houses/<model>`, для Location Asset — явным предком Plot. Существующий Part задаёт мировые CFrame/Size без масштаба дома. Один Plot group на участок, локальные House/Custom группы остаются на корне/кости ассета. USE/AIM, визуал и механики M662 не меняются. AM/RS различают existing Plot и Local; нет nearest/fallback или копирования Plot geometry. Если ранее был создан локальный Plot, явно переназначить сокеты и удалить ненужную группу, автоматических догадок нет. Native Edit/Play/DEV и авторская настройка открыты. См. `docs/workflows/M661_M662_SOCKET_VOLUMES_SPEC_RU.md` §9.

**M656 · Client Performance Probe.** KBN-0035 P0: мобильный DEV regression (Galaxy A30, graphics 1 manual, первый 128-frame capture: 23.59 ms mean, 199.53 ms max; Game1Client и engine waits видны, GPU root cause не доказана). Общий `PerformanceProbe`: статические `Game1/…` MicroProfiler scopes в существующих синхронных callback, без нового scheduler. Studio / published debug ON; OFF возвращает исходные функции. `LD → Start capture / Stop capture` собирает ограниченные elapsed aggregates + heartbeat histogram и boundary scene counts даже без Runtime manifest; при наличии manifest сохраняет M624 LOD capture. Native overhead/Published verification NOT_RUN; никаких изменений LOD/физики/качества. См. `docs/workflows/M656_CLIENT_PERFORMANCE_PROBE_RU.md`.

**M655 · Global Published Debug.** `Options → Debug / TestPlace → Enable debug / test buttons`: одна глобальная галочка `debugUi.showPublishedControls`, независимо от Place ID, устройства, владельца и ранга. Все подключённые игроки опубликованного Place (включая compiled Runtime) при ON получают server-owned authorization; OFF не запускает опубликованные debug-сервисы и блокирует debug-вызовы. Studio и отдельные Studio-only инструменты GP/AG/Buffer сохраняют прежний контракт. Перед публичным релизом выключить debug: ON предоставляет тестовые полномочия всем игрокам. Миграция прежних PC/Mobile flags — OR, Place ID удаляется; default OFF для новой конфигурации. Нативная Published-приёмка открыта. Приоритет: диагностика регрессии GPU/CPU (владелец сообщил 25 → 125 ms GPU в покое), не снижение качества. Причина пока неизвестна. См. `docs/workflows/M655_GLOBAL_PUBLISHED_DEBUG_RU.md`.

Историческая ревизия этого блока: M796 (поверх M795); минимальная мобильная приёмка и native acceptance KBN-0042 тогда ожидались.

Независимый Roblox-проект (основа MMO) с custom characters, server-authoritative combat, Monster/NPC, Asset Manager, системой локаций/декора, Real Estate и Studio Bridge. **Не использует Place и базы RobloxLineage.**

## С чего начать

1. **[Документация — полный индекс](docs/README Read First!.md)**: действующие документы, спецификации и исторические отчёты по доменам.
2. **[Актуальное ТЗ](docs/spec/CURRENT_PROJECT_SPEC_RU.md)**: текущие механики, ограничения, дальнейшие требования и DoD.
3. **[Действующая архитектура](docs/architecture/CURRENT_ARCHITECTURE_RU.md)** и **[остаток рефакторинга](docs/architecture/REFACTOR_ROADMAP_RU.md)**.
4. **[Процесс и проверки](docs/workflows/DEVELOPMENT_AND_VALIDATION_RU.md)** и [AGENTS.md](AGENTS.md) — правила изменений.

Исторический [Milestone 1 spec](docs/history/milestone-1/PROJECT_SPEC_MILESTONE_1_RU.md) описывает **первоначальный старт**, когда существовал только Characters; он больше не описывает текущий набор систем. Отчёты M85–M105 показывают выполненную часть декомпозиции, а не задачу повторно её выполнить.

## Локальная установка и запуск (Windows)

Хранить проект отдельно, например `E:\RobloxProjects\game1`, **не** внутри/поверх `RobloxLineage`.

```powershell
.\bootstrap.ps1
```

Канонический Place: `place\game1.rbxl`. Открой его в Roblox Studio и подключи Rojo plugin к `127.0.0.1:34882`; при необходимости запусти `./sync.ps1` из корня.

```powershell
rokit install
.\system\studio-plugin\install-rojo-plugin.ps1
.\system\studio-plugin\install.ps1
.\place\build-place.ps1
.\control-center.ps1
.\sync.ps1
```

После M677 `sync.ps1` обеспечивает работающий Rojo без остановки здорового процесса (`-status` для проверки). `control-center.ps1 -nobrowser` обеспечивает работающий AM; `-restartagent` / `-buildweb` только для соответствующих изменений. Статические JS/CSS/HTML доступны после обновления страницы. Полное выключение — `control-center-stop.ps1`. Подробнее: [M677](docs/workflows/M677_LOCAL_DEV_LIFECYCLE_RU.md).

| Локальный сервис | Default address |
| --- | --- |
| Control Center | `http://127.0.0.1:43820` |
| Host Agent | `127.0.0.1:43821` |
| Rojo | `127.0.0.1:34882` |
| Studio Bridge reserved | `127.0.0.1:43137` |

Значения — базовые настройки проекта, реальные environment overrides проверять на машине пользователя. Сцена остаётся Studio-authored; live Rojo синхронизирует код, не должен перезаписывать позиции объектов Workspace.

## Проверка изменений

```powershell
python system/verify/verify.py
python -W error::ResourceWarning -m unittest discover -s system/verify -p 'test_*.py' -q
python system/studio-plugin/validate_luau.py
```

Runtime behaviour Roblox Studio, публикация через Open Cloud и источники Blender проверяются **отдельно**. Успех Python-тестов не означает проверенный Play session.

**Историческая база M653:** диагностический дамп `game1_diag_2026-11-28_17-27-55.zip` (M651, четыре реальных MNPC captures) + M652–M653. M653 — Character component hitbox authoring, [M653](docs/workflows/M653_CHARACTER_HITBOX_COMPONENTS_RU.md), native capture open. M652 — исправление session/asset signature compatibility, native coverage открыто; [M652](docs/workflows/M652_HITBOX_CACHE_COMPATIBILITY_RU.md). M651 — MNPC hitbox authoring, native migration открыта; [M651](docs/workflows/M651_HITBOX_ASSET_PIPELINE_RU.md). M650 — исправление near-first загрузки, код готов; [M650](docs/workflows/M650_NEAR_ASSET_LOADING_RU.md). MNPC LOD функционально принят в одиночной игре; полная многопользовательская приёмка и реальные LOD1 открыты. M646–M647 — Overhead UI Pool функционально принят владельцем; полный ресурсный A05 открыт. M648 — Character Creation Prewarm CODE_COMPLETE, нативная приёмка открыта. [M648](docs/workflows/M648_CHARACTER_ASSET_PREWARM_RU.md). M649 — контракт готовых hitboxes и ограничение времени жизни геометрии; миграция открыта. [M649](docs/workflows/M649_HITBOX_ASSET_CONTRACT_RU.md). [M646](docs/workflows/M646_OVERHEAD_UI_POOL_RU.md) · [M647](docs/workflows/M647_OVERHEAD_INTEGRATION_RU.md). [READ FIRST](docs/README%20Read%20First!.md) · [MNPC](docs/workflows/MNPC_LOD_SPEC_RU.md) · [Kanban](docs/kanban/specs/KBN-0037.md).

- [M236: Location Assets — Model/Mesh ID history and Find → Replace](docs/workflows/LOCATION_ASSETS_ID_HISTORY_TWO_PHASE_SYNC_M236_RU.md)
