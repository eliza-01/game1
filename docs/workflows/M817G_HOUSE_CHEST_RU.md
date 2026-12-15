# M817g — House chest · chest_01

База: дамп `game1_diag_2026-12-14_20-10-23.zip` + M817f (reverse check восстановленной базы). В исходном дампе нет опубликованного `chest_01`; в сохранённом SocketVolumeRegistry r19 нет ни одного зарегистрированного chest USE/AIM. Это не готовая нативная приёмка и не публикация FBX.

## Авторинг и регистрация

1. Location Assets → Prop: зарегистрировать и опубликовать `chest_01` штатным FBX pipeline. Для многомешевой модели нужен канонический `rig_carrier`, сохраняющий authored pivot и кости. Корпус неподвижен; крышка (wood/metal/stone при наличии) 100% на `chest_01_hinge_socket`. Опора замка: `chest_01_padlock_socket`. Не добавлять их в скелет дома. Проверить origin модели и правую ось +X, направленную вдоль линии шарнира; положительный угол вращает крышку назад от front -Z. При противоположном направлении включить Reverse в Mechanics.
2. В доме остаётся `chest_01_socket` — авторский mount и неподвижная опора существующих Activation/USE/AIM. Модель монтируется штатным `HouseSocketAssetMount.Spawn`, как дрова и котёл: HEAD, Tail → Head, мировая вертикаль, clearance=0, без placeholder. (M817i заменил отдельный полный frame M817g.) FBX публикация не создаёт автоматически USE/AIM; в World Interaction → Sockets → Real Estate зарегистрировать House Activation и chest_01_socket. Никаких дополнительных интеракций на hinge или padlock.
3. Mechanics → House → Chests · chest_01 → Settings: Open angle 55°, Open 0.4 sec, Close 0.4 sec, Reverse OFF. Настройки хранятся в существующем options.json → GameOptionsRegistry. Старые настройки сохраняются; OptionsStore автоматически добавляет недостающую группу. Новый Play после изменения.

## Runtime contract

- Реальный chest_01 из существующего LocationAssetRegistry/HouseSocketAssetMount, без новых Model ID, публикаций или физических коллайдеров. Один кешируемый прототип на slug. Удалён прежний Game1ChestPlaceholder. `Game1ChestStatus` на mount-сокете: loading, ready, диагностическая причина отсутствия модели/кости. Пока нет модели/валидного рига, E/F отключены. Если нет авторских объёмов, визуал может быть создан, но интеракция не предлагается.
- Все совпадающие копии hinge на импортированных мешах получают одинаковое вращение вокруг ширины модели, пересчитанное в локальную систему конкретной кости. Расходящиеся позиции hinge или lock, дубликат внутри одного меша, отсутствующая кость — отказ, без вымышленного pivot. Замок крепится по действующему Mount.CloneOnPivot для padlock_02; обе механики используют один PadlockService, одну политику E/F и одну визуальную систему.
- Сундук первоначально закрыт и заперт (как дверь). E снимает замок при наличии ключа, E открывает/закрывает; F навешивает замок только на закрытый неподвижный сундук. Движение не допускает повторных действий. Дверь сохраняет Game1PadlockAttached; сундук использует независимый Game1ChestPadlockAttached и Game1ChestOpen на том же доме. Быстрый E unlock → E open разрешён только тому же игроку на том же сокете. Геометрия и существующий cooldown проверяются сервером. Ключ пока DEV: в Studio тестовый флаг, вне Studio доступ разрешён, как у двери. Нет реального расхода замка/ключа, собственности или хранения вещей.
- Bone.Transform не реплицируется: сервер отправляет один signed timestamp attribute на смонтированной модели. Клиент воспроизводит переход по общему времени; открытая/закрытая модель после stream-in или позднего входа получает текущую позу. Один общий 30 Hz визуальный callback только пока движется хотя бы один сундук; в покое отключён. Нет новых RemoteEvents, постоянного обхода или физического шарнира. Модель Atomic для согласованного streaming. При unregister отменяются отложенные изменения, соединения и визуал удаляются; open/lock сохраняются при rebind того же дома, не между серверами.

## Нативная приёмка (NOT_RUN)

- После регистрации chest_01 проверить у одного дома позицию и ориентацию модели, веса крышки, угол 55°, открытие/закрытие; при необходимости Reverse. Проверить состояние Game1ChestStatus=ready. Публикация модели, skinning, ось и native CFrame не проверяются обычным Lua.
- С запертым сундуком и выключенным test key E отказывает. Включить test key: E снимает padlock_02, E открывает крышку. F отсутствует пока крышка открыта или движется; закрыть и навесить. Проверить независимость замка двери, отсутствие лишнего замка/placeholder, быстрый E и два игрока.
- Войти вторым клиентом или вернуться из streaming после открытия: поза и замок совпадают с первым. Проверить дверь и камин, затем Published DEV. Данные инвентаря/права собственности остаются будущими этапами.

## M817h · Runtime lifecycle hotfix

M817g: Studio Play FAIL (re-entrancy). `HouseSocketService` no longer treats a mounted child model as a house edit. Topology changes coalesce per house; unchanged anchors/prompts keep the existing chest, door and fireplace state. Identity changes force a rebind. Registration and root-removal cleanup run outside hierarchy callbacks; connection teardown precedes destruction. No new polling, Instances or RemoteEvents. Repeat Play, chest open/close/lock, door/fireplace, and removal/re-add of a placed house.

## M817i · Единый mount

`Mount.Spawn` принимает nil parent для подготовки и проверки рига до добавления в Workspace; при наличии parent существующие вызовы камина неизменны. `CloneAtSocket` удалён. Вертикальный сокет без горизонтального направления не получает вымышленного yaw. Замки продолжают использовать `HousePadlockVisuals` → `CloneOnPivot` → `PivotSocketMount.Align` без изменений. Studio Play / Published Runtime NOT_RUN.
