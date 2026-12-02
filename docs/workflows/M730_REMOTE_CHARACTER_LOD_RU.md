# M730 · Remote Character Presentation LOD

## Контракт

- Единственный редактор: LOD Manager → 02 · LOD readiness → Characters. Профиль `characters` в `config/location_streaming.json`, целые studs, `faceFull < faceMedium < faceFar < hide - hysteresis`. Старые профили без секции получают дефолт. Save инвалидирует старый Preflight; Studio Play получает настройки через существующий preview marker, Runtime — через новый Preflight / build. Оба shared decoder проверяют контракт.
- 15 studs — full face, 35 — 15 Hz, 60 — 5 Hz, дальше — expression off, глаза/брови следуют позе на видимых моделях. Собственный персонаж не скрывается и не ограничивается. На hide=200, h=10 переход HIDDEN от 210, возврат к FULL не позднее 190. LOD наблюдает каждые 0.25 s в существующем LocationWorldStreamer. Ближайшая из камеры и тела задаёт дистанцию; оружие обеих сторон защищает видимость в своём радиусе плюс размер корней и запас. Нет корня/камеры — fail open.
- `CharacterLodPolicy` чистая политика; `CharacterLodDistances` текущий клиентский профиль; `RemoteCharacterLod` наблюдает remote CustomCharacter. Общий `ActorPresentationMask` и `ActorLocalVisibility` заменяют старые MNPC-specific модули, обеспечивают обратимую локальную видимость и независимое владение face copies/LOD/weapon. Новые descendants скрываются по событиям, уходящие освобождаются. Возврат, замена персонажа, уход игрока и Stop восстанавливают mask; ошибки отключают локальный LOD с предупреждением.
- При HIDDEN face presenter удаляет собственные копии/подписки; observer attack отменяет generation, удаляет только свой proxy/composer/aim entry. Возврат читает актуальное состояние атаки и фазу по серверному времени, пересобирает face из существующего Animator и компонентов. Нативные треки владельца не останавливаются; эффекты вне модели (боевые эффекты, floating text) сохраняют прежние правила дистанции. Эффекты на модели используют существующий обратимый mask. Динамические server Enabled/Streaming и фактическую позу проверять нативно.
- Сервер, hitboxes, CanQuery/CanCollide, root/position/network ownership, HP, combat and replication не меняются. Видимость локальная и не означает выгрузку скелета, сетевых данных или Animator. Без отдельного опубликованного LOD1 для динамических сборок персонажей не создаём fake proxy. Для крупных PvP ограничение native animation/replication требует отдельного измерения и архитектуры.

## Проверки

4 новых теста: Lua doubles actual policy/mask/observer (hysteresis, камера, обе дальности оружия, composable visibility, streaming, respawn/leave, reset, fail-open); persisted profile and invalid saves; Studio preview + Runtime XML transport; source wiring/ownership. 115 targeted tests: 110 passed, 3 baseline errors/failures, 2 skipped; no new regressions relative to M729 (111 tests). Node syntax, Luau ambiguity guard, verify.py and apply/reverse checked. Standalone Lua is not native Luau compilation.

## Native acceptance — NOT_RUN (полная матрица отложена)

После M730a только [минимальный мобильный smoke](M730A_OPTIMIZATION_CLOSEOUT_RU.md#минимальная-приёмка) обязателен для перехода к миру. Полный набор ниже сохраняется как отложенная проверка. Native Animation LOD — [KBN-0040](../kanban/specs/KBN-0040.md), ON_HOLD без срока.

1. Two clients: near/far face/head, gear/weapon changes, 190/210 crossing in both directions. Own actor unaffected. Repeat during an attack, bounce, stun, death/respawn, join/leave; observer sees current pose, no stale proxy/eyes. Move camera separately and use bow reach pin on either side. Native hit/HP/physics remain unchanged.
2. Save non-default profile in LOD Manager, verify Studio Play live update, rebuild from freshly saved Place and confirm compiled values in DEV. Streaming out/in across model boundaries; effects and face copies do not leak. Measure with existing LD → QA; no native FPS/CPU/RAM/network claims before captures.
