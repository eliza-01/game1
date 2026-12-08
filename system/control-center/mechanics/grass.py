"""M787–M788: local deformation and shared foliage VFX of Grass 02."""
ITEMS = [{
    'id': 'grass-02', 'title': 'Grass 02 · ветер и взаимодействие',
    'kind': 'Location mechanic', 'scope': 'asset', 'assetId': 'grass_02',
    'summary': 'Ветер, изгиб и разлёт листьев от локального персонажа. Три независимых переключателя, существующий общий пул Flora, без физики и Animation ID.',
    'sockets': ['rig_carrier', 'root', 'grass_bend_01 … grass_bend_12'],
    'sections': [
        {'title': 'Wind / bend / leaf burst', 'lines': [
            'Фаза зависит от мировой позиции; направление, амплитуда, период и длина волны настраиваются.',
            'Группы травинок отклоняются от ног локального персонажа и плавно возвращаются; корневая кость неподвижна.',
            'Разлёт листьев использует существующий Flora Leaf Pool, общий cooldown и параметры Options → Flora; не зависит от изгиба или ветра.',
            'Near/Far 30/10 Гц, Low или touch-only 15/5 Гц, меньшая дистанция и половина бюджета костей.',
        ]},
        {'title': 'Streaming / native NOT_RUN', 'lines': [
            'Только опубликованные размещения grass_02: DecoManager / LandscapePainter, без новых тегов или публикации.',
            'Static LOD OFF для grass_02: сохраняется цельный rig_carrier и визуальный MeshPart. Native Workspace Streaming остаётся.',
            'За радиусом/бюджетом исходная статическая поза. Реакция других игроков, NPC и монстров пока не реализована.',
        ]},
    ],
    'sources': ['grass-controller', 'grass-pose', 'grass-doc', 'grass-leaf-controller', 'grass-leaf-index', 'grass-leaf-pool', 'world-effect-anchor-index', 'windmill-options'],
}]
