# M797b · Quiet Studio Play

База M797a. Исправляем причины известных сообщений, не фильтруем LogService/Output и не переводим настоящие ошибки опубликованной игры в print.

## Session-only persistence

PlayerLanguageService, CharacterCreationProfileStore и CharacterCreationSavedColorStore не вызывают GetDataStore, GetAsync/SetAsync/UpdateAsync в Studio Play (включая опубликованный Place, даже если API Services разрешены). Это намеренная изоляция тестовых аккаунтов от реальных данных; настройки языка, roster, XP/Gold и палитра живут в пределах текущей сессии, UI-контракт persisted=false не изменён. LanguageMenuController сообщает session-only через print в Studio. Опубликованный сервер продолжает читать/писать прежние ключи; roster и palette fail closed, CAS и revision guards неизменны; реальная ошибка языка по-прежнему допускает local preference с warning. RuntimeAcceptanceService уже разделяет Studio/DEV, не изменён.

## MONNAV

MonsterNavigationTrace при загрузке в Studio Play сбрасывает сохранённые Game1MonsterNavTrace / Game1MonsterNavRouteTrace и фильтр. Никаких изменений AI, движения, лучей, recovery или боевых параметров. Включение только по явной команде во время текущего Play; следующий Play снова quiet. Для постоянной очистки старых authored Workspace attributes есть Edit-команда ниже. В опубликованной игре trace по-прежнему не работает. Лог 19:07:19–19:07:38 также показывает цель возврата на ~43 studs выше текущего пола — отдельная проверка геометрии spawn/возврата, не фиксим навигацию в рамках cleanup.

## ServerScriptService.Script:8

Свежий диагностический архив содержит исходники Rojo, но не бинарный game1.rbxl (только метаданные). Точный исходник произвольного place-only Script не доступен. `system/verify/studio_m797b_clean_edit.luau` — одноразовая команда Edit (не runtime модуль, не новый plugin). Очищает MONNAV attributes, отключает только уникальный непосредственный Script с именем Script в ServerScriptService, если строка 8 содержит CreateToolbar и Source содержит plugin. Не удаляет и не перемещает объект, при несовпадении/дублированном имени выбирает объект(ы) для ручной проверки. Сохранить Place после успешного отключения. Не переносить plugin в ServerScriptService. При несовпадении сообщить Source/строку 8; не отключать произвольные игровые скрипты.

## Rojo 7.7.1

M797a исправляет upstream #1351, но `bootstrap.ps1` / `sync.ps1 -InstallPlugin` раньше снова вызывали `rojo plugin install` со старым bundle. Все project install paths теперь используют существующий `system/studio-plugin/install-rojo-plugin.ps1`. Он собирает официальный tag v7.7.1 и только заменяет preloadAssets на pinned commit `ad67017913a3aa908ac1ccd2443ea43533742a15`; проверяет XML module, создаёт backup старого bundle вне Plugins и сверяет SHA256 установленного файла. CLI/протокол не меняются. Запускать с закрытой Studio; нужен git и доступ к GitHub. Default path %LOCALAPPDATA%/Roblox/Plugins, при другой локальной папке указать -PluginsDirectory. В Studio Manage Plugins оставить только исправленный локальный Rojo, выключить магазинный/другую копию, не удалять чужие плагины. После официального обновления pin убрать backport. Windows build / native Studio NOT_RUN здесь.

## M797c · XML audit compatibility

Windows report: clone/fetch и `rojo build` успешны, но M797b проверял только `ProtectedString` для `ModuleScript.Source`. M797c принимает также `string`, требует ровно один модуль и одно текстовое свойство Source, сверяет встроенный код с закреплённым исходником с нормализацией переводов строк. Проверка typed Sound/PreloadAsync, backup, pin и hash сохраняются. Повторно M797b не применять; установить M797c и повторить installer с закрытой Studio. Native Windows build/Play остаются NOT_RUN до подтверждения. При несовпадении содержимого установка блокируется.

## M797d · Windows test output

Windows report 09.12.2026: Rojo XML audit, binary build, installed SHA256 и запуск Control Center подтверждены. В отрицательных XML fixtures Python reader threads падали с UnicodeDecodeError при PYTHONUTF8=1: PowerShell 5.1 может выводить локальную кодировку. Тест теперь читает bytes и проверяет конкретную причину отказа, не только ненулевой exit code. Installer и Runtime не меняются, повторная сборка Rojo не нужна. Native Studio Play и два пропущенных Lua-теста на Windows ещё не подтверждены.

## QA

Профильный `test_m797b_quiet_studio.py`: адаптированный Lua исполняет три store modules, real roster и palette, проверяет 0 cloud calls в Studio, live success/open/read/write failure и fail-closed, проверяет Edit cleanup с неоднозначностью, клиентское сообщение и installer contracts. `test_m567_navigation_trace.py` проверяет сохранённые flags и ручное enable/disable, фильтр, dedup, trace wrapper. Native: Edit cleanup + save; запустить два Play подряд, изменить язык/создать персонажа/сохранить цвет; MONNAV и четыре сообщения из задачи отсутствуют, реальные новые ошибки не скрыты. Published DEV — реальная повторная загрузка данных и сохранение, не заменять DEV Studio проверкой. Sounds M798 следующий.

## Windows / Studio: подтверждение владельца 09.12.2026

M797c installer завершился, SHA256 выведен; старый дубликат `RojoManagedPlugin.rbxm` вынесен из Plugins. Edit cleanup отключил misplaced toolbar Script и очистил MONNAV flags. Один Play log 19:35 подтвердил отсутствие четырёх исходных предупреждений, session-only и отсутствие MONNAV в переданном логе. Повторный Play и функциональная приёмка account stores / DEV отдельно не подтверждены.
