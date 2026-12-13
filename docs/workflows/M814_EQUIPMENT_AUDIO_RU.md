# M814 · Equipment Audio Lifecycle

Статус: офлайн-интеграция проверена; Studio Play / Published Runtime — NOT_RUN. Приёмка не завершена.

## Контракт и ответственность

`WeaponEquipService` публикует только подтверждённое состояние после успешной смены через `EquipmentAudioState`. `EquipmentAudioTransition` — общий чистый контракт идентичности и перехода; `EquipmentSound` наблюдает состояние и передаёт типизированные cues существующему SoundEngine/SpatialSoundPool. Hands означает отсутствие предмета, но остаётся боевым классом. Для смены A→B порядок dispatch: unequip(A), equip(B); hands→A только equip; A→hands только unequip; тот же kind+slug, начальная синхронизация, silent recovery и успешный rollback не озвучиваются. Ошибка rollback возвращается вызывающему и логируется. Отдельных обработчиков комбинаций, remotes, loops, voices нет. Звук не задерживает смену предмета. NPC remount/LOD не является пользовательской экипировкой.

Атомарный replicated attribute содержит sequence, старую и новую identity, silent/play. При объединении Roblox нескольких быстрых обновлений наблюдатель получает последний пакет: исходный предмет в нём корректен, но промежуточный переход не гарантирован. Порядок вызовов двух cues определён; фактическое начало звука при cold load может отличаться, допускается перекрытие. Не вводим очередь, задерживающую звуки, или новый транспорт без native подтверждения необходимости. Equipment warmup и лимиты наследуют существующий пул.

## Authoring и миграция

Sounds → Gameplay → Gameplay events → Equipment: Equip/Unequip по классу экипировки, без hands. Общие звуковые группы могут переиспользоваться. Library: `<sound_name>_equip_<variant>.wav` и `<sound_name>_unequip_<variant>.wav`; Common. Equipment является единственным владельцем этих событий; Sound Timelines больше не принимает equip. Mixer: Event_equip и Event_unequip; 7 buses + 23 trims, общий product Master × bus × event × cue volume. Схемы sound-environment 2, mixer 3. API validation, browser, catalog, exporter, generated consumers, build freshness and permission checks согласованы. Preflight/Prepare выводят предупреждения звукового экспорта.

При выключенном Host Agent и Studio Play запустить `python system/control-center/migrations/m814_equipment_audio.py`, затем запустить Host Agent для экспорта. Миграция идемпотентна. Резервная копия SQLite и манифестов в `.control-center/m814-backup-*`; logical filename и event/tags старых weaponswitch меняются на equip, ID/sha/WAV bytes/публикации/права сохраняются. Ссылки обновляются. Старый действующий gain Weapon switch переносится в Equip, dormant Equip animation заменяется, Unequip 100%. Если существовала hands привязка, она переносится в общий Unequip для классов предметов; иначе Unequip пуст. При конфликте имён, неизвестном событии, существующей equipment timeline marker миграция останавливается с объяснением, без молчаливого удаления. Исторический migration code — не runtime fallback. Пользовательские манифесты и generated exports не перезаписываются статическим патчем.

## Проверки

73/73 финальный пакет автоматических тестов: реальный SQLite/API и Chromium, фактические Lua-модули с Roblox doubles, переходы, откат, mixer, pool, inventory, gathering, impact, permissions, doors, runtime acceptance tooling. Миграция копии дампа: 52 регистрации/52 публикации/52 receipts сохранены, три варианта переименованы, повторная миграция не изменяет данные, export warnings отсутствуют. Это не нативная проверка.

## Native acceptance (обязательная, NOT_RUN)

1. Зарегистрировать отдельные слышимо различимые equip и unequip WAV, проверить Approved/Access granted и назначить обе колонки для sword/axe. Сохранить Mixer. Новый Studio Play с двумя клиентами.
2. Hands→Sword→Axe→Hands, повторный выбор, смена двух разных предметов одного класса, быстрые переключения; локальный и наблюдающий клиент. Проверить порядок, отсутствие лишних звуков, возможное coalescing/перекрытие; по возможности повторить после холодного входа. Убедиться, что respawn, начальная синхронизация и неуспешная смена не дают ложных cues.
3. Выполнить `system/verify/studio_m796_sound_mixer.luau` в клиентской Command Bar (тест восстанавливает gains). На слух проверить независимые Equip/Unequip; шаги, удары, попадания, стрельба, добыча, инвентарь, восстановление экипировки. Контролировать Output на ошибки и timeout.
4. Runtime Preflight/Prepare, свежая опубликованная DEV сборка, PC и телефон: повторить сценарии, проверить Observatory/Output, permissions, первый вход и повторное подключение. Зафиксировать результаты, не принимать M814 до успешной native приёмки.
