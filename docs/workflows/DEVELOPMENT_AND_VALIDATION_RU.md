# game1 — практический workflow разработки и проверки

## Актуальная база · M817x · 16.12.2026

Дамп `game1_diag_2026-12-14_20-10-23.zip` подтверждает M817e в исходниках и манифесте сокетов (revision 19). M817f — индивидуальный масштаб камина и компактный World Interaction → Sockets; код и offline-проверки, Studio/Published Runtime NOT_RUN. [Контракт и приёмка M817f](M817F_FIREPLACE_SCALES_SOCKETS_RU.md) · [KBN-0050](../kanban/specs/KBN-0050.md).

- M817x: ставни `window_NN_shutter_MM_socket` используют физический контракт двери: авторские Box-коллайдеры из Studio Sync вращаются сервером вместе с hinge по общей серверной метке времени, при открывании CanCollide выключается только на время движения, при закрывании остаётся включённым, в покое восстанавливается исходное значение. Статическое исключение M817w удалено: закрытая створка перекрывает проём, открытая — нет. Визуальный skinned MeshPart не коллизионный и не перемещается; No Collide боксы не создаёт. FBX, публикация, Model/Mesh ID, Placement Bind, USE/AIM, углы, тайминги, DoorAssembly и дверь не изменены. Offline PASS, Studio Play / Published Runtime NOT_RUN.
- M817u: Studio Sync / Real Estate скелетные door/windows: устранена ложная проверка `MeshPart.Size` против FBX v3 authored AABB при построении hinge-collision boxes. Размер и направление коллизий берутся из прежних `hingeBounds`; масштаб проверяется по расположению импортированных root Bone относительно исходных `matrixLocal` и общего `house_armature` pivot. Несовпадение Bone, отсутствие v3 bounds или некорректный scale по-прежнему блокируют Sync. No Collide не создаёт физические боксы. FBX, Model ID, Placement Bind, USE/AIM, анимация и Runtime без изменений. Требуется установка обновлённого Studio-плагина; native Studio Sync NOT_RUN.
- M817t: направление стандартных створок исправлено по нативному наблюдению L2 — ранее внутрь, теперь наружу (01 −135°, 02 +135° вместо +90°/−90°). Индивидуальные signed angles ±1–180° и скорость 0.1–5 с на каждый зарегистрированный сокет видны в отдельной секции **Asset Manager → Sockets → Real Estate → Shutter opening**, сохраняются через существующий SocketVolumeStore и требуют нового Play/актуального Rojo. Разные створки открываются без общего 0.45-секундного throttle даже одновременно; тот же hinge повторно не запускается во время собственного движения. Для дверей, сундуков, камина и других действий cooldown не изменён. FBX, веса, ID, Placement Bind, коллизии и USE/AIM не изменены. Offline PASS, Studio Play / Published Runtime NOT_RUN.
- M817s: M817r подтверждён владельцем для сундука. Дверь, сундук и ставни используют общий HouseHingeRig / клиентский active-only scheduler; сервер хранит подписанную метку времени и вращает только отдельные физические боксы. Дверь сохраняет E/F и замки. `window_NN_shutter_MM_socket` (NN 01–99, MM 01–02) — независимая интеракция E с House Activation и собственными USE/AIM; Sockets хранит signed angle ±1–180° и 0.1–5 с, defaults +90/-90° / 0.42 с. Нулевые веса двери/ставен автоматически относятся к неподвижному `rig_static`; для старой публикации нужен исходный FBX, без generated carrier. При mixed collidable mesh стационарная коллизия задаётся существующим Collision Blueprint, движущиеся Box — только по границам weighted vertices, без угадывания. Нативные skinned MeshParts исключены из статического Runtime LOD proxy. Studio Sync v5 сохраняет Placement Bind и меняет только managed rigs. Native Blender/Studio/Published Runtime для дверей и ставен NOT_RUN.
- M817r: жёсткие Location FBX с `*_hinge_socket` больше не получают веса ближайшей подвижной кости. Целиком неподвижный Mesh остаётся static; нулевые вершины смешанного меша получают только 100% на независимом техническом `rig_static` (один на rig, coverage через существующий rig_carrier). Авторские положительные веса нормализуются без добавления влияний; прежняя политика деревьев и персонажей неизменна. Real Estate: смешанный door Mesh блокируется, поскольку DoorAssembly вращается целиком; неподвижную петлю/косяк отделять в static Mesh. Исторический chest_01: 416 вершин изменены прежним planner; нужен исходный FBX и новая публикация. Native NOT_RUN.

