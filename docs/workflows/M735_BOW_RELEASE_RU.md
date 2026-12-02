# M735 · Bow Release synchronization

База — диагностический дамп 02.12.2026 18:32:30 (M734). Это функциональный hotfix, а не новый этап оптимизации.

## Контракт

- `CharacterAnimationController.PlayAction` возвращает исходный `startedAt` вместе с авторским runtime timeline. `AttackController` регистрирует один `ScheduleAfterPose` на `startedAt + Release.time`. `PlayerPosePipeline` после composition и процедурного aim потребляет callback единожды. Отмена presentation, смена Character/weapon, stun epoch, смерть отменяют ещё не выпущенную стрелу. Не вводим зависимость gameplay от загрузки AnimationTrack или Roblox marker: нормализованный Release в AttackTimelineData остаётся источником. При крайне длинном frame stall, когда весь action истёк, callback может быть отменён, не воспроизводим историческую позу.
- В момент Release берём текущие camera ray и `RigidEquipmentMount.GetBowReleaseOrigin` (канонический animated socket, не задержанный физический accessory transform). Единственный `BowAimUpdate` не содержит цели или урона. Старый CaptureLeadSeconds удалён.
- Сервер хранит только validated aim и root-local nock offset до собственного Release (`AttackStartedAt + releaseTime`). Раннее окно 200 мс — допуск доставки, не момент Hitscan. Позднее окно 350 мс; после него reject, начальный aim никогда не подставляется. `finishBowRelease` consumes pending before Capture/Release, проверяет serial/character/life/stun/weapon ID, не принимает client timestamp. Damage/LOS/headshot/mesh contact остаются в BowHitscanService, прежняя проверка launch и fallback на безопасную позицию root остаются. Новый attack supersedes pending. Melee/actor attacks unchanged.
- Локальная стрела — один существующий ArrowVisualFactory model. До подтверждения два косметических Raycast (camera, nock obstruction), ни damage, ни hit FX, ни embedding. Первый отображаемый кадр сохраняет nock. Предсказанный endpoint временно удерживается. Серверный BowShotVisual адресуется стрелку даже вне обычного radius cull; `shooterUserId + clientAttackId` связывают ack с предсказанием. При близком пути сохраняется текущая позиция и оставшееся время пересчитывается по authoritative speed; сильное расхождение корректируется на авторитетную траекторию. При reject модель удаляется; если нет ответа, timeout 1 с, при respawn также удаление. Если prediction отсутствует (нет socket, validation, timeout или template mismatch), подтверждение отображается обычным способом, с compensation server age. Остальные игроки не предсказывают чужую стрелу. Нет обещания zero-latency remote viewers или полного совпадения позы на низком FPS. Возможна видимая коррекция при различии клиентской и серверной геометрии, особенно с LOD/streaming.
- Без нового RemoteEvent, per-frame raycast, физического снаряда, hit polling, серверной симуляции или кадровой подписки. Общий существующий 64-object cap и idle disconnect сохраняются. Никаких изменений атласов/FBX/Balance/Studio plugins/Control Center.

## Проверки

`test_m735_bow_release.py`: production functions под Lua doubles (адаптация Luau annotations / if expressions), один post-pose callback, early hold / late / duplicate / timeout / weapon switch / stun / death / replaced pending, reuse vs observer, reject / correction, first frame / expiry / disconnect, ownership source checks. M700 pose scheduler regression. Исторические assertions раннего захвата обновлены; unrelated old failures не маскируются.

## Приёмка — только лук

1. Стоя, выстрелить рядом и вдаль; первый кадр стрелы у лука, одна визуальная стрела, один урон, корректное закрепление.
2. На бегу/стрейфе повернуть прицел непосредственно перед отпусканием; вылет из текущего положения лука, направление соответствует Release. Проверить head/body, стену и промах.
3. При эмуляции задержки Studio проверить поздний пакет, стрелу глазами другого игрока, непрерывную стрельбу и смену оружия/смерть до Release. Не проводить повторную общую QA/performance matrix.

Studio Play / Published DEV: NOT_RUN. Полный нативный Luau compiler не доступен в offline окружении. После sync свежий Play; для опубликованной DEV пересобрать и опубликовать Runtime с обеими сторонами контракта.
