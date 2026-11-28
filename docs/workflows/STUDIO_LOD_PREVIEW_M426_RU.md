# M426 · Studio Play — live LOD preview

LOD Manager остаётся единственным владельцем дистанций. Запись в SQLite и
`config/location_streaming.json` не меняется. Аутентифицированный GET
`/api/lod-manager/studio-preview` возвращает полный ограниченный профиль v2 (M427):
`hysteresis`, `locations` (mode, индивидуальные distances, lod1/lod2 ID), `houses` (mode, per-part lod1/hide
и опубликованный assetId), SHA256 digest. Никаких авторских путей или токенов.
Новый digest означает изменение эффективного профиля, а не новый Scan.

Game1Bridge опрашивает локальный Host Agent каждые 3 секунды **только** в
серверной симуляции авторского Place. Реплицирует один StringValue
`Game1StudioLodPreview`; при выходе из симуляции удаляет его. При сетевой ошибке
сохраняется последний полученный профиль, ошибка сообщается в Output.
M429: Bridge принимает v2; несовместимая версия сообщается в Output без
повторения одинакового предупреждения каждые 3 секунды.
`StudioLodPreviewTemplates` использует существующий loader прототипов Runtime,
один экземпляр на опубликованный Model ID, до 256 активных ID.

В Studio Play `LocationWorldStreamer` использует тот же Heartbeat, бюджет,
`LocationLodDistancePolicy` и расстояние до поверхности дома. Новый адаптер
представления работает с существующими MeshPart: FULL — исходник, LOD — локальная
нефизическая копия прототипа, UNLOADED — локальная невидимость исходника. OFF
восстанавливает видимость. Многомешевые Location Assets без безопасной
одномешевой замены и отсутствующие/невалидные LOD-прототипы остаются FULL до
порога UNLOADED. Коллизии, сокеты, эффекты и авторские Model не переписываются.
Native Workspace Streaming также продолжает действовать независимо.

Это визуальный тест дистанций, не измерение экономии памяти или сетевого трафика
готового Runtime: исходные меши остаются в симуляции. Собранный Runtime Draft и
опубликованная игра остаются на зафиксированном манифесте. Настройки native
Workspace Streaming, изменение состава Place и реальная замена FULL геометрии
на технические прокси требуют существующего Runtime Build.

## Проверка в Studio

1. Установить патч и плагин, убедиться, что Rojo подключён к авторскому Place.
2. Запустить Play, дождаться строки Studio LOD preview с хэшем профиля.
3. В LOD Manager сохранить UNLOADED одной части дома в активном FULL режиме;
   без нового Scan/Preflight и без Stop/Play проверить смену хэша и переход по
   дистанции камеры (с учётом сохранённого общего гистерезиса).
4. Включить LOD1 для части с опубликованным прототипом и проверить обе границы;
   проверить дом без LOD1 и OFF, удостовериться, что коллизии не меняются.
5. Проверить индивидуальные дистанции и режимы Location Assets. Остановить Play:
   сохранённый авторский Place не должен получить preview-объекты.
6. Отдельно проверить Runtime Draft: никаких запросов live preview, манифест
   и production template cache прежние.

## M660 · актуальный контракт

**M660 · LOD Runtime Optimization — CODE_COMPLETE, native acceptance NOT_RUN.** Location/Studio/tagged distance LOD uses CharacterSpatialRoot (custom root or HRP), no camera. Options → Static World LOD: `intervalMs` 500 (50–5000), `movementStuds` 2 (0–100, zero still skips exactly stationary). Gate accumulates 3D movement from last accepted sample. Initial/root swap/replicated warp and large discontinuity force observation. Static BVH 16-stud conservative envelope; cached threshold proof; dirty readiness/retry/cold sets and pending budget independent of gate. One shared path trie, cached house proxies, CFrame/appearance/door-motion events and bounded settling; no idle resident sweep. Queue ages by elapsed seconds (2 s), distance validity at accepted observation origin. MNPC and native Roblox streaming/render unchanged. See `docs/workflows/M659_M660_SPATIAL_RUNTIME_SPEC_RU.md`.
