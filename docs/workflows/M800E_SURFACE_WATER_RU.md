# M800e · Unified surface bindings / Water contact audio

База M800d. KBN-0045. Runtime geometry/animation owners remain unchanged.

## Единые материалы

- Sounds → Environment → Materials → Run · Surface contact: семь Common `step` групп (Earth, Grass, Snow, Stone, Sand, Metal, Wood), одна привязка на материал. Timeline по-прежнему определяет момент шага, gain и Unique override; M799b/M800d timing не меняется.
- Gameplay → Combat contacts: по одной таблице семи Common `hit` групп на Melee и Bow; Body отдельный. Классификатор M800c различает источник (Terrain Material / семантический Surface Material зарегистрированного ассета / обычный Roblox Part Material), но lookup общий. Managed Default не превращается в native Material.
- Новая проекция: `materials.surface[family]` / `combat[mode].surface[family]`. Старая двухбанковая авторская запись читается без модификации на startup/export; единственные/одинаковые назначения объединяются. При конфликте временный выбор Terrain, обе сохранённые ссылки защищены от reassign, обе группы показаны в warnings. Автор выбирает значение и подтверждает Save для соответствующего раздела (CAS + confirmMerge); до подтверждения исходные данные сохранены. Melee/Bow не смешиваются. WAV, Audio ID, Timeline, зоны, Mixer не меняются.
- `Surface.Bindings` читает старый generated runtime только как переходную совместимость до следующего экспорта. Verify поддерживает валидную старую проекцию до рестарта Control Center; новый экспорт пишет только `surface`.

## Water events

Sounds → Gameplay → Events → Water contact → Water · enter / Water · exit (с M800h; ранее Environment → Events). Common группы, события `waterenter`, `waterexit`. Канонические имена `splash_waterenter_01.wav`, `splash_waterexit_01.wav`, варианты `02`, `03` и т.д. Публикация/last-approved fallback как у остальной Library. Одни настройки на Characters/NPCs/Monsters, без зависимости от Timeline, weapon set, gender или rarity.

`WaterContactSound` использует существующий SoundEngine: собственный персонаж — state `Swimming` (30 Hz existing general subscriber, две последовательные пробы); другие игроки и MNPC — `MnpcClientSpatialIndex` + общая `SurfaceSwimmingContact.AudioSurface` (4 Hz, до 32 ближайших удалённых акторов; до одного floor ray только на water candidate). Удалённая точка является локальной оценкой на основе геометрии, а не изменением серверной механики. Первое наблюдение, смена root, смерть, удаление и перемещение >24 studs за одну пробу сбрасывают baseline; нет ложного события при первоначальном обнаружении или уходе актора из радиуса. Две последовательные пробы подавляют кратковременный дребезг. Короткий переход менее двух проб может быть пропущен. При удалённом наблюдении задержка до ~0.5 s в обычной нагрузке. Позиция звука — фиксированная точка контакта около корня актора. Пул 24 one-shot + 6 loop + 2 music, existing fixed contact emitter, priority Characters (ниже OwnStep). Никаких новых RemoteEvents, Heartbeat, постоянных Sound instances. Если нет одобренных слышимых water groups, обработчик не запускается. Local owner не выполняет дополнительных raycasts; удалённые — до 128 индексных проб/сек на клиент и до 128 floor rays/сек в предельном случае, обычно меньше (только найденная поверхность). Серверный `IsSwimming` контракт сохранён.

Scope: текущие горизонтальные Water Tuner / `Game1WaterSurface` и существующий порог плавания M771. Декоративные/вертикальные поверхности и мелководье без перехода Swimming не создают событие; Terrain voxel water не входит в текущую механику плавания. Native Studio/DEV/mobile tests still required. При отсутствующей streamed воде удалённая оценка может быть неточной; без изменения серверного контракта/репликации.

## Приёмка

1. Выбрать одну группу Stone: проверить Terrain, обычный Limestone Part и зарегистрированный Stone с техническим коллайдером. Аналогично Wood и переход Grass→Wood в одном run. Body/Melee/Bow независимы.
2. Проверить реальные прежние настройки: совпадающие/единственные назначения сохраняются; если разные, выбрать нужное значение в Materials/Combat, подтвердить Save. Перезапустить Control Center, проверить generated projection и Runtime Preflight.
3. Зарегистрировать/опубликовать обе Common группы и назначить в Events. Проверить вход/выход/прыжок из глубокой воды, отсутствие повторов при плавании/ожидании, локального игрока, второго игрока и MNPC около границы. Не должно быть всплесков от удаления актора, телепорта, первичного обнаружения. Проверить мост над водой и мелководье согласно M771.
4. Проверить на ПК/телефоне, включая существующую синхронизацию шагов и удары, при загруженном пуле. Native NOT_RUN в среде разработки; Lua tests use doubles, no engine audio/physics timings.

## Проверки

94/94 профильных и регрессионных теста PASS (M747–M751, M771/M772, M795–M800e, Luau preflight guard); 5/5 M800e, Chromium и Lua doubles. Verify.py и JavaScript syntax PASS. Native Studio/DEV NOT_RUN.
