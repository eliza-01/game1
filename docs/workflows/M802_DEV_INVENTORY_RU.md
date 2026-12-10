# M802 · Dev inventory / desktop hotbar

## Scope

Временный серверный инвентарь для Studio и опубликованного DEV по существующему `PublishedDebugAccess`. Обычный production без debug controls не получает новые remotes или UI. Существующий Playtest Weapon Selector и Gameplay Test сохранены; во время Gameplay Test новый HUD скрыт и equip блокируется прежним серверным guard. M802a: touch-only устройство (`TouchEnabled and not KeyboardEnabled`) без desktop view и key bindings; PC с сенсорным экраном и клавиатурой получает desktop view. Телефонная монета read-only и не передаёт касание в движение.

## Data / equipment

- `DevInventoryConfig`: 9 ячеек инвентаря, 10 shortcuts, порядок dagger/sword/bigsword/bow, stub `d/s/B/b`.
- `DevInventorySession`: один server-owned набор при входе игрока (через существующий `WeaponEquipService.TestModel` и Database binding `GetAvailable`); стартовые слоты 1–4, отсутствующий опубликованный/синхронизированный предмет оставляет пустую ячейку с диагностикой. Idempotent grant, поздняя DEV authorization покрыта snapshot, очистка при PlayerRemoving. В пределах игровой сессии, не Character profile или DataStore.
- Два dev RemoteFunction в прежнем `WeaponSelectionService`: `GetDevInventory` (snapshot, максимум 4 записи), `UseDevInventoryItem` (integer slot 1–9). Клиент не передаёт slug/тип/статы; разрешённый slot определяется сервером. `SelectWeapon` остаётся отдельным авторизованным инструментом тестирования, не production ownership API.
- Используется один прежний equip transaction: hotbar cooldown 100 ms / legacy selector 350 ms (M802h), life/attack/GP guards, authoritative model + Database, silent rollback, M800j confirmed switch audio. Повторный use уже экипированного предмета не клонирует модель. Catalog validation через прямой `GetAvailable` вместо обхода списка при каждом запросе.
- Стартовая экипировка не меняется; четыре предмета в инвентаре не означают четыре экипированных модели. Статистика, анимации, урон и звуки — существующие.

## Desktop presentation

- Иконка денег в WalletHud открывает и закрывает тёмный фон только в пределах сетки 3×3 (M802h). Никаких заголовков, текста, кнопок закрытия или панелей кроме 3×3. Красные квадратные stub-иконки с d/s/B/b.
- 10 пустых ячеек снизу по центру. Drag из inventory создаёт shortcut, предмет остаётся в исходной ячейке. Drag shortcut → shortcut меняет местами; RMB по shortcut при открытом inventory очищает только ссылку. Клавиши 1–9/0 и click по занятой ячейке используют предмет, пустые ничего не делают. Выделение экипированного предмета — по реплицированному атрибуту. Сами привязки локальны в текущей клиентской сессии, остаются при respawn, не сохраняются после выхода.
- `DevInventoryView` отвечает за UI/geometry, `HotbarBindings` за ссылки, `DevInventoryController` за события и жизненный цикл. Один reusable drag ghost, no polling/Heartbeat; resize только по UI geometry. Прозрачный ScreenGui выше HUD при открытии; затемнение только сетки, wallet toggle выше слоя; контекстные клавиши без touch buttons. InputGuard при открытии блокирует движение/атаки/камеру; закрытие при смерти, смене персонажа, GP/Settings/Roblox menu. При фокусе TextBox клавиши пропускаются; focus lost отменяет drag и pending equip. Никаких новых аудио/сетевых кадровых сообщений.

## Acceptance

