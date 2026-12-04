# M757 · Workspace.system и Location Assets

## Миграция (Edit, один раз для каждого Place)

1. Сделать обычную резервную копию исходного Place. Закрыть Play и активные режимы размещения.
2. Установить Bridge, Landscape Painter, Fire Tuner; перезапустить Studio и выполнить Rojo Sync.
3. В Edit Command Bar выполнить `assert(not game:GetService("RunService"):IsRunning()); print("[game1][M757] moved", require(game.ReplicatedStorage.Game1Shared.world.WorkspaceSystemFolders).Migrate(workspace))`. Отдельной кнопки нет.
4. Сохранить Place; выполнить новый Scan Place. Старые снимки содержат прежние пути, исторические записи не переписываются. Для Runtime сохранить новый XML-источник и запустить Preflight.

```
Workspace
  system (Folder)
    Game1Authoring
    Game1CharacterTestStands
    Game1DecoAssets
    Game1LandscapeDecor
    Game1RescueRoutes
```

Существующий `system` Folder допустим. Любые одноимённые старый/новый корни, дубликаты или не-Folder блокируют миграцию до любых изменений. Не выполняется автоматическое слияние или удаление. Перемещается сам Instance Folder, без Clone, Destroy или изменения CFrame, Attribute, Tags, MeshId, Placement ID, ObjectValue. Повторный запуск ничего не перемещает. Предварительная проверка конфликтов до перемещения. Прочие каталоги Workspace, включая Plots, Monsters и NPCs, не переносятся.

## Владельцы

- `WorkspaceSystemFolders` — shared module, также встроен в Bridge, Landscape Painter и standalone Fire Tuner; canonical creation, transitional legacy read для ещё не перенесённого Place. При создании нового корня требует завершённой миграции.
- Location/Actor spawn markers, sockets, placement owner detection, DecoManager, Landscape placement/raycast/stem snap, Character Stand, Rescue Routes и Fire suspension используют общий resolver.
- Runtime сохраняет регистрацию Location assets по slug по всему Workspace. Sway и Character Stand следят за конкретными вложенными папками через события ChildAdded/Removed, без нового polling. Rescue graph и geometry exclusion используют новый resolver.
- Runtime cleanup удаляет только Game1Authoring (включая legacy safety в старом Place), не system. Offline Preflight требует канонической структуры и соответствия свежему Scan; не меняет исходный XML. Strip удаляет Game1Authoring с прежней проверкой внешних Ref. Torch validation пропускает только служебные маркеры. Landscape unscanned-target guard учитывает новый путь.

## Location Assets

К существующим группам добавлены `water`, `grass` в Flora; `defence` в Structure. API taxonomy, список регистрации, фильтры, DecoManager и папки размещения поддерживают новые ID. Новые папки Water, Grass, Defence создаются под Game1DecoAssets по необходимости. Категории не меняют физический материал или механику; ранее зарегистрированные ассеты не переклассифицируются. База и Roblox Asset ID не меняются. Manifest обновляется при штатном запуске Control Center.

## Проверка

В Studio проверить количество и содержимое пяти папок до/после; сохранение Placement ID, ObjectValue links и мировых координат; повторный запуск; Scan, Sync и Runtime Build; маркеры, rescue, подвесные фонари и три новые категории. Offline fixture покрывает identity, конфликт, idempotence, XML strip и taxonomy. Native Studio/DEV не запускались.
