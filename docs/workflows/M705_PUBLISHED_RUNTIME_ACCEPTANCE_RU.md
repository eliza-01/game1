# M705 · Приёмка опубликованной Runtime-сборки

**M730a:** полный набор QA-кейсов ниже сохраняется как инструментарий, но отложен. Текущий gate — [минимальная приёмка опубликованного Runtime M730 на физическом телефоне](M730A_OPTIMIZATION_CLOSEOUT_RU.md#минимальная-приёмка); LD → QA только при необходимости.

M704: лог владельца 13 наземных стартов Bow, 0 handoff/sampler. M703: 4/23. Это подтверждает исправление в конкретном тесте, но не полный coverage gate. M705 добавляет измерение на настоящем телефоне, без изменения боя, LOD, качества, прыжка или удаления sampler.

## Подготовка DEV

1. Применить M705. В Asset Manager Options → Debug / TestPlace включить опубликованные debug/test controls и сохранить. Использовать закрытый DEV experience, не публичную production игру. С M706 QA доступна всем вошедшим игрокам при включённом общем published-debug; отдельный список UserId удалён. Проверить Interface / Icons → Refresh (Roblox moderation); Approved не гарантирует доступ DEV experience к restricted Image, разрешить его в Creator Dashboard при необходимости. Не публиковать лишний atlas ID.
2. Выполнить `sync.ps1`, подключить Rojo в Studio Edit; дождаться актуальных скриптов. Сохранить авторский Place в `place/game1_runtime_source.rbxlx` (Roblox XML Place). Asset Manager → LOD Manager → Preflight saved Place → verified backup → Runtime draft/build. Проверить успешный отчёт и отсутствие stale/missing Rojo scripts. Открыть именно полученный Runtime Place, Publish to DEV, запустить новый сервер. Не публиковать авторский Place вместо Runtime.
3. На телефоне открыть опубликованный DEV через Roblox Player. Manual graphics 1, дождаться стабилизации, выбрать одну точку в Main Square и фиксированное направление камеры. Не менять настройки в ходе отчёта. Для Q10/другого телефона повторить отдельным отчётом после rejoin. Опционально записать модель устройства в поле note (не собирать идентификаторы устройства).
4. ПК: для последующей выгрузки нужен Open Cloud API key с Data Store Entry Read (`universe-datastores.objects:read`) на этот DEV Universe и по возможности только `Game1RuntimeAcceptanceV1` (IP restriction, expiration). Можно сохранить в существующем `.env.local` как `roblox_qa_read_api_key`; если уже имеющийся `roblox_open_cloud_api_key` имеет это право, использовать его. Без ключа скрипт запросит скрытый ввод. Не отправлять ключ в чат. Документация: https://create.roblox.com/docs/cloud/guides/data-stores ; scoped GET https://create.roblox.com/docs/cloud/reference/features/storage . HTTP Requests и Studio API access для опубликованной игры включать не нужно.

## На телефоне

DBG → LD → QA. Прочитать действие и критерий «Норма», подготовить позицию/оружие, нажать «Начать тест». Панель остаётся открытой, обратный отсчёт закреплён сверху; если вручную свернуть LD, таймер остаётся на экране. После целевого времени (30/45/20/30/30/30/45/30 с) появляется «Всё работает — сохранить» (PASS), если все действия выполнены и видимых проблем нет. «Есть проблема — сохранить» (FAIL) доступно сразу; «Пропустить тест» (SKIP) — если выполнить сценарий невозможно (например, нет второго клиента). Заметка необязательна. PASS не является автоматической технической приёмкой: FPS, память, логи и fallback анализируются по отчёту. Сбор продолжается до выбора результата, максимум 120 с; таймаут сохраняет INCOMPLETE, не PASS. Следующий тест не запускается автоматически. При ошибке сохранения повторить сохранение до выхода из игры. Код отчёта одинаков для всех восьми кейсов одного захода. Сначала сохранить один кейс и проверить экспорт на ПК, затем продолжать.

| Кейс | Действия | Минимум | Что визуально проверить |
|---|---|---:|---|
| idle | Стоять 30 с в одной точке | 25 с | FPS, отсутствие скачков/дрожания |
| route | 45 с по повторяемому маршруту и обратно | 35 с | LOD, подгрузка домов/заборов, без дыр рядом |
| sword | Атаки на месте/в движении, старт/стоп, бок/назад, bounce | 20 с | Нет рывков корпуса, плавные ноги |
| bow | 5 выстрелов стоя, 5 на ходу, старт/стоп/reverse, aim вверх/вниз | 30 с | Нет рывков, ground fallback отсутствует |
| mnpc | Gremlin/Guard, преследование и препятствие, убить Guard и проверить тело, Warsmith если доступен | 30 с | Нет restpose после падения, нормальный chase |
| observer | Второй аккаунт на ПК в том же сервере, оба по очереди атакуют и наблюдают | 30 с | Репликация поворота/атаки/LOD/смерти; при solo SKIP |
| density | 45 с в самой плотной существующей зоне MNPC | 35 с | Измерить реальную нагрузку, не создавать искусственно NPC |
| recovery | Вернуться в baseline точку, 30 с ожидания | 25 с | Очистка ресурсов/LOD, память |

Observer: для двух отчётов оба аккаунта должны войти в DEV с включённым published-debug; синхронизировать начало кейса observer вручную. Отчёт включает JobId/PlaceVersion, exporter отмечает совпадение сервера и сборки. Если нет второго игрока — SKIP, не PASS. Проверка 8 сценариев не заменяет полную матрицу всех видов оружия/ригов, контролируемый stress и A/B. Прыжки не менять, их штатный sampler не удалять.

## Выгрузка на ПК

Из корня `& .\export-runtime-acceptance.ps1` → вставить/ввести один или несколько Report code через пробел (до 4). Скрипт только читает DataStore и пишет один ZIP в `artifacts/runtime-acceptance/`. Внутри `summary.txt`, `reports/*.json`, `console/*.txt` (клиентские и серверные события каждого кейса по серверному времени). Можно экспортировать частичный отчёт после любого подтверждённого сохранения. Отправить ZIP, не ключ и не полный дамп. PC Roblox не нужен для solo; второй клиент нужен для настоящей проверки наблюдателя.

## Контракт и границы

- QA — только Studio / explicit published-debug для всех вошедших игроков; отдельного списка тестировщиков нет. Клиентские границы кейса включают ID атласа, fetch status и факт успешного рендера в этой сессии. Studio smoke сохраняет локальный Output, не пишет Cloud. Отдельный DataStore, никаких прав записи в профили, прогрессию или combat remotes. Не оставлять published debug ON в публичном релизе. Диагностические записи постоянны до удаления владельцем; хранить только в DEV, ограничивать доступ к ZIP.
- RuntimeAcceptanceProtocol: фиксированный порядок и schema 1; RuntimeAcceptanceService: авторизация, временная серверная подписка LogService и Heartbeat только в кейсе, максимум 4 одновременных серверных capture, timeout/cleanup, одно сохранение на кейс; pending retry идемпотентен. Уход до ACK может потерять текущий кейс. Повторный заход создаёт другой report code.
- RuntimeAcceptanceCapture: переиспользует M656 PerformanceProbe, M624 LOD и существующие boundary inventory; не добавляет client frame scheduler; временные события только на период кейса. Отдельный буфер логов с числом отброшенных сообщений; учитывает player/actor proxy peak/create/current, actor pool Acquire (включая reuse), owner/observer native/sampler/prepare_failed/handoff. Счётчики событий не равны числу уникальных персонажей. Proxy current включает idle pool.
- LogService: проектные info и warnings/errors, до 256 строк / 72 KB на сторону на кейс, длинные сообщения обрезаются, счётчики продолжают работать; не полный системный лог устройства и не история до capture. Серверные сообщения относятся ко всему тестовому серверу. Клиентские данные диагностические, не авторитетны для gameplay.
- Frame intervals/elapsed scopes, LOD queue, RAM boundaries, resident meshes/bones/animators, optional render CPU/GPU stats (если доступны), server heartbeat/ping/memory. Elapsed inclusive scopes не складываются в CPU; heartbeat не GPU FPS; memory не peak. UI/логирование добавляет диагностическую нагрузку, сравнивать одинаковые режимы. Без сопоставимого baseline нельзя доказать экономию.
- Нет перепубликации Animation assets, новых скелетов, изменения Native Lower или режима Jump. M705 — offline implementation, published/native/Windows export NOT_RUN.

### M709 · targeted published acceptance
- Published DEV with Show Published Debug Controls enabled: open GP, enter the existing arena (one owner per server); zones/loadout/recovery are transient. AG authoring remains Studio-only. Disable published debug for public release.
- Two clients: run sideways and shoot at a target 90° from travel, then turn the reticle during Draw; observer should see the upper body turn and the projectile still follow the existing release path. Test melee as well.
- Move directly away from the attack, then ±10° and diagonally (~45° off reverse); only the narrow reverse cone uses backward Walk. Outside it travel direction stays unchanged and the legs face travel. Existing bow aim envelopes unchanged.
- Actual Studio/mobile/published tests not run offline.
