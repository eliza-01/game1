# M803g · Published Audio Reliability

Основание: на реальном телефоне после Published DEV join нестабильно звучат шаги, смена оружия, death/fall Wooden Guardian. В Studio emulator звуки есть. Последний дамп 11.12.2026 17:20:50 + M803c–f; данные звуков/анимаций не меняются. Точная причина конкретной мобильной сессии ещё не подтверждена.

## Контракт

- SpatialSoundPool: глобально не более 16 защищённых warm voices в one-shot bank, включая cold local step и повторный WarmSteps. Остальные 8 не резервируются шагами. Не загруженный локальный шаг не воспроизводится позже, сохраняется M799b actual phase.
- Point cues используют готовый точный ID, затем свободный незащищённый слот (в том числе с другим ID). При saturation — прежние priority/overlap, без увеличения 24/6/2 playback budget.
- SoundContentPreloader: один асинхронный worker; один типизированный unparented Sound probe, уничтожается сразу после запроса. Очередь максимум 64 уникальных ID; priority / dedup / cooldown 10 s, повтор только по новому запросу. Сначала один вариант каждой группы. Не блокирует загрузку игры, не загружает весь каталог (только step cues текущего персонажа/материалов, switch и death/fall зарегистрированных монстров; прочие cold one-shots — по событию). Не полагаемся на permanent residency: реальный Sound.IsLoaded остаётся источником readiness. Один дополнительный временный объект вне playback bank, не реплицируется, без постоянного экземпляра.
- Cold one-shot, кроме собственных шагов, начинает Play только после IsLoaded в прежнем окне: remote step .25 s, impact .18 s, switch/general 2 s. Просроченные события не догоняются, attack sampler и marker phases неизменны. Loops/music остаются на существующей политике.
- Observability: [game1][sounds] preload failed, load expired, cold local step, pool rejected с Audio ID и (для playback) event. Warning дедуплицируется по причине и ID; cold step/pool reject — с третьего случая. Нет диагностических кадровых циклов и remotes.

## Приёмка

1. Published DEV с Rojo-актуальным Runtime, 3 независимых входа на настоящем телефоне. Сразу пробежать, затем через 30 s пройти по разным материалам: шаги в фазе, без поздней пачки.
2. Быстрая смена Sword/Dagger/Bigsword, включая повторные переключения. Предыдущий звук не блокирует следующий.
3. Убить Wooden Guardian несколько раз после входа и респавна; death/fall на месте, damage остаётся. При пропуске — Observability Client Warning, Audio ID и event. Не считать отсутствующий warning доказательством успешной акустики.

Офлайн: actual Lua modules with Roblox doubles; нативная загрузка, акустика, память и CPU Published DEV NOT_RUN. EditableImage requires Experience Security Mesh/Image APIs; предупреждение staging LOD исследовать отдельно, M803g не меняет water/LOD.