- M817q: регрессия Block Fire в каминах домов — установка котла применяет масштаб 0.5 к размеру частиц и высоте столба текущего профиля `fireplace`, снятие возвращает 1.0; исходный профиль Fire Tuner и world offset не переписываются. Один emitter, без изменения таймеров, пара, света или уличного campfire (его прежнее переключение профилей сохранено). Native NOT_RUN.

- M817p: калибровка M817d/M817o допускает несколько Bind эталонного Plot после Prepare, использует последний проверенный capture относительно неизменной резервной копии. Отсутствие свежего Bind и все прежние проверки геометрии, публикации и остальных строк остаются блокирующими. Не повторять Prepare; продолжить существующий план через Apply. Native NOT_RUN.

- M817o: расширена существующая одноразовая миграция M817d для L2–L4 на общий authored pivot v3. В дампе 117 старых Bind (39/39/39); у L3 23 без mesh-anchor, отдельный эталон. Сохраняются текущие identity Bind и L1/L5; без изменений Place/Runtime. Перед миграцией требуется текущая v3 публикация и проверенный Studio Sync, затем эталонный Bind по каждой группе. Offline-проверки; Native NOT_RUN.

- M817n: единый Roblox visual material picker в Control Center (Real Estate, Location Assets default / MeshPart, Monsters, Character Assemblies). ★ справа от каждого материала; Favorites сверху, обе группы A–Z. Общая локальная UI-настройка браузера `game1.material.favorites`, не часть манифеста ассета; нативный select сохраняет значение и ограничения, звездочка не вызывает change/save. Object material (sound family), Roblox Studio и игровой character creation неизменны. Chromium offline renderer PASS; owner browser acceptance NOT_RUN.

- M817m: Real Estate → Manage Mesh → Texture · atlas: быстрый выбор опубликованных ★ Favorites из общего Atlas Registry, включая другие серии; существующий consumer-choice select, только выбранный MeshPart, без upload и автоматического Studio Sync. В FBX Reuse сохранён выбор опубликованных Favorites, текущая незавершённая привязка остаётся видимой. Browser/Studio acceptance NOT_RUN.

- M817l: Real Estate authoring/publication — `window_NN_shutter_01_socket` / `window_NN_shutter_02_socket` (NN 01–99) допускают жёсткий skinning створок. Независимые root Bone без дочерних костей, один MeshPart-владелец каждого шарнира; несколько створок в одном MeshPart допустимы. Неподвижная рама отдельно. Взвешенные шарниры не дублируются в rig_carrier и не входят в DoorAssembly. Для добавления/удаления шарниров — полная замена FBX. Существующие дома без ставен не требуют републикации. Только authoring и Studio Sync; открывание, USE/AIM, углы, LOD движущихся створок — следующий этап. Native NOT_RUN.

- M817k: Real Estate FBX v3 — плоские поверхности допустимы без искусственной толщины; имя меша и размер в диагностике AABB, вырожденные грани отклоняются. Studio AlignOrigin принимает плоские авторские bounds, но требует положительных размеров импортированного MeshPart. Pivot, геометрия, v1/v2 и Placement Bind не изменяются. Offline tests; native FBX/Studio NOT_RUN.

- M817j: Atlas → Versions: read-only preview current/candidate, actual dimensions, consumer impact and explicit approval, existing shared publish, historical Image ID restore without upload, domain exports. Raw ID / pinned MNPC LOD / Interface guards; explicit Studio Sync, Native NOT_RUN. [Контракт](M817J_ATLAS_REVISIONS_RU.md) · [KBN-0052](../kanban/specs/KBN-0052.md).
- M817g–i: сундук 55°, общий padlock; исправление re-entrancy; существующий upright mount. Native повторная приёмка не подтверждена.

