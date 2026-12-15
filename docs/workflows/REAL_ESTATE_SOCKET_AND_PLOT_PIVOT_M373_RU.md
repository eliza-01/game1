# M373 · Канонические сокеты домов и независимые Plot pivots

**M817f · текущий контракт:** [масштаб Fireplace attachments и Sockets](M817F_FIREPLACE_SCALES_SOCKETS_RU.md). House fuel/embers и pot масштабируются на отсоединённом клоне до совмещения grip → HEAD; коэффициенты по slug дома, L2 = 0.5, default = 1. Location campfire неизменен. Секции ранних ревизий ниже описывают историческую реализацию; действующие USE/AIM — авторские OBB, дверь — единый hinge key M817e. Native NOT_RUN.

## Тип дома и точка участка

- Тип: `house_level<L>_<VV>`, например `house_level5_01`: `L` — уровень, `VV` — вариант, а не номер публикации Roblox. У нового Asset ID тот же тип.
- Позиция: `(plotIndex, houseLevel, houseVariant, spawnPivotLocalCFrame)`. CFrame сохраняется относительно `plot_NN_volume`. Это **не внешняя ссылка на модель**: удаление дома и повторная регистрация того же уровня/варианта не сбрасывают позицию.
- Для существующего Studio Bridge поле `houseSlug` сохраняется как сериализация `(level, variant)`, а не FK на зарегистрированный дом. `spawnPivotLocalCFrame` равен сохранённому `localCFrame`.
- Всегда используем авторский **проектный pivot** `house_armature`, совпадающий с pivot всех MeshPart. Никаких привязок к именованному MeshPart `house` или центру bounds.
- `land_spawn_01_socket` из старого рига не является Plot pivot. Точка участка принадлежит участку, а не костям дома.

## M663 · Plot как область активации

`$plot` в записи интеракции — ссылка на существующий Part конкретного участка. `Workspace.Plots/NN/Houses/<model>` определяет plotIndex размещённого дома. Перемещение/поворот/масштаб дома не меняет Plot. Нет сохранения копии Plot в house asset, nearest-поиска и альтернативного объёма. Для локальных внутренних зон используем House Volume, для USE/AIM — опоры сокетов. См. [M661–M663, §9](M661_M662_SOCKET_VOLUMES_SPEC_RU.md).

## Сокеты `house_armature`

Один скелет, lowercase ASCII snake_case, индексы из двух цифр (для 10+ могут быть длиннее); все перечисленные точки опциональны, за исключением сокетов реально используемой функциональности.

| Назначение | Имя / шаблон | Примечание |
|---|---|---|
| Точка этажа | `house_floor_<NN>_spawn_socket` | Например `house_floor_01_spawn_socket`; без старого `_spawn_01_socket`. Обязательна для доступного лифтом этажа. |
| Кнопка лифта | `elevator_<NN>_socket` | Например `elevator_01_socket`, не является местом назначения |
| Ось двери | `door_<NN>_hinge_socket` | Дверь и ручки могут быть отдельными MeshPart, со 100% весами на соответствующий hinge |
| Ручка | Не является сокетом (M817e) | Геометрия ручек следует hinge; взаимодействие только через Door USE/AIM на hinge. |
| Замок | `door_<NN>_padlock_<NN>_inside_socket`, `door_<NN>_padlock_<NN>_outside_socket` | Дочерние кости hinge. Имя без стороны — устаревшее и не используется |
| Сундук | `chest_<NN>_socket` | `chest_01_socket` — неподвижный mount и USE/AIM дома. Внутренние `chest_01_hinge_socket` и `chest_01_padlock_socket` принадлежат Location Asset `chest_01` (M817g). |
| Дымоход | `chimney_<NN>_socket` | Пример `chimney_01_socket` |
| Камин | `fireplace_<NN>_socket` | Пример `fireplace_01_socket` |
| Растения | `houseplant_01_socket`…`houseplant_15_socket` | M817e: двухзначный индекс, обязательный суффикс `_socket`. |

Остальные MeshPart произвольны по имени. Статические меши без весов, движущиеся дверь и ручки на hinge. Для новых FBX используется каноническое имя. Для уже опубликованных моделей M817e мигрирует имена технического носителя в Studio Edit (без изменения исторического FBX/Asset ID); см. [M817e](M817E_HOUSE_SOCKET_NAMES_RU.md).

## Общие материалы

На каждый MeshPart по умолчанию `Material + Color`; Atlas назначается опционально и персонально. `Alpha transparency` выключен по умолчанию; только явно включённая опция допускает `SurfaceAppearance`. Наличие альфа-пикселей в исходном PNG ничего не включает само собой. Политика централизована в `StudioTextureAppearance` для всех разделов.

## Коллизии

`col_mesh` не публикуется и не используется. Отдельный Collision Blueprint дома будет использовать Roblox Parts по схеме Location Assets. Коллизии не зависят от названий декоративных MeshPart или от сокетов.
