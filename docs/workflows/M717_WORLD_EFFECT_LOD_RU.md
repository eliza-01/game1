# M717 · Light LOD и Graphics

База: `game1_diag_2026-12-01_02-11-34.zip` (M716). Решение владельца: свет остаётся на фонаре и движется вместе с ним. Не менять родителя, положение, Range, Brightness, Shadows, геометрию, крепления или логику горения. Объединение света для группы фонарей — отдельная будущая работа.

## Авторинг

LOD Manager → 02 · LOD readiness → Light. Независимые значения в studs от пространственного root персонажа: Light 80 (все мировые PointLight/SpotLight/SurfaceLight), Fire 100 (Roblox Fire и Game1BlockFire), Sway 70, Firefly 70. 0 — выключено. Общий гистерезис из 03 применяется с ограничением половиной радиуса. Сохранение использует существующий `/api/lod-manager/settings`; `config/location_streaming.json` — источник, digest включает профиль. Studio Play читает обновлённый профиль существующим мостом, Runtime Build встраивает его в manifest и отчёт. Старые manifest/config без поля используют defaults. Геометрия настраивается только прежними вкладками.

## Runtime

- `WorldEffectDistancePolicy` — проверка и гистерезис. `WorldEffectDistances` — текущий профиль клиента.
- `WorldEffectLod` — один владелец Enabled для мировых света/пламени: исходное/authoritative gameplay состояние AND расстояние AND actual composite geometry visibility. Existing `LocationCompositeEffects` делегирует только указанные эффекты; остальные эффекты не меняются. Потухший костёр не зажигается при возвращении к нему. Дальний ParticleEmitter очищается один раз при выключении. Боевые кратковременные вспышки и акторы остаются у собственных владельцев.
- Начальный Workspace discovery один раз; дальше descendant events, обход только зарегистрированных эффектов в существующем LOD Heartbeat на readiness/observation (readiness 250 ms, движение может форсировать). Не новый кадровый callback, не обход всех мешей. Это отдельная стоимость CPU; реальные измерения не выполнены. Position берётся от BasePart/Attachment/Bone, не от камеры. Динамические источники с собственным состоянием должны задавать authoritative attribute (игровой огонь уже задаёт Game1GameplayFireEnabled); произвольное внешнее false в уже локально скрытом Enabled не наблюдаемо.
- Sway и Firefly используют существующие циклы и общий профиль вместо старых локальных радиусов. Server impact dispatch на 160 studs не изменён; больший Sway radius увеличивает ambient, не дальность server hit notification. Никаких изменений световых креплений или Range.

## Graphics

Settings → Graphics: VFX Low / High (default High). Low прекращает ambient/impact/wind sway только lantern assets, восстанавливает rest pose и отключает render connection при пустом active set. High возобновляет обычный sway. Свет, Firefly, Fire, остальная геометрия не переключаются настройкой VFX. Shadows — недействующая заглушка. Пока настройка VFX хранится только в клиентской сессии, не в DataStore; при повторном входе High. Все 10 локалей сгенерированы через существующий каталог.

## Приёмка

Только новые изменения: проверить Low/High на фонаре, близко/далеко для Light/Fire/Sway/Firefly и погасший костёр при возврате; отдельно один Runtime Build/DEV. Native Studio/телефон и GPU timings NOT_RUN. Не менять тени домов или другие системы в этой ревизии.

## M718 · Fire Tuner / Native lights

- Выбрать Bone, BasePart (включая MeshPart) либо существующий Light и нажать USE SELECTED BONE / PART / LIGHT. Выбор не создаёт эффект. Три независимые кнопки Create / edit; существующий свет того же типа переиспользуется. Для нескольких однотипных источников можно выбрать точный Light в Explorer. Новые направленные источники по умолчанию Bottom; Spot 90°, Surface 120°; общий Color/Brightness/Range/Enabled/Shadows (новые Shadows off). Presets сохраняют class/Face/Angle, старый формат без class соответствует PointLight. Fire/Firefly остаются Bone-only.
- SurfaceLight непосредственно в BasePart даёт свет от поверхности; Bone/Attachment — точечный направленный вариант. Для длинного Part LOD измеряет расстояние до ближайшей точки прямоугольной излучающей грани, с учётом CFrame, Size, Face. PointLight/SpotLight продолжают использовать позицию владельца. Существующий Light radius, hysteresis, geometry gate и lifecycle без новых настроек/циклов.
- Новый Part light отмечается Game1PlacedPartLight. Runtime composite сохраняет нативный Light и геометрию родителя; авторские света при managed rig swap клонируются на уникальный совпадающий class/name путь Part, отсутствующий или неоднозначный путь/конфликт имени блокируют замену. Не менять родителя старых источников и не отключать их массово.
- Игровой костёр/камин управляет всеми нативными Light на heat socket и его непосредственных Attachment, сохраняя Face/Angle; общие цвет/яркость/Range/тени задаёт прежний игровой профиль. Если ни одного авторского источника нет, при розжиге создаётся прежний fallback PointLight. Свет на произвольном Part карты независим от топлива.
- Установка Fire Tuner и Game1Bridge, sync, Save Place → Scan → Runtime Build. Проверить создание трёх типов, Face/Angle на Part, длинную панель с обоих концов, LOD hide/return; свет на игровом сокете не включается после затухания. Native Studio/DEV и полный Luau compiler NOT_RUN.

