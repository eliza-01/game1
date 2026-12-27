# M817e · Сокеты двери и растений

База: дамп 2026-12-13 21:01:42 + M817d. Не изменять Plot Bind, pivot, FBX-историю, Asset ID, коллизии или манифесты публикации. M818 (housing) не входит.

## Канон

- `door_01_hinge_socket` — ось rigid DoorAssembly и единственная идентичность Door USE/AIM. Геометрия ручек может быть отдельным мешем, 100% на hinge, без собственных сокетов. Padlock `door_01_padlock_01_inside_socket` / `_outside_socket` — только опоры модели замка.
- `door_01_handle_inside_socket` / `_outside_socket` не являются действующими сокетами. Старые неизменяемые опубликованные данные могут содержать эти кости; игрового fallback нет. В следующем FBX удалить их в исходнике, не ломая skinning/иерархию.
- `houseplant_01_socket` … `houseplant_15_socket` — опциональные технические маркеры. Старый `houseplant_010` соответствует `houseplant_10_socket`. Сохранение позиции, родителя и трансформаций.
- `land_spawn_01_socket` не удаляется из исходника. Его будущий gameplay-контракт будет в M818; он не является pivot дома.

## Ответственность и миграция

`HouseSocketContract` задаёт роли, `SocketVolumeFrames` — единое разрешение опор для серверной регистрации/repair, клиента и Studio authoring. Hinge выбирается на полотне `door`, иначе первый движущийся меш по алфавиту (как при публикации); неоднозначные/посторонние кости отклоняются. Позиция USE/AIM остаётся привязана к закрытому положению двери. Не создаём новые объёмы, промпты, remotes или циклы.

1. Остановить Play и Control Center. Применить patch, затем `python system/control-center/migrations/m817e_house_socket_names.py`. Миграция переименует старый ключ Door в данных **только если** его anchor уже hinge; перепишет ссылки на старые plant anchors. При конфликте/старой иной опоре остановится, не угадывая трансформацию. Backup `.control-center/backups/m817e-house-sockets`. Manifest и generated registry — данные пользователя, не входят в patch. Повторный запуск безопасен.
2. Установить новый Studio plugin и перезапустить Studio. Real Estate placed-sync protocol v4. Sockets → выбрать зарегистрированный дом нужного типа → `Migrate plant socket names · all copies` (в Edit, без черновика). Команда обрабатывает matching Workspace models и template в ServerStorage, проверяет дубликаты/видимый skin до изменения. Сохранить Place. Повторить для каждого типа дома со старыми именами. При обычном полном Sync канонизация происходит после проверки фактических опубликованных имён, перед swap. Исторический FBX и его metadata остаются подлинными. Реестр также применяет канонизацию при Place / Place All: новый preview нормализуется до помещения в Workspace; исходный шаблон и все существующие копии данного типа мигрируют в той же undo-транзакции. При конфликте операция прекращается без замены preview. Для сохранения физической миграции сначала сохранить основной `place/game1.rbxl`, затем экспортировать `place/game1_runtime_source.rbxlx`. Один экспорт XML не обновляет исходный RBXL. Протокол Placement v5 обязателен: старый загруженный Game1Bridge не может выполнить Place / Place All или подтвердить канонизацию. После установки плагина Reload Plugin или перезапуск Studio обязателен.
3. Для будущей публикации исходного .blend: Object Mode, Python Console: `import runpy; runpy.run_path(r"E:\RobloxProjects\game1\system\asset-manager\migrate_houseplant_source.py", run_name="__main__")`. Скрипт проверяет конфликты и веса, не сохраняет и не экспортирует автоматически. Сохранить/экспортировать осознанно. Новый дом сразу авторить по канону.

## Проверки и native gate

Offline: exact manifest/registry migration and idempotence, conflict rejection, Lua hinge selection and 15 plant names per model on doubles, source migration on doubles, affected socket/house sync regressions, verify.py and plugin syntax guard. Actual Roblox Studio and Blender NOT_RUN. Before publishing, verify E/F from both sides with closed/open/locked door, correct stationary AIM/USE, no repeated repair, plant socket names and position on all copies + template. Runtime Preflight rejects legacy plant names and duplicate canonical plant sockets in actual saved house models/templates, including FULL houses; migrate and save Place first. Runtime LOD preserves the same hinge under a technical Part. Verify fresh Runtime and published DEV. No additional settings or persistent gameplay migration aliases.
