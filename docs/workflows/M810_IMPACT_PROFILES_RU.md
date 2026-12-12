# M810 · Combat Impact Profiles

Дата: 13.12.2026. База M809. CURRENT; native Studio/DEV NOT_RUN.

## Authoring

Sounds → Gameplay → Combat contacts: единая матрица 7 surface families + Body × 3 profiles. Только Common группы с event `hit`. Зарегистрированные WAV, variants, approved creator-scoped Audio ID, разрешения Universe и playback profile остаются в прежней Library. Стандарт имени материала: `<material>_<impact>_hit_<variant>.wav` (`wood_slash_hit_01.wav`, `wood_blunt_hit_01.wav`, `wood_pierce_hit_01.wav`). Имена не определяют runtime-логику: `Fill matching names` предлагает существующие точные Common группы для пустых ячеек; Save подтверждает черновик. Уже назначенные группы не заменяются. Любая совместимая группа доступна вручную. Пустая ячейка = silence; непубликованные группы видимы, но не попадают в Runtime, пока не approved.

| Profile | Weapon types |
|---|---|
| slash | sword, bigsword, dualswords, axe |
| blunt | hands, hammer, mace, club |
| pierce | dagger, spear, bow |

Классы hammer/mace/club/spear только зарезервированы в mapping; новые оружия не создаются. Таблица authoring `services/sound_combat.py::WEAPONS` и runtime `CombatContactCues.Profile` синхронизированы тестом; все существующие WEAPON_TYPES должны иметь mapping. NPC использует серверный NpcWeaponType, захваченный при начале атаки; невооружённые NPC/монстры и пустой EquippedWeaponType — blunt; неизвестный тип не производит contact audio. Монстры с отдельными Gameplay/Animation sounds их сохраняют.

## Contract / migration

`assets/manifests/sound-environment.json`, schemaVersion 1, `combat` содержит только `slash`, `blunt`, `pierce` после подтверждённого Save. Каждый банк: optional `actor` (Common group) и `surface` (family → group). GET `/api/sounds/environment` возвращает `combat`, `impactProfiles`, `impactMigration`, `mergeConflicts`, `revision`; POST `/api/sounds/environment`, mode `combat`, profile + revision + confirmImpactMigration/confirmMerge при необходимости. API отклоняет старый или смешанный payload и stale revision. Существующий CAS и защита связанных групп сохраняются.

Старый authoring Melee/Bow читается без записи на диск. Melee копируется в Slash и Blunt; Pierce использует Bow там, где он назначен, иначе Melee. При конфликте Bow приоритетен. Оригинальные Terrain/Assets и старые группы защищены до подтверждения. При старом manifest UI предупреждает о миграции, Save требует явного согласия. Экспорт уже использует новые профили; после подтверждения в manifest нет старых ключей. Это ограниченная совместимость authoring, а не второй Runtime. Никаких изменений пользовательских manifests и generated source в патче; restart Control Center выполняет действующий экспорт, Verify.py отклоняет старые runtime keys. Для rollback до M809 восстановить старый combat block из резервной копии и перезапустить Control Center, не откатывая другие авторские настройки. Без удаления WAV/Audio ID.

## Runtime

`SoundEnvironmentData.combat` хранит approved cue refs, не аудио-файлы. Existing `CombatContactCues` выбирает профиль по серверному weaponType, затем Body или общему SurfaceSoundMaterial (семантический Location Material / Terrain и Roblox Parts mapping). Player HitEnd использует захваченный в AttackSessionStore weaponType, damage accepted, world miss/bounce; GatheringService использует уже проверенный Profile.RequiredTool и подтверждённую точку контакта, без второго звука. BowHitscanService использует Pierce, существующий BowShotVisual и arrival. ActorAttackExecutor использует фактический тип NPC (иначе hands). Отдельные геометрические лучи, скрипты, remotes, scheduler и sounds не добавлены. Existing conditional CombatContactAudio remote нужен при любом audible profile, в том числе Pierce (dagger). World audio query пропускается, если у выбранного класса нет audible world bindings. Existing priority, 24+6+2 pool, hit windows, step timing, bounce opt-out, combat radius, damage и Gathering unchanged.

## Acceptance

- Register `wood_slash_hit_01.wav`, `wood_blunt_hit_01.wav`, `wood_pierce_hit_01.wav`, publish + access; заполнить Wood через Fill matching names и Save, или вручную, если старая привязка уже занята.
- Fresh Play: axe successful gathering и sword confirmed wood contact используют slash; hands используют blunt; dagger и arrow используют pierce. Body, Stone, Terrain, miss, Bounce OFF, steps и water — regression. Не изменять существующую геометрию: sword on noncollidable tree может не создавать world contact, если текущий resolver его не подтверждает.
- Проверить отсутствие дубля с Gameplay Monster hit bindings и animations; Build/Publish DEV и проверить PC/mobile.

Offline: API, migration, Chromium, actual shared Lua modules and regression harness. Native Studio/DEV NOT_RUN, actual audio permissions/playback NOT_RUN.
