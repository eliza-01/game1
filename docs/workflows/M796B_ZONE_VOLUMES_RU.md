# M796b · Объёмные Zones / Studio Capture

Заменяет M796a polygon drawing. Зоны — объединение 1..256 явно выбранных примитивных Parts (Block, Ball, Cylinder, Wedge, CornerWedge); MeshPart, Model, Folder, Camera Parts и чужие generated markers не принимаются. Объём каждого Part определяется shape, size (XYZ) и worldCFrame (12 компонентов), включая Y и произвольный поворот. Ни общий AABB, ни плоская проекция не заменяют геометрию.

## Авторинг (Edit)

1. Создать и расположить временные Parts в Studio, выделить их через Selection. В Control Center → Zones → New zone задать имя, Capture selection → Save zone. Capture только читает геометрию: исходные Parts не перемещаются и не удаляются, аналогично Collision Capture. После успешного Save убрать временные исходники вручную; они не принадлежат реестру. Не удалять используемые ассеты.
2. Сгенерированный Model и Volume_### в `Workspace.system.Game1Authoring.Locations` — только авторинг. Anchored, CanCollide/CanTouch/CanQuery/CastShadow=false; Markers управляет видимостью. При Play и Runtime Build существующий cleanup удаляет authoring root. Для редактирования выбрать запись, Select in Studio, изменить существующие volume Parts и выделить все желаемые Parts, Capture selection → Save. ID сохраняется; Restore пересоздаёт объёмы из реестра. Delete сохраняет запись до подтверждения Bridge и удаляет только управляемый marker.
3. API `/api/locations/capture` заменяет `/draw`; существующий канал `location-authoring` переходит на schemaVersion 2. Старые плагины необходимо переустановить. `StudioPrimitiveGeometry` разделяется между Collision Capture, Collision Parts и Zones. Ни нового toolbar, ни новых remotes, ни циклов.

## Данные

`LocationStore` при первом запуске переводит `assets/manifests/locations.json` в schema 2; не меняет произвольно высоту. Если есть старые полигоны, сохраняется точная копия `locations.polygon-v1.backup.json`, сохраняются ID/имя/PlaceId и статус needsCapture, записи исключаются из Runtime до Capture + Save или Delete. Restore и Validate требуют разрешить старые записи. Generated `LocationRegistry.luau` schema 2 содержит только объёмные записи. Установочная команда вызывает существующий LocationStore для миграции до verify; патч намеренно не перезаписывает пользовательский manifest или generated registry.

M797 реализует runtime membership по точным формам (не AABB как окончательный тест), приоритеты, переходы и звук. M796b не включает runtime resolver, звуковые привязки и native приёмку. Studio Edit acceptance: rotated and stacked parts, all shapes, empty/unsupported selection, recapture, restore, delete, offline deletion retry, no authoring markers in Play. Asset collision Capture/Apply smoke required after shared primitive extraction.