## M719 · Suspension rest pose in Edit

- Fire Tuner → Suspension → Sync hanging lanterns. One explicit batch over `Game1LandscapeDecor`, only managed lantern assets with tether and sway enabled. Uses existing authored `LandscapeSurfacePoint`, pivot and `LandscapeSwayTarget` to compute gravity rest; updates the model and existing tether endpoints, retains length, thickness, pivot offset, authored metadata, lights and hierarchy. Already settled models unchanged; malformed anchors or stale stem anchors reported and skipped. One Undo recording; no native physics.
- Runtime sway consumes the same `LandscapeSuspensionPose`; no new scheduling or graphics behavior. Saved rest geometry is correct before entering sway range, even with VFX Low. New placements or Painter Apply can reset authoring pose; repeat Sync before Save → Scan → Runtime Build. No migration of intentionally fixed non-sway decorations.
- Mocked rigid-transform and XML compiler tests PASS; real Studio, Undo and DEV acceptance NOT_RUN. Next CPU optimization remains BoneFireController static/active separation and Firefly property caching. Shadows and LOD animation deferred by owner; LOD models will move without skeleton animation.

## M720 · CPU: BoneFire / Firefly

- BoneFire retains one registration per supported flame. `Enabled` and ancestry events own lifecycle, independent of the authoritative gameplay and geometry/distance mask. Align once at activation, recompute on Bone/ancestor Bone CFrame or Transform, carrier CFrame, authored offset and external anchor correction. Disabled flames have no pose listeners or membership in dirty/moving sets. Re-enable reads current pose/offset; removal disconnects all subscriptions. Native Fire Heat sign correction remains. Unanchored carriers and models with AnimationController/Humanoid retain bounded polling only while enabled, because physics/native animation may not emit property signals. Registered static world assets are anchored by EnvironmentAssetService.
- The existing 30 Hz callback only drains coalesced pose invalidations and enabled moving fallback, disconnects when neither exists. No whole registry tick. Sway remains the existing owner of model motion; its explicit PivotTo invalidates carrier pose, Low restores rest without changing light attachment.
- Firefly captures authored motion and appearance fields and the PointLight handle on activation/attribute edits. Movement loop writes only position, uses one clock sample and cached frequency, drift, amplitude, lift and roam values. Color goes through AppearanceDebugOverrides; unchanged property values are not rewritten. Existing scan/radius/cap (32) and 30 Hz motion retained. No shadow or visual-policy change. Attribute disable removes the orb and disconnects its listener; range exit/destruction uses the same cleanup.
- Offline Lua controller doubles exercise idle, pose invalidation, disabled/reenabled, offset/profile change, unanchored/animated fallback, stream-out/in, legacy and unrelated particle scope, deferred signals, orb cache and lifecycle. Not engine signal or performance proof. Native Studio/DEV acceptance: stationary and swaying fire, VFX Low rest, campfire extinguish and reentry, firefly movement and distance exit. CPU timings NOT_RUN. Shadows and LOD animation work deferred; simplified MNPC LOD stays unanimated.

## M722 · Firefly light opt-in

**M722 · Firefly light opt-in (offline; native NOT_RUN).** Fire Tuner → Firefly casts light defaults OFF for new and existing markers (missing `LightEnabled` is false) and old presets. Neon orb, motion, color and existing Firefly LOD remain. Edit preview and Runtime allocate a PointLight only for explicit true; switching OFF destroys it, ON restores the authored light parameters. Presets save the flag; runtime compiler and managed Bone-effect clone retain the original Attachment and attributes. No new frame loops, remotes or per-frame attribute reads in Runtime. Existing map lights, lantern attachments, VFX Low/High and Shadows stub unchanged. No automatic High opt-in. Studio/DEV visual and GPU timing NOT_RUN.

Acceptance: near an existing Firefly, verify visual movement with no OrbLight; select its Bone in Fire Tuner, toggle Firefly casts light ON/OFF and inspect Edit preview. Save and rebuild only when changing authored settings; default OFF also works with old Places without migration. Explicit opt-in remains under both existing Firefly distance and Light LOD. Existing decorative lamps are not reparented or modified.
