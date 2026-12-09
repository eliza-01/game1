# M800c · Native Roblox Surface Audio

Единый классификатор `src/shared/audio/SurfaceSoundMaterial.luau`, используется RunSurfaceSound (M799/M799b) и CombatContactCues (M800: melee/bow). Обычные Parts уже поддерживались с M799, но `default` и неизвестный Location slug ошибочно позволяли fallback на native Material; таблица native families была неполной.

## Источник материала

1. Terrain — материал существующего raycast. Actor body groups не считаются world contact.
2. Зарегистрированный Location Asset — canonical slug (`Game1DecoAssetSlug` / `LandscapeAssetSlug`, aliases), `LocationAssetRegistry.surfaceMaterial` всегда главный. `default`, неподдерживаемый semantic key или неизвестный slug дают fallback (step: Timeline, contact: silent). Не читаем visual Material. Если registry identity отсутствует, explicit `Game1LocationSurfaceMaterial` авторитетен, в том числе `default`.
3. Generated Location/House colliders (`Game1LocationCollisionOwned` / `Game1HouseCollisionOwned`) без semantic identity не получают случайный native Material.
4. Остальные физические BaseParts (включая MeshPart, UnionOperation, Part внутри обычной Model) — фактический `RaycastResult.Material`; MaterialVariant сохраняет свою base Enum.Material. Никакой регистрации моста, поиска визуального соседа, дополнительного raycast или нового scheduler.

Sounds → Environment → Materials и Gameplay → Combat contacts: прежние две колонки Terrain · Roblox / Assets / Roblox Parts. Вторая колонка разделяет источник классификации, но намеренно переиспользует одну звуковую группу на материал для registered и native props. Отдельная третья bank не нужна; существующие настройки, Audio IDs, sourceDigest, Timeline и warm-up без изменений. По мосту из WoodPlanks и Limestone выбираются Wood и Stone соответственно; зарегистрированный wooden asset с native Limestone остаётся Wood.

## Canonical mapping (45 Enum.Material)

| Group | Native Roblox Material |
| --- | --- |
| Earth | Ground, Mud |
| Grass | Grass, LeafyGrass |
| Snow | Snow, Ice, Glacier |
| Sand | Sand, Salt |
| Stone | Rock, Slate, Basalt, CrackedLava, Limestone, Sandstone, Granite, Marble, Concrete, Brick, Cobblestone, Pavement, Pebble, Asphalt, CeramicTiles, ClayRoofTiles, RoofShingles, Plaster |
| Metal | Metal, CorrodedMetal, DiamondPlate, Foil |
| Wood | Wood, WoodPlanks |
| Fallback | Plastic, SmoothPlastic, Neon, Fabric, Glass, ForceField, Air, Water, Cardboard, Carpet, Leather, Rubber |

Семь согласованных групп. Последние 12 материалов явно не входят в эти группы (не подменяем пластик/ткань/стекло случайным Stone). Незнакомые будущие Enum тоже fallback. Asphalt/керамика/кровля/штукатурка используют ближайшую Stone family; Salt — Sand. Источник списка Enum: https://create.roblox.com/docs/reference/engine/enums/Material (09.12.2026). Таблица редактируется централизованно в ROBLOX map Luau-модуля; отдельного редактора группировок и схемы данных нет.

## QA

Проверить native bridge из WoodPlanks/Limestone без slug, бег по нему и удар/стрелу по обеим деталям; сравнить с Terrain и зарегистрированным деревянным asset, у которого collision Material иной. Проверить generated collider без semantic identity, default/unknown и Unique steps. Шаги M799b не изменены. Сборка Runtime штатная, Rojo Sync перед сохранением Place. Native Studio/DEV NOT_RUN.
