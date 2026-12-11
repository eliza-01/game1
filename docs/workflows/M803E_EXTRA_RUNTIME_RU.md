# M803e · M755b — Extra Runtime / LOD

## Реализация

- M803f: Roblox сохраняет BasePart.MaterialVariant как XML `MaterialVariantSerialized`. Поддерживаются оба имени, только одно строковое свойство; отсутствующее, дублирующееся, неверного типа или отличающееся от Scan значение сохраняет экземпляр в FULL. Не требуется изменение Place, материалов, manifest schema или Runtime. Повторить Preflight сохранённого источника. Нативная приёмка открыта.

- M754 `Game1AppearanceOverride=true` остаётся источником режима. Scan и сохранённый XML обязаны совпадать по флагу. Все старые проверки identity, collision, shape, geometry, references, scripts и SHA256 сохранены.
- Textureless Extra: saved XML даёт точные Material, Color, MaterialVariant, Transparency, Reflectance, DoubleSided, CastShadow. Material / Color / MaterialVariant сверяются с `extraAppearance` Scan. Все одинаковые настройки хранятся одной записью `extraSolid.uniform`, иначе `extraSolid.parts` по имени визуального MeshPart. Отдельных опубликованных ресурсов нет.
- Общий `ExtraSolidAppearance` применяется в существующих `LocationWorldStreamer` / `LocationCompositeVisual` / `LocationLodAssembly` и Studio Preview. FULL, LOD1, LOD2 используют те же прототипы, Hide — существующая дистанционная политика. Разные материалы требуют полного однозначного соответствия имён LOD-мешей; при несовпадении выбирается доступный корректный уровень/FULL. Геометрия, semantic surface и collision остаются в старых владельцах.
- TextureContent (включая непрозрачный object URI), SurfaceAppearance, ForceField, неизвестное/неполное описание и отличия appearance между Scan/XML не переносятся на чужую UV. Такой экземпляр остаётся в Workspace целиком (native Streaming/существующая визуальная политика), а не блокирует все экземпляры типа. Preflight показывает path, reason и счётчики Extra streaming / Extra FULL. Build сравнивает точное XML сохранённых моделей после записи. Отдельные сложные текстуры/PBR LOD остаются открытой задачей, не заявлены реализованными.
- Runtime marker schema 4 получает необязательные `extraSolid` / `residentExtras` (id, slug) с проверкой на server/client. FloraContactIndex оставляет контактные объёмы сохранённых Extra в live index даже при компиляции того же slug. При отсутствии этих полей прежний контракт неизменен. Rojo freshness блокирует старые скрипты. Не изменяется исходный Place, registry или база данных.
- Не добавлено Heartbeat / remotes / asset IDs / prototype caches. Профиль вычисляется при Preflight/build; для LOD только при подготовке визуала и изменении поколения прототипа. Нативный Studio/Published DEV — NOT_RUN.

## Приёмка

1. Rojo Sync активен. Scan Place в LOD Manager; заново File → Save to File → `place/game1_runtime_source.rbxlx` после синхронизации модулей. Preflight: `stone_fence_02` не блокируется прежним M755 guard; Extra streaming или Extra FULL с объяснением.
2. Для двух экземпляров одного типа Standard/Extra (Ice без TextureContent) проверить Studio Play и отдельный собранный Runtime draft: FULL → LOD1 → LOD2 (если опубликован) → Hide → FULL. Extra сохраняет цвет/материал, Standard не меняется. Столкновение и звук семантического материала прежние.
3. Проверить один Extra с TextureContent/SurfaceAppearance: Preflight сообщает точный путь, Build сохраняет исходную модель, остальные экземпляры того же типа компилируются. У Extra-дерева с сохранённой геометрией контактные эффекты работают. Проверить чистый Output и только затем DEV-публикацию по существующему регламенту.
