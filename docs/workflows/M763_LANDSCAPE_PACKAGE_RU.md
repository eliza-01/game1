# M763 · Landscape Painter — комплектация плагина

Лог Studio 05.12.2026: `DecoAssetLoader` не находит `StudioLocationVisualAppearance` при запуске standalone Landscape Painter. Источник — неполный `system/landscape-plugin/plugin.project.json`, а не отсутствие исходников в проекте. Добавлены алиасы трёх уже существующих модулей: StudioLocationVisualAppearance, StudioPlacementAppearanceOverride, StudioRetiredColMeshCleanup. Без копирования алгоритмов или изменения размещения.

Общий `validate_luau.py` перед сборкой обоих Rojo-пакетов проверяет прямые однострочные `require(script.Parent.Name)` во всех объявленных модулях, включая общие алиасы. Это узкая статическая проверка, не полный Luau parser, не проверяет динамические require. Профильный тест воспроизводит исходный дефект и пропуск транзитивной зависимости.

Установка: закрыть Studio, применить патч, выполнить профильные тесты, `system/landscape-plugin/install.ps1`, открыть Studio. Bridge не требует переустановки, Runtime и Control Center не меняются.

Отдельная ошибка M757 `Migrate system in Edit Command Bar first` означает оставшиеся legacy-корни. Выполнить штатную миграцию из `M757_WORKSPACE_SYSTEM_RU.md` с резервной копией Place; конфликтующие корни не объединять. После миграции сохранить Place, Scan Place. Автоматический обход защиты не добавлен.

`expected exactly one upper-body bridge` — отдельная проверка `upper_mask` в `system/tools/native_layer_trial.py`. Нужны конкретная заявка native-layer и дерево authored bones; не отключать проверку и не менять скелет наугад. `203785492` — ранее известный ID с несовпадением типа; не найден в исполняемых исходниках дампа. ConnectFail — отдельная ошибка доступности агента. Эти проблемы данным патчем не исправляются.

Нативный запуск Studio и сборка Rojo на Windows: NOT_RUN. KBN-0042 и этап Evolution остаются без изменений.
