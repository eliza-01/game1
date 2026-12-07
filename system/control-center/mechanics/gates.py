"""Rigid, socket-free authoring contract for the registered Gates 01 asset."""
ITEMS = [{
    'id': 'gates-01', 'title': 'Gates 01 · створки',
    'kind': 'Location mechanic', 'scope': 'asset', 'assetId': 'gates_01',
    'summary': 'Две створки вокруг авторских pivots, ручки следуют за створками. Автоматически по расстоянию, без кнопки.',
    'sockets': ['door_arc', 'door_l', 'door_r', 'door_handle_l', 'door_handle_r'],
    'sections': [
        {'title': 'Motion', 'lines': [
            'Две створки открываются синхронно на 90° в противоположных направлениях; ручки сохраняют относительный pivot.',
            'Настройки: длительность открытия и закрытия, дистанции открытия/закрытия, обратное направление. Закрыто по умолчанию.',
            'Один серверный Tween на переход, без Animator; общий spatial scheduler 5 Гц.',
        ]},
        {'title': 'Interaction / collision', 'lines': [
            'Без сокетов и кнопки. Живой игрок в радиусе открытия активирует ворота; закрытие после ухода всех за радиус закрытия.',
            'Створки блокируют проход в закрытом состоянии, коллизии временно отключены в движении; закрытие отклоняется или отменяется при занятом проёме.',
            'Static Location LOD OFF: створки остаются серверными MeshPart, native streaming Atomic.',
        ]},
        {'title': 'Native acceptance · NOT_RUN', 'lines': [
            'Проверить авторские pivots, направление, масштаб, двух игроков, автооткрытие на мобильном и опубликованный DEV.',
        ]},
    ],
    'sources': ['gates-pivot-assembly','gates-door-service','gates-interaction','windmill-options','gates-doc'],
}]
