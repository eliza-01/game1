# M776 — Monster RootPart / Unassigned UI

Диагностика владельца: Mandragora имеет авторский `Part RootPart` (2×2×1, физические флаги включены), содержит 53 кости, визуальные MeshParts соединены Motor6D. Gremlin / Wooden Guardian используют generated root 0.35×0.03×0.35, скелет на меше. Это авторские шаблоны, не navigation shell Runtime. Разный CFrame корня допустим: перенос в единую позицию нарушит bind pose.

## Контракт

- Единственный общий helper-конфиг для создания нового root и нормализации существующего plain Part на detached Monster staging. Нормализация вызывается только из Monster model-load; NPC/player/stand не нормализуют authored root. Rootless сохраняет прежний путь создания и исходную логику CFrame. Не изменять visual MeshPart с именем RootPart, конфликт имён отклонить. Существующий RootPriority не меняется.
- RootPart остаётся той же Instance; проверяются Parent, CFrame, PivotOffset, размеры прочих частей, кадры/Transform костей и Motor6D, Part0/Part1/C0/C1 соединений. При изменении кадра/связи отказ до переименования прежнего ImportedRig, исходный рабочий шаблон сохраняется. Не переводить `asset` в `generated` и не переподчинять кости.
- Runtime `MnpcVisualRig`, `MnpcRigGeometry`, `MonsterRigBuilder`, M746 pinned Gremlin compatibility и `MonsterDeathLifecycle` неизменны. `VisibleBounds` уже исключает RootPart; навигационные размеры, grounding и игровая физика не переписываются. Нового RootBone не добавляем, LOD fingerprint/asset IDs не меняем. Native resize/skin/death acceptance обязательна, не выводится из offline тестов.
- Общий CSS `unassigned-list` (Monsters и NPC): файл отдельной строкой, поля и Assign переносятся по доступной ширине, без фиксированной минимальной ширины всей строки и field-sizing:content. Cache-bust v776. Без изменений API назначения.

## Приёмка

1. Сохранить резервную копию Place. Закрыть Studio, установить plugin, Ctrl+F5 Control Center. Sync только Mandragora. Не публиковать заново и не выполнять массовый Sync исправно работающих монстров.
2. Edit: RootPart 0.35×0.03×0.35, прозрачный, без коллизий, massless. Иерархия, CFrame, PivotOffset, bone frames и Motor6D прежние. Если Sync отклонил изменение authored frame, передать сообщение, не обходить проверку.
3. Play: Mandragora idle/run/attack/death; смерть должна закончиться лежащей позой по её опубликованному death clip. Контроль Gremlin/Guardian, смерть после FULL unload/reacquire и с двумя клиентами. Если клип отсутствует, это отдельная причина; не менять RootBone ради неё.
4. Animations: unassigned file с длинным именем, узкая панель, state/variant/type и Assign доступны, assignment штатный.

Offline Lua doubles + source contracts, browser fixture на реальных render functions с общими CSS (200–1100 px); native Studio/DEV NOT_RUN.
