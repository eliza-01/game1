# M680 · Gameplay HUD presentation

База M679 (иконки видны, но поверх них оставался fallback). Не меняет опубликованный ID 128023808304158 и 20 sprite rects. Не меняет авторские изображения, debug glyphs, socket activation, серверные E/F, input ownership и combat.

- `HudIcons`: текст TextButton скрывается независимо от поздних изменений Text. В valid sprite path fallback изначально невидим; событие IsLoaded и общий ограниченный 8 сек readiness check снимают его. При недоступности отображается исключительно текст, спрайт прозрачен. Позднее событие IsLoaded заменяет fallback. Нет постоянного frame loop, нового загрузчика или явного network fetch. Native IsLoaded delivery не проверено.
- `HudPressFeedback`: общий визуальный UIScale на центрированном canvas, 0.90 за 70 мс, возврат 1 за 120 мс. MouseButton1 и touch, повторная попытка удержания игнорируется, освобождение по End/Cancel, focus loss и destroy. Не меняет hitbox GUI, не вызывает gameplay callbacks. Пассивные Coins и отдельный debug dock не анимируются.
- `WalletHud`: прозрачный общий контейнер, отдельная плашка числа с padding; Coins без второго фона. Desktop weapon launcher больше не возвращает подложку после Icons.Apply.
- `HouseDoorActions`: OPEN → DoorOpen, CLOSE → DoorClosed, UNLOCK → LockOpen, LOCK → LockClosed. Только презентация; kind, разрешения, prompt routing и действие сохранены. Character Creation lock остаётся индикатором состояния синхронизации, не door action.
- `HouseSocketPromptController` + `MobileLayout.InteractionIcons`: единый вертикальный стек. При двух действиях lock выше door, нижний слот остаётся неподвижен при смене количества действий. Только над skill arc, с DeviceSafeInsets и измерением CoreUISafeInsets как у combat HUD. На коротком экране стек смещается в пределах пространства над arc, чтобы обойти weapon slots, размер ограничен доступной высотой для двух действий. Существующие offsets сохраняются. Desktop сохраняет правый dock с фиксированным нижним слотом; текстовые campfire/elevator/chest prompts не меняются. Нет внешней подложки у icon-only stack.

## Acceptance

Offline: actual renderer/press mock including missing signal, timeout, invalid/missing data, remount; actual geometry 40 viewport/size cases; M666 actual door and padlock transitions; verify.py and plugin ambiguity preflight. Native Studio/Published and real touch/tween timing NOT_RUN. PNG omitted in diag; original atlas not edited. Install with fresh Play; only Host Agent restart for Mechanics description, no Docker rebuild, Studio Plugin or forced Rojo restart.
