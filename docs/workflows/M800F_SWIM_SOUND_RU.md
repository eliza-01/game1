# M800f · Swim sound registration / timeline

База M800e, KBN-0045. `swim` отсутствовал в `sound_catalog.EVENTS` и `sound_timelines.ACTOR_TIMED`. Добавлен в оба списка; UI Library получает событие из API и распознаёт `splash_swim_01.wav`. Timeline Characters/NPCs предпочитает `swim` для `swim_move`, `idle` для `swim_idle`, `death/fall` для `swim_death`. Common группы можно переиспользовать у разных акторов. В текущем каталоге swim_move зарегистрирован у human_female; новые клипы не создаются. Monster controller не имеет swim state; новые monster swim анимации не входят в этот hotfix.

`swim` — фазовая one-shot метка, а не Environment event или автоматический loop. `waterenter`/`waterexit` остаются независимыми Common событиями M800e. Существующий SoundCueData export, Studio Preview, TrackCueSampler и ActorSoundController уже воспроизводят произвольные actor timed cues. Runtime Luau не изменён; нет новых циклов, raycasts, remotes, voices. При отсутствии привязки нет новой нагрузки. После привязки обычная стоимость одной one-shot метки, в пределах прежнего пула.

Приёмка: Register `splash_swim_01.wav` (Common), Publish, Animations → Characters → human_female → swim_move, Add marker, выставить фазу гребка, Save, Rojo Sync / Play. Проверить циклы плавания, вход/выход и прежние шаги. Другие акторы используют группу при наличии зарегистрированного swim клипа и привязки. Без автоматического назначения всем акторам.

Проверки: M800f 2/2 (Chromium, SQLite, approved export, preview bridge); 86/86 профильных/регрессионных тестов включая реальный Lua ActorSoundController со stub API, фазы нескольких циклов, Luau guard. Native Studio/DEV NOT_RUN.