1. Studio Play на ПК: 4 предмета, 5 пустых, 10 пустых shortcuts; один и тот же coin toggle открывает/закрывает; нет текста/лишнего UI.
2. Перетащить 4 предмета, включая slot 10. Убедиться, что инвентарь не изменился; 1–9/0 и click переключают соответствующее оружие; пустая ячейка не вызывает equip. Проверить swap и RMB clear.
3. Проверить быстрые переключения 1–9/0 и click во время звучания предыдущего оружия, 100 ms hotbar cooldown, pending latest intent при сетевой задержке, попытку в атаке, смену уже экипированного оружия, rollback, звук M800j. Drag не вызывает удар, существующий modal input guard блокирует движение, close восстанавливает управление.
4. Death/respawn, character selection, Settings, Roblox menu, GP, TextBox и потеря фокуса. Нет зависшего input lock или ghost. Phone: старый HUD, никаких новых ячеек; касание монеты не запускает движение/атаку.
5. Runtime Builder: сохранить Rojo-synced Place, штатный preflight/DEV publish, два клиента; обычный production с debug off — инвентарь недоступен. Offline tests do not establish native UI or device behavior.

## Offline evidence

M802 4/4 PASS (real modules via Lua with Roblox doubles; typed legacy selection service adapted only for Lua syntax). Focused/regression suite: 54 total, 47 PASS, 1 SKIPPED (diagnostic omitted gameplay atlas PNG), 5 FAIL + 1 ERROR; all six reproduce on M800j baseline: M597 combat owner, M605 death owner, M333 authorization, M593 catalog, two M290 legacy UI tests. M800j sound suite 4/4 PASS, M139 plugin guard 5/5 PASS; verify.py PASS. Native Luau CLI / Studio / published DEV NOT_RUN.

## M802a · Coin input hotfix

M802a заменял desktop coin на TextButton; M802g возвращает исходный Frame и подключает InputBegan без отдельного hit target. В M802a Active/Interactable включались только при ready (отменено M802f); положение не копируется. На телефоне это read-only Frame; wallet не имеет WorldInputPassthrough и защищён существующим UiInputGuard. MenuIsOpen наблюдается по изменению свойства. Server session, equip guards, slots, sounds unchanged. Никаких новых polling, remotes или GUI-панелей. Пользователь сообщил, что M802 не открывался на ПК; точная нативная причина не подтверждена.

Для диагностики в Client Command Bar при Play: `print(game:GetService("Players").LocalPlayer.PlayerGui.Game1Wallet:GetAttribute("DevInventoryState"))`. Ready = `ready`; состояния `disabled`, `initializing`, `startup_error`, `invalid_coin`, `remotes_unavailable`, `snapshot_unavailable`, `waiting_character`, `gameplay_test`, `character_scene`, `settings`, `roblox_menu` объясняют блокировку. Ошибка инициализации/снимка выдаёт одно предупреждение, штатная работа без спама. GP остаётся отдельной тестовой системой со своим equip owner.

Offline regression: real WalletHud → Controller → View → server snapshot, actual UiInputGuard with mocked hit list, PC and touch-capable PC, mobile no inventory, menu/life/GP transitions, failed snapshot. Native click routing and published DEV acceptance remain open.

## M802e · Partial Rojo sync / startup isolation

Owner log: `Game1Shared:WaitForChild("inventory")` infinite yield at WeaponSelectionService:11; client WalletHud reports missing DevInventoryController; subsequent server services never started, resulting in missing UI. Project mappings recursively cover src/shared, src/server and src/client; why the running Studio tree lacked new folders remains unverified. Keep the existing mapping. Start the regular selector first, then optional inventory as a separate catalog entry (`Service_DevInventoryService` health). Missing server-owned dependencies fail immediately; client dependencies use bounded waits. No new gameplay loops or remotes.

Keep the Studio Rojo plugin connected for routine patches. Stop Play and let the existing session sync the project. Restart only after a diagnosed sync failure, not as an installation step. In Edit Command Bar run `system/verify/studio_m802e_inventory_sync.luau`: all five modules must report OK before saving the Place or starting Play. Verify server `CoreServicesReady` and `Service_DevInventoryService` after Play. Native Studio not executed here. The unrelated startup `dragon_divider` level/binding warning and duplicate Cloud warning are outside this patch.

## M802f · Независимый запуск WalletHud

