# M798 · Sounds / Characters & NPCs

## Авторинг

1. Sounds → Library: зарегистрировать Common или Unique (выбранный Character / NPC) WAV, назначить event tag, опубликовать и дождаться Approved для текущего creator.
2. Sounds → Animations → Characters / NPCs: выбрать archetype/slug, weapon set и клип. Доступны effective и inherited/common clips; переопределённые common rows не показываются. Для одного inherited клипа привязки могут различаться между archetype. Audio assets не копируются.
3. Указать фактическую длительность клипа, добавить marker с event и group/variant, выставить фазу, Preview (существующий Studio timeline bridge при наличии rig/model), Save. Повторная публикация клипа с новой revision/hash/ID требует review и Save. Неподтверждённый или отсутствующий Audio ID не экспортируется. Существующие Monster bindings не мигрируют.
4. Активный Rojo Sync перед Play. Тестировать шаги walk/run, атаки разных weapon sets, release, jump/equip/voice/death/fall на реально зарегистрированных клипах. Метка land означает фазу клипа, не подтверждение физического приземления. Hit/damage — только Gameplay, не animation cues. Surface-based footsteps — M799.

## Runtime

SoundCueData: старые monster keys и actor keys `character__<archetype>`, `npc__<slug>`. Ссылки на approved variants, phase 0..1, прежняя схема audio profiles. Shared TrackCueSampler использует SoundMarkerClock; без seek, bone writes или повторного воспроизведения пропущенной истории при позднем LOD. Реальный local currentLoop/currentAction, remote composer native/sampler, NPC lower sampler + dominant Animator track. При composed attack движение владеет step cues, action владеет остальными. Обратная locomotion пересекает step markers; reverse attack bounce не повторяет forward cues. Доступный terminal edge завершается однократно. Нет нового network protocol, Sound instances, Heartbeat или emitter parts; существующий engine 30 Hz, broad phase 4 Hz, до 32 nearby player/NPC records отдельно от monster cap, локальный приоритет; общий voice budget 24 one-shot + 6 loops + 2 music.

## Проверки

`test_m798_actor_sound.py`: SQLite store/transport, owner scoping, revision review, preview bridge contract, Chromium actual UI, Lua runtime doubles. На копии реального каталога: 73 character / 23 NPC / 32 monster clip rows. Native Studio/DEV NOT_RUN: два игрока и NPC, idle/walk/run, attack moving/standing, sampler/native handoff, interrupted attack/bounce, death, LOD re-entry; подтвердить отсутствие двойных cues и ретроактивных шагов; Mixer Characters/Combat; прежние звуки монстров и зоны, DEV на ПК/телефоне. Нет автоматического назначения Audio IDs.

## Следующее

M799 Environment Assets / Materials, M800 Gameplay Combat / Effects, M801 Interface. KBN-0045 остаётся IN_PROGRESS до native/DEV acceptance.

## M798a · Синхронизация шагов

Пользователь сообщил, что при медленном беге два звука шагов слышны в начале клипа. База M798 уже использовала `TimePosition / Length`, но допуски crossing (+15% фазы и +6% при старте) пропускали скачки даже при малой скорости; `Sound:Play()` до готовности мог воспроизвести устаревшие шаги позже. Регрессия воспроизводит два ранних контакта на старой реализации. Точный native сценарий и текущие пользовательские маркеры не были доступны.

`SoundMarkerClock` — единая двунаправленная проверка, travel только проверяет физическую достижимость изменения фазы, а не задаёт время воспроизведения. Допуск 20 ms в единицах фактической фазы + численная погрешность; при изменении скорости учитываются два соседних измерения. Явный старт может пересечь ноль; позднее подключение и неявное переключение не воспроизводят прошлые шаги. Последний свежий step за tick, возраст не более 80 ms, без воспроизведения истории после hitch. Non-step метки, terminal и reverse bounce остаются в общем sampler.

SpatialSoundPool: пространственный `step` не вызывает Play до IsLoaded; до 80 ms после подачи cue, новый шаг отменяет предыдущий pending того же источника, поздняя загрузка не воспроизводит звук. В свободных voices предпочитается уже загруженный Audio ID; без новых instances, scheduler, preload-all или remotes. Холодный шаг может быть пропущен, это предпочтительнее несинхронного звука. Пул 24+6+2, остальные типы звуков не меняются.

QA: `test_m798a_sound_phase.py` + M798, M748, M796, M797, Luau guard и verify.py; нативная проверка: walk/run at 0.1x–2x, 20%/70% контакты должны соответствовать реальному циклу, смена направления, атака на ходу, холодный первый запуск. Если повторяется — снять текущие Length, Speed, TimePosition и фактические runtime marker phases для конкретного run asset ID. M799 остаётся следующим этапом.


## M798b · Уменьшение пропусков шагов

Пользователь уточнил: исходные двойные шаги могли быть ошибкой расстановки меток; после M798a часто пропускаются контакты. Не изменяем авторинг и реальные фазы. Политика M798b заменяет соответствующие ограничения M798a: при непрерывном walk/run того же трека допустим фазовый джиттер до 120 ms (добавка не более 10% фазы; исходный малый допуск сохранён), максимальный возраст контакта 200 ms. При нормальной выборке (dt <= 120 ms) проигрываются все свежие метки; после hitch оставляется только последняя. Начальный step допустим при достижимой фазе нового locomotion owner даже без AnimationPlayed. Позднее подключение, большие seek, reverse attack и terminal guards не отключены. Это допуск к измеренной фазе, не сдвиг маркеров и не альтернативный таймер. Малый seek неотличим от коррекции в этом окне.

SpatialSoundPool: ожидание IsLoaded до 250 ms; предыдущий незагруженный контакт отменяется при новом, за исключением слоёв, поданных в пределах одного 30 Hz интервала. Активные шаги не обрываются. Свободные voices с нужным SoundId переиспользуются; если нужного ID нет, новый вариант сохраняется в свободной ёмкости существующего банка вместо перезаписи другого кэшированного варианта. Максимум 24 one-shot + 6 loops + 2 music, при исчерпании пула действуют прежние приоритеты. Никаких новых циклов, remotes, preload-all или принудительного удаления звуков. Просроченный cold step всё ещё может быть пропущен.

QA: дополнены Lua doubles `sound_phase_m798a.lua` и `sound_cues_m748.lua`: фазовый джиттер, первый step, слои, hitch, 150 ms cold load, повторное использование вариантов, общий лимит, reverse bounce. Проверить в Studio длительный walk/run (slow/normal, 20 циклов), cold/warm и смену варианта. Нативное воспроизведение и пользовательские текущие bindings недоступны; при сохранении пропусков нужна диагностика фактических crossing / allocation / load outcomes, а не дальнейшее слепое увеличение допусков.
