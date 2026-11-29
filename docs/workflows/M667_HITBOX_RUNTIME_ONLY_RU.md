# M667 · Hitbox Runtime Only

Статус: CODE_COMPLETE; native Studio / Published NOT_RUN. База — дамп 2026-11-29 04:36:02 + M665/M666. Приёмка сокетов отложена до совместного теста M666/M667.

## Контракт

- Studio Edit: detached canonical assembly, shared HitboxBinding, StudioHitboxMeshGeometryCache, StudioHitboxDefinitionBuilder, StudioHitboxAuthoring и StudioHitboxAssetCodec. Только здесь EditableMesh, исходные вершины, веса, грани, расчёт bounds; release на успехе/отказе. Те же компоненты, raw head union, padding, порядок body boxes, подписи v2 и oracle parity перед импортом.
- AM: Characters → Combat hitboxes · Character components → Capture Character hitboxes · Studio; LOD Manager → MNPC → Capture all FULL hitboxes · Studio. Существующие API, atomic registry compiler и сохранённые данные. Не изменять пользовательский реестр в статическом патче.
- Runtime: HitboxBinding → CharacterHitboxComponents (all-or-nothing) либо HitboxAssetDefinitions (FULL) → EntityHitboxService → HitboxRuntimeFrames/HitboxSpatialQueries. Нет чтения исходной mesh-геометрии, runtime_migration, root_bounds_fallback, session oracle. SAT, bone-local frames, headshot, damage, visual/physical collider и LOD не заменяются. Математика padding и объединения одна для Edit и runtime.
- Неизвестная или несовместимая сигнатура / отсутствующая кость / пустое определение: явный CombatHitboxError, нет combat index и tag, Damageable false. Character отклоняет новую сборку до смены прежней. MNPC прекращает невалидный spawn до AI, при FULL reacquire освобождает невалидную rig generation, оставляет запись fault без циклического retry. После корректного захвата и sync перезапустить Play/сервер.
- verify.py проверяет схему реестра и сообщает отсутствующие identity; Edit capture остаётся доступен. Production Runtime build требует все опубликованные identity и проверяет свежесть managed scripts в сохранённом place. Это не проверка точных сигнатур: их проверяет runtime Attach. Новый ассет/вариант/mesh revision — захват до публикации.

## Инвентарь базы

34 v2 entries: Human Male 13, Human Female 17, Guard 01/02, Gremlin, Warsmith по одной FULL записи. 6/6 identity присутствуют. Не утверждать точное покрытие всех вариаций, GP/Published, реальных поз и mesh revisions до нативной проверки. Реестр оставлен без изменений.

## Приёмка

1. Studio Edit: установить обновлённый plugin, sync Rojo; при необходимости Capture штатными кнопками, сохранить исходный place после sync. Не генерировать приближённые bounds.
2. Play: обе сборки Character, варианты внешности, смена/respawn, все 4 MNPC, FULL/Dummy/FULL; проверить CombatHitboxDefinitionSource=component_asset/asset, положительный count, совпадение видимых debug boxes с rig, обычные попадания и headshot (melee/bow), death/revive. Отдельно в тестовой копии отклонить несовместимую запись, убедиться в явном отказе без грубых bounds/AI и восстановить исходные данные.
3. M666: одна зарегистрированная дверь, весь цикл замка с обеих сторон, незарегистрированные сокеты недоступны; House/Plot activation, этажи, streaming, PC/mobile.
4. После синхронизации пересобрать Runtime, Published DEV повторяет те же проверки. Замеры FPS/RAM отложены владельцем. Не объявлять native PASS по Python/Lua doubles.

## Проверка и откат

Профильные Lua doubles проверяют v2 signature, yaw, decoder/oracle и component merge. verify.py и Studio plugin preflight проверяют разделение исходников и контракт. Обратный git apply возвращает код; пользовательские реестры не меняются. При возврате старого кода не смешивать ревизии Studio plugin и Rojo.
