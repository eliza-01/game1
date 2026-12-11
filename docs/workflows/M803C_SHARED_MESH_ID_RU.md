# M803c · Place Registry: shared Mesh ID

Дамп 2026-12-11 17:20:50: `christmas_tree_01` (Model 134562114875868) и `christmas_tree_03` (Model 72595773338149) имеют общий визуальный Mesh ID 76374875430563 в `location_asset_mesh_id_inventory`. Старый сканер выдавал ambiguous и отображал первый slug.

- Для общего Mesh ID проверяем уже существующие Deco placement stamps: ближайшая граница Ownership.ForPart, Placement ID, slug или alias, уникальная историческая публикация по Game1DecoPublishedModelAssetId. Полный состав MeshParts сверяется с существующим History (включая узкое исключение retired static COL). Имена, атлас и один общий Mesh ID не являются доказательством. Nested ownership и конфликт stamps блокируют идентификацию. Перед записью повторно проверяются stamps, граница и геометрия.
- Если владельца нельзя доказать, Scan передаёт `slug=""`, `candidateSlugs` (2+ разных зарегистрированных slug), `ambiguous=true`, `canRepair=false`, `canSync=false`. Старые schema v1 отчёты остаются читаемыми. Place Registry показывает отдельную группу Unresolved, без фиктивного текущего Mesh/Texture; Select in Studio доступен. LOD Manager отображает кандидатов отдельно от фактического count; общий ambiguity учитывается один раз. Runtime Builder не компилирует такой объект, пока хотя бы один кандидат включён в streaming. Явное Off обоих оставляет объект в Workspace. Существующий контракт protected external owners не меняется.
- Нет перепубликаций, миграций данных, новых плагинов, Runtime-циклов или remotes. Не исправляем вручную скопированные/противоречивые stamps и не угадываем принадлежность незарегистрированного raw MeshPart. Отдельная политика Collision Capture не ослабляется.

## Приёмка

1. После установки Game1Bridge и перезапуска Studio (Edit) выполнить новый Scan Place. Проверить обе группы: правильно stamped _01 и _03 разделены; Select in Studio выбирает соответствующую Model.
2. На копии Place с конфликтующими или отсутствующими stamps проверить Unresolved, блокировку Repair/Sync и отсутствие автоматической правки. Вернуть исходный Place.
3. Проверить LOD Manager после Scan: отдельные counts; неопределённые кандидаты не разрешают Runtime streaming. Не выполнять массовый Sync до проверки сканирования.

Офлайн: реальные Lua-функции resolver и full-inventory comparator с doubles; API validation; immutable SQLite snapshot и Runtime guard; Luau preflight guard. Native Studio и Published DEV NOT_RUN; дамп не содержит .rbxl(x) и фактических stamps размещений. Исходный Place не менялся.
