# M817d · Перенос старых Bind Level 1 на общий pivot M377

## Диагноз и область изменения

Свежий дамп 2026-12-13 21:01 содержит 197 Bind, включая 40 L1 Plot 01–40. В L1 все старые `houseAnchorLocalCFrame` ненулевые, с поворотом около +90° по X. Предыдущий L1 использовал `authoredPlacement.version=2`; новый опубликован с v3 и `rig_carrier` (Model ID 85323924568935, visual house Model ID 107662612860215). Размер и origin изменились. По подтверждению владельца standalone, вставка из Asset Manager и ServerStorage корректны; неправильный поворот возникает только после Place. Текущий Capture и Preview используют `Model:GetPivot()` без старого mesh-anchor (M373/M377). Это правильный активный контракт; не возвращаем legacy в Studio/Runtime.

## Безопасная одноразовая процедура

1. Сохранить резервную копию Studio Place. Остановить Host Agent (Control Center). Запустить `python system/control-center/migrations/m817d_rebase_house_placement.py --prepare --reference-plot 1`. Проверяет текущую публикацию v3, ровно 40 старых L1 Bind, создаёт SQLite backup через backup API и копию placement manifest в `.control-center/backups/m817d-level1-pivot`. Действующая база не переписывается. Повторное Prepare запрещено, чтобы не потерять старый эталон.
2. Запустить Control Center, Studio Edit. Real Estate: убедиться, что Level 1 полностью Sync с текущим опубликованным rig_carrier. В Plot 01 поставить дом через Place, поправить ориентацию, высоту и положение относительно участка; оставить прежний масштаб (в дампе 1). Выделить весь Model `house_level1_01`, не отдельный MeshPart. **Bind selected Model ровно один раз**. Не редактировать другие Bind/публикацию между этапами. Проверьте Place для Plot 01.
3. Остановить Control Center. Запустить `python system/control-center/migrations/m817d_rebase_house_placement.py --apply`. Успешный первый запуск: Updated 39 L1 binds. Повторный запуск: Updated 0. Запустить Control Center. Ctrl+F5. Проверить сначала Place на нескольких участках с различным направлением, затем Place all именно L1. Проверить сокеты/ориентацию/высоту/масштаб и collision blueprint, повторно сохранить Place и пересобрать Runtime.

Математика: для старой строки `A = oldPlotLocal * oldHouseAnchor`; по эталону `D = inverse(Aref) * newPlotLocalRef`. Для каждой другой строки `newPlotLocal = A * D`, с нормализацией переноса D по масштабу эталона и обратным применением масштаба строки. `world = plot * newPlotLocal`, `houseAnchorLocal = identity` (текущий контракт), revision +1. Сохраняются относительные авторские кадры и масштаб, Plot ID, anchored. Положение нового pivot закономерно отличается от старого; ни точное физическое совпадение изменившейся геометрии, ни высота над реальным Terrain без Studio не гарантируются.

Apply отклоняет изменения публикации, списка Bind, остальных строк, некорректный эталон (в том числе повторный Bind лежащего дома, изменение масштаба). Записи обновляются одной SQLite-транзакцией; экспорт через существующий RealEstatePlacementStore. При сбое экспорта повторный Apply безопасен. Остальные 157 строк не изменяются. Восстановление из backup согласовывать отдельно: не заменять целиком рабочую БД после новых операций с недвижимостью. Не редактировать опубликованные модели, шаблоны, коллизии, FBX или Runtime код.

## Проверки

6 новых тестов; M229 (6), M373 (3), M377 (7), M416 (4), M817c (1) — 27/27. Verify.py PASS. На копии SQLite из дампа — имитация reference capture через существующий Bind, 39+1 L1, 157 нетронутых, 197 записей в canonical export, повторный Apply 0. Native Studio / published Runtime NOT_RUN. Эталонные координаты обязан подтвердить автор в Studio; дамп не содержит актуальный FBX или Place с живой геометрией.
