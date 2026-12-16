"""House mechanics technical maps grounded in the current HouseSocketContract.

Each card can carry its own script references. The same card shape can later be
used for NPC/Monster actor-specific entries (scope='asset', assetId=slug).
No runtime logic or source code is duplicated here.
"""


def card(identifier, title, kind, summary, sockets, sections, sources):
    return {
        'id': identifier, 'title': title, 'kind': kind, 'scope': 'shared',
        'summary': summary, 'sockets': sockets, 'sections': sections,
        'sources': sources,
    }


ITEMS = [
    card('socket-registry', 'Сокеты · обнаружение и доступ', 'Контракт',
         'Только реальные Bone/Attachment у размещённого дома; сервер проверяет каждое действие.',
         ['HouseRig', 'HouseSocketContract.Definitions'], [
             {'title': 'Подключение', 'lines': [
                 'Дом определяется по Game1RealEstateSlug; в Studio разрешён авторский HouseRig с реальными известными сокетами. Шаблонные модели в Runtime не обслуживаются.',
                 'HouseSocketService один раз индексирует распознанные Bone/Attachment по точным именам HouseSocketContract. При изменении структуры выполняет адресное обновление, без покадрового обхода Workspace.',
                 'Для интерактивных сокетов сервер создаёт ProximityPrompt и принимает HouseSocketInteract. Клиент передаёт сокет и E/F, а сервер заново проверяет принадлежность дому, разрешённое действие, Activation/USE/AIM и cooldown 0.45 с.',
                 'M663: общий SocketSpatialRegistry индексирует XZ bounds Activation OBB по событиям; existing Plot индексируется один раз на участок, все его подписанные сокеты используют общую группу; E/F используют одну запись. Клиент проверяет только локальные группы и точные USE/AIM, без глобального периодического обхода.',
                 'На мобильном клиенте выбранный вариант вызывается касанием; отдельной клиентской логики исполнения действий нет.',
             ]},
             {'title': 'Стабильность', 'lines': [
                 'Выгрузка или удаление модели очищает созданные prompts, эффекты и соединения.',
                 'Неизвестные имена, дубликаты и отсутствующие необходимые сокеты не подменяются вымышленными координатами. Отсутствующие имена записываются в Game1RuntimeMissingSockets.',
                 'HS показывает Activation/USE/AIM и Active/Sleeping. Sockets → Settings содержит общий OFF/ON. Геометрия регистрируется в Studio Edit Mode; незарегистрированные взаимодействия отключены.',
             ]},
         ], ['socket-contract', 'socket-service', 'socket-discovery', 'socket-prompt', 'socket-volume-geometry', 'socket-volume-bindings', 'socket-volume-authoring', 'socket-volume-store', 'socket-authoring-doc', 'socket-spatial-registry', 'spatial-envelope-grid', 'socket-lod-architecture-spec']),
    card('door', 'Дверь · шарнир и Volume', 'Взаимодействие',
         'Единственная регистрация Door: E открыть/закрыть/снять замок, F навесить; общие Activation/USE/AIM проёма.',
         ['door_01_hinge_socket'], [
             {'title': 'Последовательность', 'lines': [
                 'DoorAssembly группирует меши и физические боксы. Двигаются только взвешенные вершины door_01_hinge_socket; нулевые веса закреплены на неподвижном rig_static.',
                 'Сервер публикует состояние и метку времени. Общий HouseHingeVisualController вращает кости через Bone.Transform на 90° за 0.42 с; MeshPart и его pivot не двигаются.',
                 'При ОТКРЫВАНИИ только физические боксы полотна временно теряют CanCollide; при завершении восстанавливается исходное значение. Визуальный MeshPart не коллизионный.',
                 'При ЗАКРЫВАНИИ CanCollide не выключается: полотно остаётся коллизионным и во время движения. Коллизии прочих частей дома не затрагиваются.',
                 'Иконка атласа показывает результат действия: открыть → открытая дверь, закрыть → закрытая дверь. Текст не рисуется поверх готового спрайта. При установленном замке E сначала снимает замок через тот же проём. Во время движения E/F недоступны.',
             ]},
             {'title': 'Защита', 'lines': [
                 'E доступно при попадании root в Activation и USE и пересечении AIM проёма; сервер повторяет геометрию и проверки состояния.',
                 'Движение двери, коллизии дома и socket-регистр — отдельные ответственности.',
             ]},
         ], ['socket-contract', 'socket-service', 'door-service', 'hinge-service', 'hinge-rig', 'chest-visual', 'door-actions', 'padlock-service', 'padlock-visuals', 'socket-volume-frames', 'house-state-icons', 'socket-authoring-doc']),
    card('shutters', 'Ставни · отдельные створки', 'Взаимодействие',
         'Каждая авторская створка открывается независимо, общая механика двери и сундука.',
         ['window_NN_shutter_01_socket', 'window_NN_shutter_02_socket'], [
             {'title': 'Подключение', 'lines': [
                 'Для каждой существующей weighted hinge зарегистрируйте USE/AIM и общий House Activation через Sockets в Studio.',
                 'E открывает и закрывает. В Control Center → Sockets задаются подписанный угол и время, по умолчанию -135/+135° и 0.42 с.',
                 'Нулевые веса неподвижны; смешивание независимых hinges запрещено. В Runtime скелетные MeshParts не заменяются статическими LOD прокси.',
                 'CanCollide создаёт отдельный физический Box каждой створки по authored hinge bounds; сервер вращает его вместе с Bone по общей метке времени. При открывании CanCollide выключается на время движения, при закрывании остаётся включённым, в покое восстанавливается исходное значение. Визуальный MeshPart никогда не коллизионный.',
             ]},
         ], ['socket-contract', 'socket-service', 'hinge-service', 'hinge-rig', 'chest-visual', 'socket-volume-store']),
    card('padlock', 'Дверь · навесной замок', 'Состояние двери',
         'Состояние Door, без отдельной регистрации или объёмов. E снять замок, F навесить на закрытую дверь при наличии ключа.',
         ['door_01_padlock_01_inside_socket', 'door_01_padlock_01_outside_socket'], [
             {'title': 'Состояние', 'lines': [
                 'Только зарегистрированная Door с реальной опорой замка получает состояние Game1PadlockAttached; прежнее начальное состояние закрытой двери true. Кости замков — только визуальные опоры. Обе стороны управляют одним состоянием дома через тот же проём.',
                 'Снять замок (E) — иконка открытого замка; навесить замок (F) — иконка закрытого замка. Навесить замок на открытую или движущуюся дверь нельзя.',
                 'Серверная проверка ключа сейчас заглушка: вне Studio она пропускает игрока, в Studio используется Game1HouseTestKeyOwned; это ещё не инвентарь MMORPG.',
                 'M682: на desktop замок расположен над дверью; на мобильном фиксированный горизонтальный ряд над skill arc: замок слева, дверь справа; спрайты без дополнительной подложки. При нажатии уменьшается только визуал иконки (90%), не hit area.',
                 'Опубликованный padlock_02 устанавливается на оба доступных сокета за padlock_01_hole_socket; оба замка снимаются одновременно, без коллизий.',
             ]},
         ], ['socket-contract', 'socket-service', 'door-actions', 'padlock-service', 'padlock-visuals', 'house-state-icons', 'fireplace-mount']),
    card('elevator', 'Лифт · переходы между этажами', 'Взаимодействие',
         'E/F выбирают доступный этаж; координаты назначения берутся только из spawn-сокета.',
         ['elevator_01_socket', 'elevator_02_socket', 'elevator_03_socket'], [
             {'title': 'Маршруты', 'lines': [
                 'Этаж доступен только если существуют и elevator_NN_socket, и house_floor_NN_spawn_socket. Последовательность этажей 1–3 без пропусков.',
                 'В двухэтажном доме на 1-м этаже E → 2, на 2-м E → 1. При трёх этажах E ведёт выше, F — ниже, когда есть соответствующее направление.',
                 'Кнопка elevator_NN_socket не является координатой назначения. Сервер берёт CFrame целевого house_floor_NN_spawn_socket, переносит персонажа и обнуляет скорости.',
                 'После успешного перехода CharacterCameraSync отправляет направление только владельцу персонажа; наклон и zoom камеры сохраняются.',
             ]},
             {'title': 'Проверки', 'lines': [
                 'Для каждого этажа зарегистрированные Activation/USE/AIM; серверный cooldown — 0.45 с.',
                 'Если нет нужного этажа, кнопка действия не предлагается; клиент не может создать новое направление через RemoteEvent.',
             ]},
         ], ['socket-contract', 'socket-service', 'elevator-service', 'elevator-policy', 'spawn-orientation', 'camera-sync', 'teleport-camera-doc']),
    card('floor-spawn', 'Spawn · точка и направление этажа', 'Опора',
         'Реальный Bone задаёт положение и направление персонажа Tail → Head.',
         ['house_floor_01_spawn_socket', 'house_floor_02_spawn_socket', 'house_floor_03_spawn_socket'], [
             {'title': 'Ориентация', 'lines': [
                 'На destination spawn сервер применяет HouseSpawnOrientation.Upright: для Bone использует направление Blender Tail → Head, затем проектирует его на горизонтальную плоскость.',
                 'Камера получает тот же heading, а ControllerManager — FacingDirection. Невалидное горизонтальное направление запрещает телепорт.',
                 'Сокеты этажа не интерактивные: игрок нажимает на elevator_NN_socket, а не на spawn.',
             ]},
         ], ['socket-contract', 'spawn-orientation', 'elevator-service', 'camera-sync', 'teleport-camera-doc']),
    card('chest', 'Chests · chest_01', 'Взаимодействие',
         'Реальная модель сундука, крышка на 55°, общий механизм навесного замка. Хранилище ещё не подключено.',
         ['chest_01_socket'], [
             {'title': 'Модель и действие', 'lines': [
                 'chest_01 из Location Assets монтируется по chest_01_socket. Внутренние chest_01_hinge_socket и chest_01_padlock_socket принадлежат ассету, не дому.',
                 'E открывает/закрывает крышку либо снимает установленный замок. F навешивает padlock_02 только на закрытый неподвижный сундук. Проверка ключа общая с дверью; состояния независимы.',
                 'Настройки: угол 55°, время открытия/закрытия и обратное направление. Клиент анимирует все копии hinge из общей серверной метки времени. Нет физического шарнира и постоянного обхода.',
                 'Для действий нужны реальный опубликованный chest_01, валидные кости и существующие Activation/USE/AIM. Без них действие недоступно. Хранение предметов и постоянное владение не реализованы.',
             ]},
         ], ['socket-contract', 'socket-service', 'chest-service', 'chest-rig', 'chest-visual', 'door-actions', 'padlock-service', 'padlock-visuals', 'chest-doc']),
    card('chimney', 'Дымоход · дым', 'Эффект',
         'Дымоход включается только пока в камине есть дрова или угли; отдельного действия нет.',
         ['chimney_01_socket'], [
             {'title': 'Поведение', 'lines': [
                 'HouseSocketEffects.StartSmoke создаёт ParticleEmitter с Rate=12, Lifetime=2.7–4.3 и Speed=2–4.5; HouseFireplaceService.BindChimney выключает его без топлива.',
                 'Эффект привязан к chimney_01_socket и удаляется при unregister дома. Взаимодействие с дымом не предусмотрено. M659: дым не входит в интерактивный индекс; связь с топливом и общий OFF M658 сохраняются.',
             ]},
         ], ['socket-contract', 'socket-service', 'socket-effects']),
    card('fireplace', 'Камин · огонь, угли и готовка', 'Взаимодействие',
         'E/F управляют одним fireplace_01_socket: дрова, котёл, ингредиенты, блюдо и таймеры живут на сервере.',
         ['fireplace_01_socket'], [
             {'title': 'Последовательность', 'lines': [
                 'Пустой socket предлагает E «Разжечь огонь». Проверка дров пока stub, но расход 5 дерева визуализируется общей плавающей нотификацией ресурсов.',
                 'После розжига на socket ставится firewood_01, загораются Fire и PointLight. По умолчанию через 120 секунд огонь гаснет и заменяется на embers_01 ещё на 120 секунд; интервалы настраиваются во вкладке «Настройки».',
                 'Пока лежат именно дрова, E предлагает поставить cooking_pot_01. На углях/огне котёл не исчезает и может продолжать стоять даже после полного затухания.',
                 'Если котёл пуст, E добавляет stub-ингредиенты (морковь, лук, картофель). По умолчанию готовка занимает 30 сек на огне и 60 сек на углях (настраивается); готовность сообщается отдельным клиентским уведомлением владельцу блюда.',
                 'Если котёл пустой, F убирает его. Во время готовки убрать котёл нельзя; при готовом блюде E заменяется на «Забрать блюдо».',
             ]},
             {'title': 'UI и индикация', 'lines': [
                 'Окно огня/готовки использует общие Activation, USE, AIM объёмы. Сворачивание InformativeWindowDock и серверные таймеры сохранены.',
                 'Визуальные модели загружаются из Location Registry с индивидуальными Material / Color / Atlas. Как спавн персонажа, монтаж использует HouseSpawnOrientation.Upright (Bone Tail → Head, мировой +Y), но с clearance=0. Точка grip у авторского rig_carrier или единственного MeshPart совмещается с HEAD fireplace_01_socket через BoneModelMount.Place. При ошибке загрузки расход не происходит.',
                 'World Interaction → Sockets → Real Estate: отдельные множители дров/углей и котла на slug дома. Масштаб применяется к detached clone до совмещения HEAD; campfire, замки и шаблоны остаются 1×.',
                 'Встроенный cooking_pot_socket принадлежит модели cooking_pot_01, а не реестру сокетов House. Пар запускается только когда котёл стоит на активном источнике тепла. Эмиттер всегда работает вверх по мировому +Y.',
                 'M659: HUD использует тот же локальный реестр, что E/F. При выходе за USE состояние сворачивания сбрасывается; удалённые огни не перебираются.',
                 'Все состояния реплицируются через атрибуты fireplace socket; клиент только рисует HUD и визуализацию расхода ресурсов.',
             ]},
             {'title': 'Общий движок для костров', 'lines': [
                 'Костёр campfire_01 определяется только по опубликованному Location Asset, а не как часть House. Его fire_socket включает огонь и взаимодействие по USE/AIM, а cooking_pot_01_socket задаёт только HEAD установки котла, без своей зоны взаимодействия. Debug использует отдельный CampfireSocketContract.',
                 'Пламя костра по умолчанию горит 120 сек, затем сразу гаснет (время настраивается). Костёр не создаёт firewood_01 и embers_01. Котёл сохраняется после затухания и убирается только без готовящегося/готового блюда.',
                 'M716: один Block Fire ParticleEmitter и PointLight переключают профиль открытого костра / камина под котлом. Fire Tuner сохраняет оба профиля в Place; сервер управляет видимостью и таймером, при снятии котла таймер не сбрасывается.',
                 'У campfire cooking_pot_01_socket вертикальная ось без горизонтального heading: положение берётся строго из HEAD, направление по горизонту — из pivot самого размещённого костра. Без искусственного вертикального смещения.',
                 'Дымоход дома испускает дым только при наличии дров или углей; костёр дымохода не имеет.',
             ]},
         ], ['socket-contract', 'socket-service', 'fireplace-service', 'fireplace-mount',
             'campfire-service', 'campfire-socket-contract', 'socket-debug-server', 'socket-debug-client', 'fireplace-config', 'block-fire-profile', 'fireplace-status', 'informative-window-dock', 'socket-spatial-registry']),
    card('houseplant', 'Растения · точки декора', 'Опора',
         '15 опциональных маркеров в авторской модели, без интерактивности.',
         ['houseplant_01_socket … houseplant_15_socket'], [
             {'title': 'Контракт именования', 'lines': [
                 'Все 15 опциональных маркеров: houseplant_01_socket … houseplant_15_socket. Существующие маркеры переименовываются в Studio без изменения координат.',
                 'В HouseSocketContract эти точки не создают prompts или игровой эффект. Само их наличие не означает автоматически размещённое растение.',
             ]},
         ], ['socket-contract', 'socket-authoring-doc']),
    card('plot-pivot', 'Plot · авторские координаты дома', 'Авторинг',
         'Позиция дома привязана к участку, а не к опубликованному Model ID.',
         ['house_armature', 'plot_NN_volume'], [
             {'title': 'Позиционирование', 'lines': [
                 'Размещение хранит (plotIndex, houseLevel, houseVariant, spawnPivotLocalCFrame) относительно plot_NN_volume. Замена опубликованной модели не должна переносить дом.',
                 'Общий pivot берётся из авторского house_armature, совместного с MeshPart. land_spawn_01_socket не является Pivot участка.',
                 'M619: Location LOD использует spatial index по pivot; HouseVisualAdapter пока сохраняет независимые расстояния до bounds каждой части. См. Mechanics → LOD.',
                 'Сокеты должны существовать в FBX, Lua не создаёт отсутствующие Bones. Коллизии авторятся отдельным Collision Blueprint, независимо от сокетов.',
             ]},
         ], ['socket-authoring-doc', 'socket-ownership-doc']),
]