- Real Estate: опубликованы `house_level1_01` … `house_level5_01`; 197 сохранённых Placement Bind (40/39/39/39/40). У всех 40 L1 anchor local frame = identity (миграция M817d). Публикация модели не доказывает готовность механик.
- Сокет двери = `door_01_hinge_socket`; растения = `houseplant_NN_socket`. Сырой FBX inventory остаётся историей публикации, а не доказательством Studio Sync. На L2–L4 сохранён `chimney_01_socket`, но отсутствует `fireplace_01_socket`; в текущем реестре House USE/AIM камин зарегистрирован только для L5. Не создавать фиктивные маркеры.
- `config/mechanics/fireplace.json` → immutable Luau tuning: `HouseAttachmentScales` по полному slug дома; L2 fuel/pot = 0.5, остальные по умолчанию 1. Fuel включает дрова и угли. Костёр, размеры дома, Plot Bind, коллизии и таймеры неизменны.
- Следующий согласованный этап — M818 Land & Housing Foundation; M819 Player Arrival, M820 Procedural Settlement, M821 Inventory Persistence & Construction, M822 Respawn, M823 Real Estate Purchase — планы, не реализованные контракты. M804 NPC Dialog остаётся отложенным.
- Workflow: последняя подтверждённая база + патчи; единый PowerShell check/apply/reverse-check/tests/verify; перезапуск только изменённых сервисов, Rojo оставлять включённым при рабочей синхронизации, plugin install только при изменениях плагина. Native PASS только после реальной приёмки.

Ниже — исторические записи этапов; их baseline и статус не заменяют текущую сверку.

**Исходная процедура:** 30.10.2026 · **Сверка документационных проверок:** 22.11.2026, M439. Команды выполнять из корня `game1`; это документация, не скрипт автоматического запуска.

## Локальный контур

| Назначение | Команда / путь | Контракт |
| --- | --- | --- |
| Первичная подготовка | `./bootstrap.ps1` | только отдельный проект, не поверх RobloxLineage |
| Основной Control Center | `./control-center.ps1` | HTTP `127.0.0.1:43820` по текущему README/config |
| Host Agent | `system/control-center/host_agent.py` | `127.0.0.1:43821` по default, контролируемый токен/доступ |
| Rojo sync | `./sync.ps1` | `127.0.0.1:34882` в текущем baseline |
| Studio Bridge | `system/studio-plugin/install.ps1` | сборка+Luau проверка+установка актуального плагина |
| Сцена | `place/game1.rbxl` | объекты Workspace управляются автором; Rojo не перезаписывает их трансформации |

Точные настройки допускают изменение через конфигурацию и переменные окружения. Нельзя считать ports или established plugin state в чужой Studio автоматически совпадающими с dump.

## Проверка и поставка патча

Host Agent запускается через `./control-center.ps1`. При сохранении Python-файлов в `system/control-center` Windows-процесс автоматически подхватывает правки после завершения принятых запросов и фоновых публикаций. События перезапуска видны в `.control-center/agent.log`, ошибки импорта в `agent-error.log`. Docker и Rojo продолжают работать. После перезапуска перед ручной сборкой Runtime повтори Scan Place и Preflight. Для подключения наблюдателя к ранее запущенному агенту один раз выполни `./control-center.ps1 -restartagent -nobrowser`.

```powershell
python system/verify/verify.py
python -W error::ResourceWarning -m unittest discover -s system/verify -p 'test_*.py' -q
python system/studio-plugin/validate_luau.py
```

Для затронутого JS запускать `node --check <файл>`. Для FBX: headless Blender prepare + export + reimport, проверка rest matrices, vertices, dimensions и skin; отдельно Roblox Studio model load/Play. Для Open Cloud/SQLite — dry-run либо копия БД, comparison SHA/IDs. Проверки Blender и UI нельзя подменять статическими assertion по строкам.

