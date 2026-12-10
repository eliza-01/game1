# M803a · Weapon Sound Overrides

Восстановление отсутствующего M802i по согласованному ТЗ, на фактической базе M803 (дамп 2026-12-10 18:01:44). Оригинальный M802i недоступен; это новая реализация, не копия прежнего патча. NPC M803 не меняется.

## Authoring
Sounds → Animations → Characters → 1hs attack: Default + Weapon overrides. Для attack/release/equip — hands, dagger, sword, bigsword, bow, dualswords. Опциональные group, variant, gain; Use Default удаляет override. У каждой метки один ID, одна фаза. M803b: Preview weapon удалён; Studio preview использует Default, Play в строке воспроизводит назначенную группу или Default. При отсутствии approved override используется Default (включая ранее approved версию при замене WAV). Без approved звука для данного оружия — тишина. Все старые bindings сохранены. Переопределения не доступны NPC/Monsters/step.

## Runtime
Тип экипированного оружия фиксируется владельцем локальной/удалённой атаки при её начале; передаётся существующему TrackCueSampler, в том числе старой завершающейся метке. Для обычных наблюдаемых небоевых треков с overrides — снимок при первом наблюдении/старте. Выбор из словаря только при событии; экспорт учитывает радиус всех approved вариантов. Нет новых Remotes, Heartbeat, Sound instances, дополнительных Animation ID. Не меняются фазы/скорости шагов, melee/bow contact, WeaponSwitchSound.

## Приёмка
1. Назначить Default sword_attack и dagger override dagger_attack одной 1hs метке; Save, Refresh, проверить сохранение и Play в строках.
2. Play: экипировать меч, атаковать, экипировать кинжал, атаковать; звук соответствует оружию, анимация та же. Проверить другим клиентом при возможности.
3. Проверить бег, атаку на бегу и быструю смену оружия: ранее принятые шаги, попадания и смена оружия не нарушены.

Native Studio/DEV NOT_RUN; offline tests используют реальные stores/Chromium и Lua doubles.

## M803b · Compact Sound Timeline
Одна строка на оружие с общими заголовками, компактная основная метка, узкий экран — адаптивная сетка. Use Default блокирует лишние Variant/Volume, Play остаётся доступен. Спойлер сохраняет открытое/закрытое состояние при Save/Refresh текущего клипа. Отдельный параметр previewWeapon удалён из UI и обработчика открытия Studio preview; визуал и Runtime не затронуты.