# M447: per-card audit findings. Runtime behavior is unchanged by this
# documentation-only table; avoid conflating project authoring with MMO save.
OPEN_ISSUES_M447 = {
    'socket-registry': [
        'Сокеты и runtime prompts существуют в модели Place, а не в постоянной базе интерактивных объектов. При пересоздании HouseSocketService очищает регистрацию; для stateful подсистем нужен restore/rehydrate контракт.',
        'Проверить в Studio Play/Runtime Build изменения структуры дома, повторную регистрацию, StreamingEnabled и отсутствие дублированных prompts; статический тест не заменяет проверку Place.',
    ],
    'door': [
        'Game1DoorOpen и метка времени хранятся в атрибутах живой модели, а не в DataStore/таблице состояния дома; после нового сервера/пересоздания модели положение не гарантируется.',
        'Не реализованы серверная авторизация владельца/жильца, долговременное состояние двери и восстановление анимации после reload. В Studio Play проверить восстановление коллизии после открытия/cleanup, закрытие без отключения коллизии, обе ручки, проход сквозь полотно во время открытия и двух клиентов.',
    ],
    'shutters': ['Нативная проверка каждой створки, неподвижной рамы, коллизии и двух клиентов; постоянное состояние не реализовано.'],
    'padlock': [
        'Проверка ключа — заглушка: в опубликованной игре не проверяется реальное владение предметом. Нужны inventory, права владельца дома и атомарная операция навесить/снять.',
        'Game1PadlockAttached — текущий атрибут модели, не постоянная запись. Проверить монтаж опубликованной модели, видимость обеих сторон и Game1PadlockVisualStatus в Studio Play.',
    ],
    'elevator': [
        'Реализован телепорт, а не физический движущийся лифт; сервер не сохраняет этаж/контрольную точку игрока в постоянный профиль.',
        'Проверить collision-safe посадку, StreamingEnabled, повторные E/F, персонажей разного роста, camera heading на ПК/мобильном и мультиклиент.',
    ],
    'floor-spawn': [
        'Авторские координаты spawn не являются сохранённым местом входа игрока; нужна отдельная политика restore/checkpoint перед сохранением персонажа.',
        'Требуется фактический Studio Play тест Bone Tail → Head, горизонтального heading, переезда модели дома и разных этажей.',
    ],
    'chest': [
        'M817g: крышка и навесной замок реализованы; содержимое, реальное владение ключом, права доступа и постоянное состояние не реализованы.',
        'Для MMO нужны inventory transactions, cooldown/антидублирование награды, права доступа, сохранение и проверка двух игроков.',
    ],
    'chimney': [
        'Дым является только визуальным эффектом server session: отдельное состояние в БД не хранится, после нового сервера определяется заново по текущему топливу.',
        'Проверить в Studio Play переходы firewood → embers → empty, unload/re-register дома и отсутствие второго ParticleEmitter.',
    ],
    'fireplace': [
        'Топливо, котёл, фаза приготовления, cookOwner и оба таймера хранятся в HouseFireplaceService.states. DataStore/SQLite restore для live-состояния отсутствует; Unregister очищает их даже при повторном обнаружении того же дома.',
        'Ресурсы wood/carrot/onion/potato и +1 блюдо пока не меняют настоящий инвентарь: уведомления подтверждают только stub-событие. Требуются серверный баланс, atomic spend/grant и защита от повторных запросов.',
        'Таймер готовки планируется один раз через task.delay на старте. При окончании топлива готовка не приостанавливается и при переходе firewood → embers не пересчитывает скорость: нужна явная heat-aware политика.',
        'Забрать готовое блюдо может другой игрок в зоне действия: cookOwner используется для уведомления, но ветка получения не проверяет owner. Нужна формальная политика владения/общего блюда.',
        'Не проверены в опубликованном Runtime Place и на Mobile: восстановление после re-register, размещение авторского pivot/HEAD, Fire/PointLight профили, дым и два одновременно готовящих игрока.',
    ],
    'houseplant': [
        'Сокеты — только авторские маркеры: автоматическое создание, ресурсная стоимость, выращивание, уход/сбор и persistent plant state отсутствуют.',
        'Если появится механика посадки, привязка должна быть к идентичности участка и socket, а не к имени MeshPart или текущему клиенту.',
    ],
    'plot-pivot': [
        'Сохранение plot/house placement в авторских данных не означает MMO-владение участком, покупку, права жильцов, player/world DataStore или восстановление мебели.',
        'Нужно проверить Runtime Build, replacement/LOD и сохранность pivot/сокетов после перепубликации; до этого не считать authoring SQLite игровой persistence.',
    ],
}

