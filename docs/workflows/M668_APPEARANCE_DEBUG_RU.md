# M668 · Runtime Appearance A/B + collapsed debug dock

CODE_COMPLETE (offline); native Studio/Published DEV NOT_RUN. База M667. Приёмка M666/M667 остаётся открытой.

## Workflow

В опубликованном DEV используется прежний `PublishedDebugAccess` и существующий `debugUi.showPublishedControls` (ON для DEV). Новый раздел или настройки в AM не создаются. После Rojo sync сохранить Place, пересобрать compiled Runtime, опубликовать DEV, перезайти.

При старте все панели общего debug dock скрыты. `DBG +` раскрывает их, `DBG −` закрывает все launcher/panel, не сбрасывая активные диагностические режимы. Обычные игровые кнопки остаются. AP доступен на PC/Mobile, в Studio и авторизованном Published Runtime; GP остаётся Studio-only.

AP → Enable white mode: видимые Workspace Parts/MeshParts становятся белыми Plastic, MaterialVariant очищен; MeshPart.TextureContent = Content.none, SurfaceAppearance целиком временно отсоединён, SpecialMesh texture/vertex tint сброшены, Decal/Texture скрыты (включая PBR). Технические Parts с Transparency=1 не модифицируются до появления. Terrain, частицы, свет, GUI, тени, LOD/дистанции, размеры и collision flags не изменяются. Эффективные физические параметры сохраняются через CurrentPhysicalProperties; при выходе восстанавливается исходное значение CustomPhysicalProperties. Нативные эффекты material switching/physics wake-up требуют проверки; режим не предназначен для обычной игры.

Group — тип/slug ассета (Real Estate, Location, Monster, NPC, Character; прочие по имени модели); Model — конкретный экземпляр. Стрелки выбирают следующую/предыдущую группу или модель. Restore this group / Restore this model восстанавливают исходные параметры одной выбранной сущности, остальные остаются белыми. Restore group сохраняется для последующих объектов типа. Индивидуальная идентичность сохраняется для compiled Location placement ID, House canonical path, MonsterInstanceId и локальных LOD-замен. Для прочих используется конкретный Instance, а не неоднозначное имя. Refresh list читает только текущий реестр; White all again сбрасывает шаги; Disable восстанавливает всё и освобождает связи. Закрытие панели/спойлера не выключает режим. После перезахода режим OFF.

## Архитектура

- AppearanceDebugController: UI и авторизация, общий StudioDebugDock.
- AppearanceDebugSession: один начальный Workspace inventory, только event-driven additions/removals/ancestry/visibility во время ON; без Heartbeat/RenderStepped. Логические группы и индивидуальные exemptions; очистка соединений и pending callbacks при OFF. Списки обновляются на границах команд.
- AppearanceDebugIdentity: слабые локальные метки логического владельца в момент публикации FULL/LOD, house parts, MNPC и face presentation. Не изменяет manifests/registry/attributes ассетов.
- AppearanceDebugOverrides: исходные значения и content references, исходный SurfaceAppearance без реконструкции по ID, точечные подписки свойств. Source-aware чтение/запись для House/Studio preview, статусов, орбов, восстановление source на detached face clone. При невозможности изменения/восстановления сообщается ошибка. Возможны ограничения native replication/SurfaceAppearance при конкурентных изменениях, проверяются отдельно.
- LD boundary capture отмечает white mode на start/end. Это изоляция текстурированного рендера, не выгрузка GPU/cache/CDN; расходы самого debug (массовое включение, события, свойства) не равны обычному gameplay. Для сравнений дождаться завершения первого прохода, сохранить одинаковые сцену, камеру, Q/LOD, не нажимать команды во время захвата. Нативная прозрачность атласа может исчезнуть в белом режиме (ожидаемо).

## Native acceptance

DEV PC/Mobile: один DBG при входе, раскрытие/закрытие, AP. Enable → деревья/дома/персонажи/монстры/оружие белые; restore один дом среди одинаковых, restore группу, пройти через FULL/LOD и stream-out/in, проверить смену оружия/смерть, face, динамическое появление замка. Restore all → точные цвета, материалы и атласы; повторить несколько раз. Два клиента: изменение только на тестирующем. Native пока NOT_RUN. Не считать наличие текстур в кешах ошибкой, проверять фактический рендер. Без новой AM/API/manifest/schema, server remotes или изменений M666/M667.
