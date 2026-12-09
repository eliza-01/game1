# M796a · Zones / Bridge hotfix

> Superseded by M796b volume authoring; polygon Draw and preview retired. See M796B_ZONE_VOLUMES_RU.md.

База: диагностический архив 2026-12-09 17:52, M796. В архиве реестр зон пуст; в логе Play отмечено Markers hidden. Конкретной ошибки Draw в логе нет. M757 workspace migration сохраняется; автоматический перенос/слияние папок запрещён. Формат Location ID, manifest, registry, API paths и Runtime не меняются.

- StudioMarkerVisibility не скрывает polygon preview, даже если общий Markers OFF. Registered markers сохраняют общую настройку. После 3 точек — первая вершина или Enter; Esc/деактивация отменяют; максимум 128 точек. Повторный Draw убирает ранее оставленный preview. Новых toolbar buttons нет.
- Save повторно upsert по ID даже при неизменном fingerprint; модель строится до замены, удаляются только принадлежащие Game1 копии с этим ID. При ошибке upsert запись сохраняется со статусом ERROR (авторитетный manifest, прежний контракт), Save повторяет sync. Restore создаёт актуальные маркеры до удаления stale; чужие PlaceId не восстанавливаются.
- Delete сначала получает подтверждение Studio; при ошибке/таймауте запись и registry остаются для повторной попытки. Idempotent delete удаляет все принадлежащие Game1 копии и preview по точному ID, не создаёт папки, не затрагивает посторонние модели. Select/Delete передают PlaceId записи. Для ненулевого PlaceId нужен точный матч; PlaceId 0 — прежний wildcard для локального Place, разные неопубликованные Place невозможно отличить по ID.
- Bridge проверяет schema/action/operation/location/PlaceId и явное подтверждение closed/synchronized; блокирует двойное получение команды; 315s для draw (295s Studio + запас). В Output появляются [game1][zones] start/result/errors. Только Edit, без новых remotes, runtime loops и плагинов. Применённый M796 не меняется.

## Приёмка

После обновления Bridge и перезапуска Studio (один открытый Place, не Play): Markers OFF, Zones → Draw in Studio: 3–4 вершины видимы, замкнуть первой вершиной или Enter; Save; проверить manifest и canonical Workspace.system.Game1Authoring.Locations. Markers ON, Select. Повторный Save восстанавливает вручную удалённый маркер. Esc отменяет новый Draw, сохранённые зоны неизменны. Создать две тестовые зоны, удалить одну — остаётся вторая, реестр validate. При выключенной Studio Delete возвращает ошибку, запись не исчезает; повтор после запуска удаляет запись/маркер. Restore восстанавливает только соответствующие Place записи. Сохранить Place штатно.

Если Bridge сообщает Migrate system, действовать по M757 с резервной копией Place. Не переносить автоматически и не удалять дублирующие корни. В логах ошибки M695 native-layer worker и ServerScriptService.Script CreateToolbar не подтверждают сбой zone bridge и не исправляются этим патчем. Native Studio/DEV NOT_RUN; следующий этап M797 Environment Events/Zones только после приёмки.