# Current OBB authoring/runtime; native acceptance tracked separately.
SOCKET_VOLUME_PLAN = {
    'socket-registry': ['M661: единый AM Sockets → Settings / Real Estate / Location Assets; RS Edit → стандартные Parts Move/Rotate/Scale → Register через Bridge. Activation OBB, SpatialEnvelopeGrid query ячейки, сон групп без игроков.', 'M664: RS список областей и сокетов → Install/Edit одного сокета → Register; AM компактный список статусов и раскрываемая диагностика.', 'M661: USE/AIM OBB на костях; математическое наведение, без сфер, occlusion и mesh raycast. Server recheck Activation/USE/AIM и механических прав.'],
    'door': ['M663: Activation = existing Plot по явному участку размещения, не локальная геометрия дома. M662: одна интеракция на проём, USE по обе стороны, тонкий AIM на основании петли. Rest-frame кости остаётся неподвижным; полотно не определяет AIM.', 'M817e: единственное действие и опора USE/AIM — hinge. Копии hinge на отдельных мешах разрешаются по владельцу публикации (door, иначе первый движущийся меш по имени), без сокетов ручек.'],
    'shutters': ['M817s: House Activation, независимые USE/AIM на rest-frame каждого window_NN_shutter_MM_socket; угол и время в Sockets.'],
    'padlock': ['M666: замок — состояние единственной Door, отдельный Install Padlock удалён. Activation/USE/AIM принадлежат Door. HouseDoorActions формирует E/F для сервера и HUD; mount bones сохранены.'],
    'elevator': ['M662: USE/AIM отдельно на этаж, House Activation; старое определение этажа по высоте удалено. Destination spawn и E/F сохраняются.'],
    'floor-spawn': ['Не интерактивный сокет; сохраняется как опора назначения, без USE/AIM.'],
    'chest': ['House Activation, USE/AIM на неподвижном chest_01_socket дома; кости крышки и замка принадлежат chest_01. Не создавать отдельные интеракции на внутренних костях.'],
    'chimney': ['Не входит в интерактивную активацию. Дым связан с fuel state и виден независимо от присутствия игроков в House Volume; глобальный OFF M658 сохраняется.'],
    'fireplace': ['House Activation для камина, собственная для campfire; один реестр для USE/AIM, E/F и HUD. При sleep топливо, готовка, пар и дым продолжают жить по прежним правилам.'],
    'houseplant': ['M663: existing Plot Activation принадлежит участку, не дому. Для будущих интерактивных растений; не добавлять игровую механику посадки/сбора в рамках M661/M662.'],
    'plot-pivot': ['M663: `$plot` — ссылка на существующий Plot Part. Принадлежность дома определяется каноническим Plots/NN/Houses; CFrame/Size не зависят от дома. House/Custom — локальные OBB. Отсутствие/неоднозначность Plot отключает его интеракции, без fallback. Это не права владения.'],
}

for _item in ITEMS:
    _item['sections'].append({'title': 'M661–M663 · OBB authoring/runtime; native NOT_RUN',
                              'lines': SOCKET_VOLUME_PLAN[_item['id']]})
    _item['sources'].append('socket-volume-plan')
    if _item['id'] in ('socket-registry','door','plot-pivot','houseplant'):
        _item['sources'].extend(['plot-volume-contract','plot-activation-groups'])

for _item in ITEMS:
    _item['sections'].append({
        'title': 'Недостающее / проверить · M447',
        'lines': OPEN_ISSUES_M447[_item['id']],
    })
