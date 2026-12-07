"""Technical card for windmill_02: distinct visual and server roles."""
ITEMS = [
    {
        'id': 'windmill-02', 'title': 'Windmill 02 · вращение и дверь',
        'kind': 'Location mechanic', 'scope': 'asset', 'assetId': 'windmill_02',
        'summary': 'Лопасти и fabric: один общий pivot, 360° за настроенный период. Дверь: F на AIM проёма, hinge bone.',
        'sockets': ['windmill_door_socket', 'windmill_door_handle_socket', 'blades', 'fabric'],
        'sections': [
            {'title': 'Rotations', 'lines': [
                'Mechanics → Assets → Windmill 02 → Настройки задаёт enabled и secondsPerRevolution (по умолчанию 3).',
                'Client визуально поворачивает blades + fabric на одинаковый угол вокруг центра fabric; физика неподвижна.',
                'Не требуется windmill_rotation_socket: жёсткий ротор не зависит от FBX Skin.',
                'M728: локальная выборка 0,25 с, LOD 350 studs, активный ротор и переход двери до 30 Hz; стабильная дверь не обновляется, пустая очередь отключает RenderStepped.',
            ]},
            {'title': 'Door', 'lines': [
                'windmill_door_socket — авторский деформирующий hinge Bone для door.',
                'windmill_door_handle_socket — обязательный отдельный Attachment/Bone для серверного F action descriptor, не для геометрии наведения.',
                'Сервер меняет состояние двери, клиент анимирует Bone.Transform; скиннинг двери сохраняется.',
                'M662: индексирует XZ bounds Activation Volume; USE/AIM на стабильном основании петли.',
                'Если нет одного из сокетов или они неоднозначны, взаимодействие не создаётся.',
            ]},
            {'title': 'M661–M663 · OBB runtime; native NOT_RUN', 'lines': [
                'Activation — existing Plot только при явной принадлежности участку, либо собственная локальная авторская группа. USE/AIM закреплены на неподвижном основании петли; один AIM в проёме вместо наведения на ручку.',
                'Вращение blades/fabric и существующее состояние двери не меняются. Нативная приёмка и авторская регистрация объёмов открыты.',
            ]},
        ],
        'sources': ['socket-volume-plan','windmill-rotation-client','windmill-door-client','windmill-observer-client',
                    'windmill-door-server','windmill-options','windmill-doc','world-effect-anchor-index','m728-spatial-guide','socket-spatial-registry','spatial-envelope-grid'],
    },
]
