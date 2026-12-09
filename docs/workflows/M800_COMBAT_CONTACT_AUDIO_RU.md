# M800 · Combat Contact Audio

Sounds → Gameplay → Combat contacts. Выбрать Melee (включая NPC/Monster attacks) или Bow. Actor · body и две независимые таблицы Terrain / Assets (Earth, Grass, Snow, Stone, Sand, Metal, Wood). Только Common `hit` groups, например `flesh_hit_01.wav`, `wood_hit_01.wav`, `arrow_stone_hit_01.wav`. Пусто = нет дополнительного contact audio. Timeline swings/releases и прежние Gameplay Monsters сохранены, они не должны дублировать один и тот же контакт (проверить авторские bindings). Save экспортирует approved creator-scoped refs в прежний SoundEnvironmentData. Никаких изменений существующих настроек, WAV или Audio ID в патче.

## Authority / load

Actor: accepted DamageService.Apply; spatial point существующего hit position или target root для NPC/Monster. Melee world: existing M358 narrow arc rays, one contact on successful bounce or actor miss. При настроенном world audio и combat miss, когда bounce не eligible, максимум 5 дополнительных server raycasts на HitEnd; без world bindings дополнительного запроса нет. Destructible targets не классифицируются новым generic world path. Это подтверждённый контакт существующих rays, не точная mesh-геометрия оружия. Bow: existing Capture/Release authority, approved world/actor ref в BowShotVisual payload, клиент воспроизводит в конце подтверждённого полёта, включая не закрепляемый impact; prediction и miss не производят contact audio. Дополнительных bow raycasts нет. При необходимости радиус доставки BowShotVisual увеличивается до радиуса contact cue + 16 studs. Для melee один условный UnreliableRemoteEvent, no OnServerEvent, только ближайшие игроки через существующий PlayerSpatialIndex. Удалённые/перегруженные аудиоконтакты могут быть пропущены.

Клиент: общий SoundEngine / Combat mixer / 24 one-shot + 6 loop + 2 music, fixed contact point через reusable Attachment на Terrain, до 24 attachments, без новых Parts/Heartbeat/voices. Cold hit максимум 180 ms до старта (затем discard). OwnStep=4, Combat=3; impact не переписывает idle warm step ID, приоритет собственных шагов сохранён, TrackCueSampler/M799b cadence неизменны. Нет гарантий слышимости при полном пуле или холодном audio; native mobile performance не измерена.

## Native QA

1. Зарегистрировать и опубликовать Common hit groups, назначить Body и хотя бы Wood / Stone в обоих режимах. Save, Rojo Sync, новый Play.
2. Melee: тело, деревянный/каменный collider, Terrain; промах в воздухе, bounce, combat miss. NPC/Monster accepted hit. Проверить отсутствие двойного contact audio с ранее настроенными Gameplay Monster hit cues.
3. Bow: body, wall, Terrain, blocked shot, rejected/out-of-range target, miss. Звук в момент видимого arrival, не Release; не закрепляемая стрела всё равно может дать confirmed impact.
4. Run + attacks: прежние локальные шаги в фазе, Terrain/Assets transitions, crowded pool. Mixer Combat. Проверить незаполненные группы и silent variants.
5. Сохранить Place и собрать штатный Runtime, проверить DEV ПК/телефон с approved audio. Native Studio/DEV NOT_RUN.

## Automated checks

M800 5/5: SQLite/API validation, browser drafts, Lua modules and authority fixture. Broader regression 99/103; same four historical failures on reconstructed M799b baseline (M735 release fixture, M419 facing assertion, M321 miss fixture, M169 bounce invalidation fixture). Эти ошибки не замаскированы. Verify.py PASS. Native/DEV performance not measured. Remaining: spatial Assets, Effects and Interface.
