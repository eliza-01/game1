# M755a · Extra Range / Landmark

Основа M754. Первый этап расширения Extra, приоритет — видимость самостоятельных статических элементов вулкана. M754 Material/Color/Texture сохраняется как проверенный связанный override. Независимые Material/Color и скомпилированный LOD зарегистрированных Extra-размещений остаются задачей M755b; запрет M754 на их компиляцию не снят.

## Studio · Plugins → game1 → Extra Range

Выбирать один элемент в Explorer. Для Block Fire можно выбрать `Game1FireDirectionBlock` (Attachment с одним Block Fire) или сам `Game1BlockFire` (ParticleEmitter). Для Light — конкретный PointLight/SpotLight/SurfaceLight. Для лавы — Part, зарегистрированный Water Tuner. Обычные anchored Part/MeshPart и поддерживаемые статические CSG/клинья тоже доступны. Не меняет внешний вид, физику, привязку огня, опубликованные ассеты или глобальные дистанции.

- Apply Range: индивидуальные пороги 20–10000 studs. Для Water FULL ≥20 и Hide ≥ FULL+25. Между FULL и Hide виден авторский одноцветный Part, без движения сгенерированных текстур/ряби. После Hide визуальный Part скрыт. Для обычного Part без упрощённой геометрии, Light и Fire — только Hide/Off, без искусственного LOD1. Не путать расстояние видимости Light с его радиусом освещения.
- Show range zones: жёлтый FULL, красный Hide. Сферы для точечных эффектов, для поверхностей — приблизительные ограничивающие объёмы (не точные скруглённые расстояния до граней). Adornments только CoreGui, не сохраняются в Place, удаляются при смене выбора, закрытии dock и выгрузке плагина.
- Reset to defaults: удаляет только собственные атрибуты/тег Range, наследует прежнюю систему. Для Light/Fire глобальный порог 0 сохраняет отключение всей категории. При удалении Water Tuner очищается водоспецифический FULL, но Hide остаётся; при повторном применении воды без FULL анимация ограничена исходным профилем и Hide.
- Set Extra / Restore Standard M754 остаются без изменений, не отменяют Range.

## Native streaming / landmark

Индивидуальный порог визуализации не гарантирует присутствия BasePart у клиента за границами Workspace streaming. При необходимости выделить специально подготовленную небольшую самостоятельную Model (под Workspace или Folder, не вложенную в Model), 1–32 закреплённых статических Parts, без управляемых ассетов, акторов, скриптов и пакетов. Нажать Keep landmark resident. Это явная установка Roblox ModelStreamingMode.Persistent с сохранением прежнего режима для Restore streaming mode. Не перемещает объекты автоматически. Не применять ко всему вулкану/городу, если достаточно отдельной компактной лавы, света и огня. Persistent сохраняет экземпляры в памяти клиентов даже после визуального Hide; это НЕ физическая выгрузка. Глобальный StreamingTargetRadius не меняется. Нативный рендерер Roblox может дополнительно ограничивать дальний свет/частицы.

Пример: Lava FULL 200, Hide 1500; Block Fire Hide 800; Light Hide 1000; небольшая статическая Model со всеми тремя — resident при необходимости. При желании для дальнего вида авторить яркий цвет/Neon на лаве после применения Water Tuner. Не поднимать физический радиус света ради дистанции наблюдателя (Roblox ограничивает Range света).

## Runtime ownership / Scan

Атрибуты `Game1ExtraRangeHide`, `Game1ExtraRangeFull` (water only), тег `Game1ExtraRangeVisual` на BasePart, `Game1ExtraResidentPrevious` на resident Model. Отдельная регистрация ассета не нужна; обычный Place Registry Scan их не редактирует. Самостоятельные landmark-элементы не превращаются в зарегистрированные Location placements. Runtime Preflight и отчёт содержат отдельные counts Extra Range и Resident landmarks. Компилятор проверяет сохранённые XML признаки/классы/допустимую структуру, сравнивает точные свойства и дерево resident-модели до/после; при конфликте с managed/compiled placement останавливается. Числовые атрибуты валидируются Studio и runtime Lua; XML-бинарь атрибутов не декодируется в значения. Новых Runtime-сервисов/Heartbeat/RemoteEvents нет. Существующий LocationWorldStreamer управляет LocalTransparencyModifier для tagged Parts, WorldEffectLod — Enabled Light/Fire, WaterSurfaceRenderer — generated layers. Вода измеряет анимационную дистанцию от камеры (прежняя схема); Part и Light/Fire используют существующую позицию наблюдения игрока. Существующие bands/hysteresis сохранены. Physics не трогаем.

## QA

Проверить Studio Edit: открыть dock, назначить разные дистанции, Show range zones, закрыть dock, сохранить .rbxlx. Play: пройти обе границы в обе стороны; сравнить с обычным водой/светом/огнём рядом. Проверить on/off/смерть gameplay эффекта не переопределяются. Проверить Native streaming: вне target radius resident группа доступна, отключение диапазона выключает визуал/эффект; Restore возвращает исходный ModelStreamingMode. Scan, Runtime Preflight и Build: counts и атрибуты должны сохраниться. DEV mobile test обязателен до публикации. Независимые appearance-флаги, зарегистрированный Extra FULL/LOD1/LOD2 и настоящая выгрузка landmark-прокси остаются открыты.

## M755a.1 · Preview hotfix

Жёлтая и красная зоны используют двустороннее отображение (`DoubleSided`) и `AlwaysOnTop`, прозрачность 0.75. При вводе временно несовместимых FULL/Hide корректные отдельные радиусы остаются видимыми; предупреждение под шкалой, Apply не сохраняет недопустимую пару. Проверить 100 → 200 при камере внутри объёма, затем 100 → 1000, закрытие dock и отсутствие объектов предпросмотра в Place. Native Studio NOT_RUN. Runtime, сохранённые значения и правила валидации не изменены.
