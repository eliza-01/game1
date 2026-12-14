# M817f · Fireplace attachments / Sockets UI

База: свежий дамп 14.12.2026 20:10:23, M817e. M818 зарезервирован для Land & Housing Foundation.

## Авторинг и runtime

World Interaction → Sockets: Real Estate / Location Assets / Settings. В Real Estate выбранный тип дома открывает Fireplace attachments: Fuel scale (firewood_01 + embers_01), Pot scale (cooking_pot_01). Предел 0.05–10, коэффициент 1 означает исходный масштаб ассета. L2 (`house_level2_01`) — 0.5/0.5. Все прочие типы — 1/1 до индивидуального Save. Изменение действует на новом Play/Runtime, не меняет живой экземпляр. Для остальных настроек сохраняются исходные действия редактора, активационные группы и геометрия; diagnostics и Activation раскрываются по запросу. Location Assets показывает подходящие к механике типы, в том числе зарегистрированные.

Единая JSON-конфигурация `config/mechanics/fireplace.json` хранит таймеры и разреженный `HouseAttachmentScales` по каноническому slug. GET/POST `/api/mechanics/fireplace-settings`, CAS полного состояния, атомарное сохранение/откат пары JSON и `FireplaceMechanicsTuning.luau`, проверки проекции verify.py и Runtime Builder. Mechanics сохраняет таймеры без сброса map. Отдельных реестров или схем SQLite нет.

HouseFireplaceService выбирает scale один раз при регистрации по `Game1RealEstateSlug`; HouseSocketAssetMount применяет native Model:ScaleTo к клону до grip/HEAD и создания крепления. Pivot, published ID, исходный шаблон, коллизии и USE/AIM не масштабируются. Campfire и другие пользователи mount остаются с коэффициентом 1. Новых RemoteEvents, scheduler, Parts или моделей на один камин нет. Размеры эффектов не получают отдельного коэффициента; поведение native attachments/steam проверить в Studio.

## Сверка свежего дампа

| Уровень | Model ID | Placement Bind | Fireplace socket в сохранённом FBX inventory |
|---|---:|---:|---|
| 1 | 85323924568935 | 40 | нет |
| 2 | 101423627410358 | 39 | нет |
| 3 | 128100118649742 | 39 | нет |
| 4 | 94982178890240 | 39 | нет |
| 5 | 94882722542367 | 40 | есть |

Все пять опубликованы; только L5 имеет регистрацию Fireplace USE/AIM в манифесте сокетов. L2–L4 имеют chimney, но не fireplace. Для L2 коэффициенты уже сохранены, фактическое появление дров/котла требует реального `fireplace_01_socket`, full Sync и авторской регистрации USE/AIM. Не создавать фиктивные сокеты/геометрию, не менять ID и binds. Реальный Place не приложен, raw FBX inventory не равен состоянию Workspace.

Проверены Read First, AGENTS, корневой README, текущая архитектура, текущее ТЗ, Kanban и связанные workflow. Старые baseline M796/M653 в README, M730 priority и устаревшие указания о радиусах/ручках помечены историческими. Семь разрывов Kanban history фиксируются новыми audit snapshots без реконструкции потерянных событий и без смены статусов/приёмки. Исторические отчёты не являются актуальным baseline.

## Приёмка

1. World Interaction → Sockets: L2 показывает 0.5/0.5; L5 — 1/1. Изменить/сохранить/обновить страницу, убедиться в независимости типов, вернуть исходное значение. Mechanics timers и USE/AIM не изменились.
2. На зарегистрированном L5 временно задать 0.5/0.5, начать новый Play, разжечь огонь, поставить котёл, проверить положение HEAD, переход в угли, пар; вернуть 1/1.
3. После авторинга реального L2 socket и USE/AIM повторить тест для L2; сравнить с L5 и Location campfire. Studio Play/Published Runtime NOT_RUN.

Далее M818 Land & Housing Foundation, M819 Player Arrival, M820 Procedural Settlement, M821 Inventory Persistence & Construction, M822 Respawn, M823 Real Estate Purchase — согласованный план, реализация и приёмка впереди.
