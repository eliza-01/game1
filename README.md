# game1

## Действующий приоритет · 02.12.2026 · после M730

**Решение владельца: этап активной оптимизации закрыт.** Кодовая база M730; M730a — только документация и Kanban. Единственная оставшаяся обязательная работа перед развитием мира — минимальная функциональная приёмка свежего опубликованного DEV Runtime на физическом телефоне ([KBN-0041](docs/kanban/specs/KBN-0041.md)). После неё — разработка мира и контента по [KBN-0031](docs/kanban/specs/KBN-0031.md). Не начинать новый performance-спринт, расширенную матрицу, A/B или нагрузочные замеры; исправлять только конкретные блокирующие дефекты. Закрытие этапа не означает DONE всех карточек или доказанный прирост FPS.

KBN-0035–0039, KBN-0003 и KBN-0010: ON_HOLD; исходные задачи, зависимости и фактические результаты сохранены. **Native Animation LOD / согласование процедурной позы с Animator.EvaluationThrottled — [KBN-0040](docs/kanban/specs/KBN-0040.md), ON_HOLD бессрочно**, без реализации и срока. Полная выгрузка чужих скелетов, собственная репликация, реальные LOD1-меши/анимации, тени и универсализация механик моделей также не входят в текущую работу. Возврат к оптимизации только отдельным решением владельца или подтверждённым блокирующим дефектом. [Итог M730a и минимальная приёмка](docs/workflows/M730A_OPTIMIZATION_CLOSEOUT_RU.md).

**M667 · Hitbox Runtime Only (CODE_COMPLETE; native NOT_RUN).** Расчёт исходной mesh-геометрии физически перенесён из `src` в Studio Edit Plugin. Character — только полное покрытие компонентными bounds, MNPC — готовое FULL определение. Runtime сохраняет binding, bone-local frames, SAT/ray/headshot и spatial index. При отсутствующей/несовместимой записи отказ сборки без oracle/fallback; предыдущий Character сохраняется, MNPC не получает AI/боевую регистрацию. Реестр v2 не изменён: в базовом дампе 34 записи для 6 identities; это не подтверждает все варианты native assembly. Preflight проверяет наличие identity, точную сигнатуру проверяет Attach. Capture прежними AM actions, Rojo sync перед Play/Runtime build. Нативная приёмка M666 и M667 совместно отложена владельцем; измерения не проводятся. См. `docs/workflows/M667_HITBOX_RUNTIME_ONLY_RU.md`.

**M664 · Socket Authoring UX (offline; native NOT_RUN).** В RS три состояния: выбранный ассет со списком Activation/Interaction, подготовка Install, отдельный редактор одного черновика. Plot read-only, local House/Custom создаётся отдельно; USE/AIM выбираются цветными кнопками и редактируются нативными инструментами Studio. AM показывает те же группы и статусы, размеры и технические предупреждения раскрываются по запросу. Общий `SocketVolumeFrames.Anchors` разрешает каноническую петлю через уникальный inside handle под её Bone в rigid DoorAssembly; копии root hinge на отдельных skinned mesh допустимы только в этой сборке. Остальные дубли недопустимы. Без изменения формата реестра, геометрии, механик или fallback. Нативная проверка редактора и runtime открыта.

**M663 · Plot Activation Ownership (offline; native NOT_RUN).** Plot Volume принадлежит конкретному участку, не типу дома: `group="$plot"` ссылается на существующий `Workspace.Plots/NN/plot_NN_volume`. Для дома принадлежность определяется каноническим `Plots/NN/Houses/<model>`, для Location Asset — явным предком Plot. Существующий Part задаёт мировые CFrame/Size без масштаба дома. Один Plot group на участок, локальные House/Custom группы остаются на корне/кости ассета. USE/AIM, визуал и механики M662 не меняются. AM/RS различают existing Plot и Local; нет nearest/fallback или копирования Plot geometry. Если ранее был создан локальный Plot, явно переназначить сокеты и удалить ненужную группу, автоматических догадок нет. Native Edit/Play/DEV и авторская настройка открыты. См. `docs/workflows/M661_M662_SOCKET_VOLUMES_SPEC_RU.md` §9.

