# M803k — Location Assets / Gates

Категория `gates` (Gates) добавлена в Structure после Defence. API taxonomy используется существующими редактором, регистрацией и фильтром. DecoManager содержит 19 категорий в прежней сетке 4×5; новые размещения категории идут в `Workspace.system.Game1DecoAssets.Gates`.

Существующие `gates_01`, `outpost_gates_01` остаются в Defence до явного Edit → Category → Gates → Save. Slug, Model/Mesh/Atlas ID, исходники и размещённые объекты не меняются. Перепубликация не требуется. Нет миграции SQLite, новых плагинов, Runtime-циклов или remotes. GateDoorService и LOD-политика прежние. LocationAssetStore при старте переэкспортирует options.

QA: регистрация в Gates, фильтр, смена категории без смены ID; после переустановки Game1Bridge и перезапуска Studio — DecoManager Gates, размещение в папку Gates, проверка ранее размещённых ворот. Native Studio / Published DEV: NOT_RUN.

## M803l · Web picker hotfix

Два дефекта M249: popup строился только при первом mount, а native select регистрации обновлялся только при первом заполнении; нижние категории могли находиться за границей viewport. Пересогласование по текущему taxonomy API, сохранение выбора, измерение popup при открытии и вертикальная прокрутка. Проверено в Chromium с настоящим DOM, CSS, SQLite и обработчиками API, включая смену категории в Edit, обновление справочника без перезагрузки и высоту viewport 500 px. На M803k воспроизведено обрезание меню. Host Agent пользователя и Studio не проверены. После рестарта Control Center проверить `/api/location-assets` → `options.categories` содержит `gates`, затем Ctrl+F5.
