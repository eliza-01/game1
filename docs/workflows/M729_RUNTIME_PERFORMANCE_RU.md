# M729 · Runtime Performance

База M728. Объединены четыре согласованных направления, без универсализации механик моделей, Blender, теней и LOD-анимаций.

## Server
- ActorPhysicalSleep владеет только anchor корня. Допуск: зарегистрированный shell, idle, ни одного pinned состояния, за hide+hysteresis+12 и агро, нет запроса FULL/дальности оружия, почти нулевая линейная/угловая скорость, статическая опора и отсутствие активного wander. Humanoid и коллайдер остаются; HP, respawn, тип и положение не меняются. Отмена worker через существующий Wander Dispose; wake возвращает server ownership и Start, Remove не возобновляет wander. M728 ActorSpatialWake и текущий scheduler, без нового heartbeat. NPC уже используют штатный покой; их механику не меняем. Нет гарантии нулевых physics/Humanoid costs; проверить реальные движущиеся платформы и terrain.
- ActorFacingTracker: отключить heartbeat при пустом active, не писать идентичный AlignOrientation goal. Combat FX уже фильтруются по радиусу, правила рассылки не меняем; не обещаем сокращение числа пакетов в активном бою.

## Client
- MnpcClientSpatialIndex: отдельный reusable broadphase, индекс XZ с консервативными границами root/collider. События изменения/streaming, движущиеся root обновляются на запросе; oversized fallback. LOD, overhead и автонаведение выполняют собственную narrowphase. Сохраняются target/GP pins, exact reach, NPC exclusion, пул UI. Стоимость движущихся кандидатов ещё нужно измерить.
- FaceCadence: own/<=15 full, <=35 15 Hz, <=60 5 Hz, дальше procedural off. Проверка дистанции 0.25 s; unknown full. FollowPose каждый кадр после body pipeline. Native Animator и face attachment остаются; не отключаем native face tracks. При возвращении timeline возобновляется с актуального состояния.
- MnpcCacheRetention: 24 неиспользуемых detached prototypes, TTL 90 s, prune 5 s, текущие запросы/LOD keys pinned. Inflight cancellation сохраняет штатный бюджет. Не управляет внутренним Roblox content cache.

## Приёмка
Offline: actual Lua demand (support/velocity/route/visibility/aggro/damage/disable/remove), cadence (600 кадров), retention, shared client LOD/overhead mock. Native NOT_RUN. В Studio/DEV проверить удалённые зоны и подход игроков, длинный лук, обычный бой/смерть/возврат, NPC, переходы FULL→LOD1→UNLOADED, GP, два игрока и мимику в движении, стриминг и повторный вход в районы. Сравнить одинаковую плотность и сценарий через LD→QA. Фактические CPU/GPU/network/RAM значения отсутствуют. Установка Runtime-only: sync.ps1; без рестарта Host Agent и переустановки plugin.