**M656 · Client Performance Probe.** KBN-0035 P0: мобильный DEV regression (Galaxy A30, graphics 1 manual, первый 128-frame capture: 23.59 ms mean, 199.53 ms max; Game1Client и engine waits видны, GPU root cause не доказана). Общий `PerformanceProbe`: статические `Game1/…` MicroProfiler scopes в существующих синхронных callback, без нового scheduler. Studio / published debug ON; OFF возвращает исходные функции. `LD → Start capture / Stop capture` собирает ограниченные elapsed aggregates + heartbeat histogram и boundary scene counts даже без Runtime manifest; при наличии manifest сохраняет M624 LOD capture. Native overhead/Published verification NOT_RUN; никаких изменений LOD/физики/качества. См. `docs/workflows/M656_CLIENT_PERFORMANCE_PROBE_RU.md`.

**M655 · Global Published Debug.** `Options → Debug / TestPlace → Enable debug / test buttons`: одна глобальная галочка `debugUi.showPublishedControls`, независимо от Place ID, устройства, владельца и ранга. Все подключённые игроки опубликованного Place (включая compiled Runtime) при ON получают server-owned authorization; OFF не запускает опубликованные debug-сервисы и блокирует debug-вызовы. Studio и отдельные Studio-only инструменты GP/AG/Buffer сохраняют прежний контракт. Перед публичным релизом выключить debug: ON предоставляет тестовые полномочия всем игрокам. Миграция прежних PC/Mobile flags — OR, Place ID удаляется; default OFF для новой конфигурации. Нативная Published-приёмка открыта. Приоритет: диагностика регрессии GPU/CPU (владелец сообщил 25 → 125 ms GPU в покое), не снижение качества. Причина пока неизвестна. См. `docs/workflows/M655_GLOBAL_PUBLISHED_DEBUG_RU.md`.

Актуальная кодовая ревизия: M730; M730a — документация, минимальная мобильная приёмка ожидается.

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

**Актуальная база:** диагностический дамп `game1_diag_2026-11-28_17-27-55.zip` (M651, четыре реальных MNPC captures) + M652–M653. M653 — Character component hitbox authoring, [M653](docs/workflows/M653_CHARACTER_HITBOX_COMPONENTS_RU.md), native capture open. M652 — исправление session/asset signature compatibility, native coverage открыто; [M652](docs/workflows/M652_HITBOX_CACHE_COMPATIBILITY_RU.md). M651 — MNPC hitbox authoring, native migration открыта; [M651](docs/workflows/M651_HITBOX_ASSET_PIPELINE_RU.md). M650 — исправление near-first загрузки, код готов; [M650](docs/workflows/M650_NEAR_ASSET_LOADING_RU.md). MNPC LOD функционально принят в одиночной игре; полная многопользовательская приёмка и реальные LOD1 открыты. M646–M647 — Overhead UI Pool функционально принят владельцем; полный ресурсный A05 открыт. M648 — Character Creation Prewarm CODE_COMPLETE, нативная приёмка открыта. [M648](docs/workflows/M648_CHARACTER_ASSET_PREWARM_RU.md). M649 — контракт готовых hitboxes и ограничение времени жизни геометрии; миграция открыта. [M649](docs/workflows/M649_HITBOX_ASSET_CONTRACT_RU.md). [M646](docs/workflows/M646_OVERHEAD_UI_POOL_RU.md) · [M647](docs/workflows/M647_OVERHEAD_INTEGRATION_RU.md). [READ FIRST](docs/README%20Read%20First!.md) · [MNPC](docs/workflows/MNPC_LOD_SPEC_RU.md) · [Kanban](docs/kanban/specs/KBN-0037.md).

- [M236: Location Assets — Model/Mesh ID history and Find → Replace](docs/workflows/LOCATION_ASSETS_ID_HISTORY_TWO_PHASE_SYNC_M236_RU.md)
