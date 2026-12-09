# M802 · Dev inventory / desktop hotbar

## Scope

Временный серверный инвентарь для Studio и опубликованного DEV по существующему `PublishedDebugAccess`. Обычный production без debug controls не получает новые remotes или UI. Существующий Playtest Weapon Selector и Gameplay Test сохранены; во время Gameplay Test новый HUD скрыт и equip блокируется прежним серверным guard. M802a: touch-only устройство (`TouchEnabled and not KeyboardEnabled`) без desktop view и key bindings; PC с сенсорным экраном и клавиатурой получает desktop view. Телефонная монета read-only и не передаёт касание в движение.

## Data / equipment

- `DevInventoryConfig`: 9 ячеек инвентаря, 10 shortcuts, порядок dagger/sword/bigsword/bow, stub `d/s/B/b`.
- `DevInventorySession`: один server-owned набор при входе игрока (через существующий `WeaponEquipService.TestModel` и Database binding `GetAvailable`); стартовые слоты 1–4, отсутствующий опубликованный/синхронизированный предмет оставляет пустую ячейку с диагностикой. Idempotent grant, поздняя DEV authorization покрыта snapshot, очистка при PlayerRemoving. В пределах игровой сессии, не Character profile или DataStore.
- Два dev RemoteFunction в прежнем `WeaponSelectionService`: `GetDevInventory` (snapshot, максимум 4 записи), `UseDevInventoryItem` (integer slot 1–9). Клиент не передаёт slug/тип/статы; разрешённый slot определяется сервером. `SelectWeapon` остаётся отдельным авторизованным инструментом тестирования, не production ownership API.
- Используется один прежний equip transaction: общий cooldown 350 ms, life/attack/GP guards, authoritative model + Database, silent rollback, M800j confirmed switch audio. Повторный use уже экипированного предмета не клонирует модель. Catalog validation через прямой `GetAvailable` вместо обхода списка при каждом запросе.
- Стартовая экипировка не меняется; четыре предмета в инвентаре не означают четыре экипированных модели. Статистика, анимации, урон и звуки — существующие.

## Desktop presentation

- Иконка денег в WalletHud открывает и закрывает тёмный полноэкранный overlay. Никаких заголовков, текста, кнопок закрытия или панелей кроме 3×3. Красные квадратные stub-иконки с d/s/B/b.
- 10 пустых ячеек снизу по центру. Drag из inventory создаёт shortcut, предмет остаётся в исходной ячейке. Drag shortcut → shortcut меняет местами; RMB по shortcut при открытом inventory очищает только ссылку. Клавиши 1–9/0 и click по занятой ячейке используют предмет, пустые ничего не делают. Выделение экипированного предмета — по реплицированному атрибуту. Сами привязки локальны в текущей клиентской сессии, остаются при respawn, не сохраняются после выхода.
- `DevInventoryView` отвечает за UI/geometry, `HotbarBindings` за ссылки, `DevInventoryController` за события и жизненный цикл. Один reusable drag ghost, no polling/Heartbeat; resize только по UI geometry. Полноэкранный слой выше HUD, wallet toggle выше слоя; контекстные клавиши без touch buttons. InputGuard при открытии блокирует движение/атаки/камеру; закрытие при смерти, смене персонажа, GP/Settings/Roblox menu. При фокусе TextBox клавиши пропускаются; focus lost отменяет drag. Никаких новых аудио/сетевых кадровых сообщений.

## Acceptance

1. Studio Play на ПК: 4 предмета, 5 пустых, 10 пустых shortcuts; один и тот же coin toggle открывает/закрывает; нет текста/лишнего UI.
2. Перетащить 4 предмета, включая slot 10. Убедиться, что инвентарь не изменился; 1–9/0 и click переключают соответствующее оружие; пустая ячейка не вызывает equip. Проверить swap и RMB clear.
3. Проверить cooldown, попытку в атаке, смену уже экипированного оружия, rollback, звук M800j. Drag не вызывает удар, overlay блокирует движение, close восстанавливает управление.
4. Death/respawn, character selection, Settings, Roblox menu, GP, TextBox и потеря фокуса. Нет зависшего input lock или ghost. Phone: старый HUD, никаких новых ячеек; касание монеты не запускает движение/атаку.
5. Runtime Builder: сохранить Rojo-synced Place, штатный preflight/DEV publish, два клиента; обычный production с debug off — инвентарь недоступен. Offline tests do not establish native UI or device behavior.

## Offline evidence

M802 4/4 PASS (real modules via Lua with Roblox doubles; typed legacy selection service adapted only for Lua syntax). Focused/regression suite: 54 total, 47 PASS, 1 SKIPPED (diagnostic omitted gameplay atlas PNG), 5 FAIL + 1 ERROR; all six reproduce on M800j baseline: M597 combat owner, M605 death owner, M333 authorization, M593 catalog, two M290 legacy UI tests. M800j sound suite 4/4 PASS, M139 plugin guard 5/5 PASS; verify.py PASS. Native Luau CLI / Studio / published DEV NOT_RUN.

## M802a · Coin input hotfix

Вместо отдельного прозрачного hit target WalletHud создаёт саму desktop coin как TextButton с тем же HUD sprite. Active/Interactable включаются только при ready; положение не копируется. На телефоне это read-only Frame; wallet не имеет WorldInputPassthrough и защищён существующим UiInputGuard. MenuIsOpen наблюдается по изменению свойства. Server session, equip guards, slots, sounds unchanged. Никаких новых polling, remotes или GUI-панелей. Пользователь сообщил, что M802 не открывался на ПК; точная нативная причина не подтверждена.

Для диагностики в Client Command Bar при Play: `print(game:GetService("Players").LocalPlayer.PlayerGui.Game1Wallet:GetAttribute("DevInventoryState"))`. Ready = `ready`; состояния `disabled`, `initializing`, `startup_error`, `invalid_coin`, `remotes_unavailable`, `snapshot_unavailable`, `waiting_character`, `gameplay_test`, `character_scene`, `settings`, `roblox_menu` объясняют блокировку. Ошибка инициализации/снимка выдаёт одно предупреждение, штатная работа без спама. GP остаётся отдельной тестовой системой со своим equip owner.

Offline regression: real WalletHud → Controller → View → server snapshot, actual UiInputGuard with mocked hit list, PC and touch-capable PC, mobile no inventory, menu/life/GP transitions, failed snapshot. Native click routing and published DEV acceptance remain open.