Для модульных изменений `system/verify` (R2) обязательны: совпадение нормального вывода `verify.py` с базой, успешные `unittest`, целевые негативные сценарии изменённого валидатора. **Ручная проверка для R2:** запустить `python system/verify/verify.py` на своей рабочей копии, проверить `$LASTEXITCODE -eq 0` (в PowerShell), наличие `verify ok` и отсутствие новых ложных сообщений; текст `verify ok` сам по себе не подтверждает успех, так как исторический скрипт может вывести его до финального `sys.exit(1)`. Проверка не должна менять данные. Studio/Control Center перезапускать не нужно, если менялся только `system/verify` и документация. После каждого патча приводить отдельный список обязательных/рекомендованных проверок, их ожидаемых результатов и непроверенных Studio-only сценариев.

**Патч:** `git -c core.autocrlf=true apply --check <path>` → `git -c core.autocrlf=true apply <path>`. При успешном `git apply` отсутствие вывода нормально. После применения проверить `git status --short` и перезапустить только затронутый сервис. На Windows команды `git apply` используют относительные пути от **корня** проекта. Логи тестов/Studio в handoff отделять от предположений.

## Минимальные сценарии Studio для регрессий

- **Character / combat:** move/sprint/backpedal/attack, multiple hitbox victims, headshot/corpse, death/respawn, экипировка, animation transition/speed.
- **NPC / monster:** idle/chase/attack/return/death/respawn, отсутствие freeze на последнем кадре, cleanup subscriptions.
- **Real Estate:** исходный размер house/door/col_mesh, published skinned bones, door optional, ServerStorage template, placed clone and scoped/full Sync, отсутствие `Parent property locked` после Undo.
- **House sockets:** ключ OWN/LOST, E/F по обе стороны двери через единый hinge key, дверь при движении, оба floor spawn, OBB AIM/USE у лифта и сундука, camera inside AIM, оба типа персонажей.
- **Atlases:** новая публикация варианта, reuse одного Image Asset ID у нескольких consumers, legacy owner/reuse, sync revision acknowledgement, отсутствие ложного UPDATE_AVAILABLE; не менять pivot/geometries у placed models.

## Безопасность данных и откат

Перед schema, publication или массовой Studio Sync операцией: snapshot `.control-center/*.db`, `assets/manifests`, выбранных source/prepared и registry. Не коммитить API ключи, токены, секреты и тяжёлые Blender/Roblox meshes в диагностические архивы. Любой rollback БД после новых публикаций может потерять связи с новыми ID — сначала провести сверку, а не вслепую восстанавливать SQLite.

## Документация при каждом изменении

Обновить только затронутые разделы текущего ТЗ/архитектуры. Исторический отчёт milestone хранить как snapshot с исходными наблюдениями. См. [правила документации](DOCUMENTATION_RULES_RU.md).

## Kanban M439 · инвариант при поставке документационных патчей

- Канонические файлы Kanban — `docs/kanban/cards/*.json`, `specs/*.md` и append-only `history/*.jsonl`. После любого изменения документа обязательна проверка SHA256/ревизии (включая Windows CRLF) через `KanbanStore.list_cards()` и `KanbanStore.export()`.
- `python -m unittest discover -s system/verify -p test_development_kanban_m339.py -q` и `... -p test_m439_kanban_docs_integrity.py -q` должны пройти; M439 добавляет вызов исходного `KanbanStore` в обычный `verify.py`, чтобы несогласованная карточка не ломала Kanban незаметно.
- Для пользовательского сценария Game1: доставка **одним блоком PowerShell** с `git apply --check` → `git apply` → обратной проверкой → профильными тестами → Luau → `verify.py` → Studio plugin install (только при изменении плагина) → **в конце** `& .\control-center-stop.ps1` и `& .\control-center.ps1` (только при изменении Control Center). Запрос Studio Play в handoff оставлять открытым, когда Studio недоступен.
- Данные `docs/workflows/*_MNNN_*` отражают этапы и не должны автоматически менять последующие политики. Смотреть [матрицу M439](../kanban/STATUS_2026-11-22_M439.md) и действующий код.
