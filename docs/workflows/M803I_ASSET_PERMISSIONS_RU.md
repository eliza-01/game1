# M803i · Published Audio / Experience Access

База M803g. M803h (диагностика) не установлен и не требуется. На мобильном DEV Roblox вернул `Requester does not have permission for Asset` для `81197894219560` и других Audio ID. После ручной выдачи доступа к Experience звук появился. M803g оставлен как независимое исправление пула; не считать его причиной устранения permission denied.

## Авторинг

1. Creator Hub → API Keys: существующий Open Cloud key должен иметь `asset-permissions:write` и полномочия управлять целевым Experience и Audio assets. Существующие asset:read/write нужны для прежней публикации. Ключ остаётся в `.env.local`, не копируется в браузер/Runtime.
2. Sounds → Library → Experience access: ввести Universe ID **10775940789** (проверить через `game.GameId` именно опубликованного DEV), включить Auto grant after approval, Save target и подтвердить. Настройка первоначально пуста; разрешения необратимы, поэтому целевой Universe и автоматизация подтверждаются явно.
3. Check saved grants — локальная проверка записей подтверждения. Grant unverified access — выдаёт Use всему текущему опубликованному/Approved каталогу, независимо от фильтра. Прежние утверждённые версии во время замены включены. После подтверждения API обновляются состояния каждой записи.
4. Опубликовать новый звук; существующий moderation refresh после Approved автоматически выдаёт Use при включённой настройке. При ошибке Approved остаётся Approved; grant можно повторить вручную. Не перепубликовывать WAV ради выдачи прав.
5. Runtime Preflight и Prepare требуют подтверждения для всех Audio ID, фактически экспортированных в SoundCueData / SoundEnvironmentData (включая варианты, overrides, material contacts, weapon switch, zones, gameplay). Неиспользуемые звуки не блокируют сборку. При отсутствии целевого Universe или подтверждения список ID возвращается как blocker; без вызовов облака. Пользователь обязан убедиться, что Runtime публикуется именно в сохранённый Universe.

## Контракт

Официальный Open Cloud `PATCH https://apis.roblox.com/asset-permissions-api/v1/assets/permissions`, subjectType=Universe, subjectId=string, action=Use, requests=[{assetId:int64,grantToDependencies:false}]. Используем только `successAssetIds` как положительное подтверждение, `errors` как отклонённую операцию выдачи. Неизвестный ответ/отказ транспорта не равен отсутствию права. Публичный GET для проверки действующего ACL в этом Open Cloud контракте отсутствует. `Check saved grants` читает локальные подтверждения, не выдаёт их за актуальную проверку Roblox. Ручные разрешения в Creator Dashboard не появляются в локальном журнале до подтверждения через Open Cloud. Документация: https://create.roblox.com/docs/cloud/reference/features/assets и https://github.com/Roblox/creator-docs/blob/main/content/en-us/reference/cloud/asset-permissions-api/v1.json.

Храним локально в существующей game1_sounds.db (аддитивные таблицы asset_permission_settings и asset_permission_receipts; PK universe+asset); не изменяем sound_variants, WAV, прежние ID, moderation или source manifests. Дедупликация, до 50 IDs/request, до 20 batches/явный запуск, один последовательный grant; подтверждённые ID пропускаются, транспортный отказ останавливает серию. Нет новых таймеров, серверов, remotes, Sound instances и изменений Luau. Ошибка grant не уничтожает публикацию и не обнуляет текущие звуковые привязки. API-ключ никогда не отправляется UI. При смене Universe записи старого Universe не считаются подтверждением нового.

## Приёмка

- Offline: transport schema, partial/error/malformed handling, dedup/limits, scoped persistence, approved-only automation, replacement fallback, exact runtime reference gate (Preflight + Prepare), Chromium actual API adapter + SQLite. Luau untouched.
- Live Roblox NOT_RUN: проверить scope и целевой Experience, выполнить массовую выдачу. Проверить проблемные звуки на уже опубликованном DEV (перепубликация не требуется только для изменения прав). Повторить вход и проверь шаги, смену оружия и death Wooden Guardian. Затем проверить новый звук → Approved → Access granted и Preflight. Внутренние ошибки загрузки при подтверждённом grant требуют отдельной Roblox/Runtime диагностики.
