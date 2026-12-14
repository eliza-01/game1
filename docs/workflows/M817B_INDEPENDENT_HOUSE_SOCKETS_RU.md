# M817b · Независимый rig_carrier дома

Статичный `house` и другие визуальные MeshParts не должны иметь веса костей.
`house_armature` — самостоятельный авторский объект с сокетами. Не удалять его
при удалении Vertex Groups. При полном экспорте FBX включать Armature и Mesh,
не отфильтровывать кости сокетов опцией Only Deform Bones. Ручной `rig_carrier`
в исходном FBX не нужен: используется существующий генератор при подготовке.

## Контракт

- Blender Inspect сохраняет `houseArmatureBones` (имена, родители, rest-матрицы),
  даже если ни один визуальный Mesh не ссылается на armature. Проекция
  `carrierBones` сохраняется в отчёте. Независимый house_armature не считается
  неиспользуемым rig. Другие armatures проверяются существующим механизмом.
- Каноническая запись берётся из `houseArmatureBones`. Для ранее сохранённых
  отчётов без поля она извлекается из существующего связанного mesh-описания.
  Никакие сокеты из имён mesh, пустых Vertex Groups или истории не выдумываются.
- Полная регистрация требует действительный непустой house_armature. Редакция
  отдельного статичного mesh (включая `house`) может не иметь armature.
  Replacement / restore одного mesh не меняют исходный rig и сокеты дома.
- UI показывает `rig_carrier` отдельно: например, 4 bones в carrier и 0 в house.
  Socket-only rig не добавляется в список визуальных частей, настройки атласов,
  LOD или Collision Blueprint. Studio Sync получает прежний контракт
  expectedCarrierBones + expectedMeshes. Полная подготовка проверяет каждый
  отдельный FBX, включая carrier, до публикации Roblox Assets.
- Скиннинг движущейся двери на hinge сохраняется; недопустимые статические веса
  по-прежнему блокируют публикацию. Исходные FBX, опубликованные ID,
  fingerprint-схема, placement, коллизии и игровые модули не меняются.

## Приёмка

1. Экспортировать дом без весов статичного mesh, с отдельным house_armature.
2. Replace full FBX / Inspect: carrier показывает все исходные сокеты,
   статичный house показывает 0. Для четырёх сокетов ожидаются chest_01_socket,
   house_floor_01_spawn_socket, house_seat_01_socket, land_spawn_01_socket.
3. Register / Save, Publish all changes, Sync entire house. Проверить кости
   в Studio и позиции сокетов. Проверить дверь другого дома, если применимо.
4. Проверить Runtime после очередной сборки; отдельное включение игровой
   семантики land_spawn_01_socket относится к будущему M818, не к M817b.

Offline: 5 новых тестов (Blender API doubles, SQLite, экспорт, Studio Sync
metadata, Node UI), регрессии M377/M379/M415/M416/M417/M412/M373/M817a/M110.
Native Blender roundtrip / Studio / Roblox upload / Published Runtime NOT_RUN.
Новый пользовательский FBX не предоставлен. MySQL live audit M817a не исправляется
и не обходится этим патчем. Старые M114 assertions о linked/empty rigs и прежней
разметке уже не соответствовали базовой версии.