В дампе 2026-12-10 02:58:33 все пять inventory modules и исходники M802e присутствуют. Place binary и свежий Studio Output отсутствуют, поэтому точная нативная причина исчезновения монеты не доказана. Устранены независимые дефекты цепочки: WalletHud ранее запускался последовательно после combat/audio controllers, а видимость зависела от наличия Gold. Теперь самостоятельная защищённая startup task запускает WalletHud до остального gameplay boot; иконка и баланс отображаются при Alive, до репликации Gold баланс — `—`, не фиктивный ноль. Инвентарь подключается отдельно при первом Alive, не меняет Active/Interactable монеты, Controller.canUse по-прежнему проверяет все modal/character guards. Phone остаётся read-only. Добавленный в M802f временный G и opt-in fallback удалены M802g по требованию владельца; сохранён только исходный renderer. Lifecycle disconnect on wallet destruction. No new polling, Heartbeat, remotes or server work.

Offline acceptance: actual WalletHud, actual HudIcons + current generated atlas, actual inventory controller/view/remote path via Roblox doubles. Missing inventory modules, denied snapshot, delayed Gold, art mount error, cold atlas → sprite replacement, idempotent Start, death/respawn, PC and touch-capable PC, mobile and world input guards. Native Studio Play / DEV not executed. Для диагностики при Play Client Command Bar: `local w=game.Players.LocalPlayer.PlayerGui:FindFirstChild("Game1Wallet"); print(w and w:GetAttribute("WalletRevision"), w and w:GetAttribute("WalletState"), w and w:GetAttribute("WalletArtState"), w and w:GetAttribute("DevInventoryState"))`. Историческая диагностика M802f; в M802g WalletArtState удалён.

Workflow: Rojo stays connected; do not stop/restart Rojo before patches. After regular sync, Stop/Play. If modules are missing use the existing read-only M802e Edit check; diagnose the specific sync discrepancy before any restart. No Control Center/plugin reinstall for this runtime patch.

## M802g · Оригинальная монета

Владелец сообщил о цветной букве вместо монеты после M802f. Удалён введённый M802f `showCoinFallback` и параметр `immediateFallback` в HudIcons; весь HudIcons восстановлен из дампа 2026-12-10 02:58:33 (до M802f). WalletHud снова создаёт исходный Frame размером 56×56 и вызывает `Icons.Mount(coin,"Coins",nil,1)` без смены цвета, изображения, спрайта или размеров. Сохраняются независимый startup, ожидание Gold и read-only mobile. Frame Active=true, без WorldInputPassthrough; контроллер подписан на InputBegan только MouseButton1, проверяет существующие modal/life guards. Никаких новых GUI-элементов, fallback, remotes, timers или серверных изменений. Штатный общий renderer сохраняет собственную ранее существовавшую диагностику недоступности атласа.

Приёмка: исходная монета на ПК и телефоне; на ПК два клика открывают/закрывают inventory; нет лишней кнопки и буквы G; drag, hotbar и equip unchanged. Синхронизация Rojo обычная, не перезапускать. Нативный Studio/DEV тест остаётся открытым.

## M802h · Drag coordinates / compact background / responsive hotbar

Owner requests: center the dragged icon on the pointer; no fullscreen dimming; consecutive hotbar activations while the previous switch sound plays. Use `InputObject.Position` consistently for drag start/move/end and hit-testing against `AbsolutePosition`; both share the documented CoreUISafeInsets coordinate space. Convert ghost position to its ScreenGui-local origin. Remove DarkOverlay, reuse the grid background; modal input guard unchanged, no mobile inventory.

Hotbar formerly discarded presses during the shared 350 ms cooldown and an in-flight RemoteFunction. Neither controller nor server reads sound playback state. Preserve the authoritative equip transaction, authorization, ownership, life/attack/GP guards and old selector cooldown; hotbar uses a shared-config 100 ms anti-spam interval. At most one in-flight request plus one latest pending slot; only a pending request can schedule a one-shot delay. One bounded retry of an explicit server throttle response, unless superseded or cancelled. No prediction, no audio changes, no new remotes or perpetual loops. Cancel pending on focus/lifecycle/modal changes; dispatch checks life and attack. Overlapping audio still uses M802b pool. Native Studio/DEV remains NOT_RUN.
