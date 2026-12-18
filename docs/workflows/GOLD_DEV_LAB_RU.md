# Отдельная Studio-лаборатория Gold (только DEV)

Gold #61 в рабочей игре не переключён на стек. Лаборатория содержит только 10 синтетических монет, отдельный mini-Place и временную PostgreSQL. В ней нет основной игры, legacy Gold, игровых таблиц, токенов в файлах и прочих профилей. Не выкатывать наружу, не применять миграции 010–012 на рабочей базе и не открывать для этого game2.

## Проверки без Studio

Откройте PowerShell в **отдельной** папке из распакованного архива `gold-studio-dev-lab.zip`. Не запускайте эти команды из checkout игры. Нужны локальный Docker с установленным postgres:17, psycopg и luau-web, которые использует тестовый стенд.

```powershell
$env:pythondontwritebytecode='1'
python .\system\verify\gold_world_studio_fixture.py --self-test --fixture-output artifacts\gold-world-http-evidence.json
node .\system\verify\gold_world_studio_luau.mjs
```

Первая команда проверяет реальный HTTP 127.0.0.1:43825, ACL одного владельца, временную PostgreSQL, точный дебет/подбор/возврат. Вторая использует ответы этого теста, запускает настоящий Lua-адаптер и рендер в симуляторе Roblox-объектов. Рабочий сервер не нужен. Обычный read-only runner нельзя использовать вместо Gold runner: он не выполняет Gold-команды.

## Один ручной Play, не основной проект

1. Откройте **только** `artifacts\gold-world-lab.rbxl` как отдельный локальный Place. HTTP запросы должны быть доступны в копии. Запустите обычный Play, не Local Server с отрицательным тестовым UserId; узнайте свой положительный `game:GetService("Players"):GetPlayers()[1].UserId` из server Command Bar.
2. Создайте новый одноразовый Studio Local Secret `GAME1_ISOLATED_ECONOMY_TOKEN` только для этой проверки. В PowerShell этой scratch-папки запустите `python .\system\verify\gold_world_studio_fixture.py --serve --account-id <твой положительный Studio UserId>`. Введите тот же новый секрет в скрытом запросе. Runner использует строго 43825, не production, и показывает синтетический `characterId`. Если порт 43825 занят, сначала выясните, чей это listener; не завершайте чужой процесс.
3. Только в **server Command Bar активного Play**:

```lua
local p = game:GetService("Players"):GetPlayers()[1]
local s = game:GetService("ServerStorage")
s:SetAttribute("Game1StudioEconomyIsolated", true)
s:SetAttribute("Game1StudioGoldDropDiagnostics", true)
s:SetAttribute("Game1StudioGoldDropAccountId", p.UserId)
s:SetAttribute("Game1StudioGoldDropCharacterId", "<characterId из runner>")
local lab, reason = require(game.ServerScriptService.Game1GoldDev.StudioGoldDropDev).Start()
assert(lab, reason)
```

4. Из той же панели вызовите `game.ServerStorage.Game1GoldWorldLab.DropOne:Invoke(game.Players:GetPlayers()[1])`. В мире появится маленькая метка DEV Gold. Подойдите и используйте подсказку Pick up. `game.ServerStorage.Game1GoldWorldLab.Snapshot:Invoke(game.Players:GetPlayers()[1])` читает точный счётчик: **10 → 9 → 10**. Нормальной сумки и обычного игрового кошелька в лаборатории нет.
5. Чтобы проверить возврат: ещё раз выбросьте монету и вызовите `game.ServerStorage.Game1GoldWorldLab.Stop:Invoke(game.Players:GetPlayers()[1])`. Не завершайте runner. Вызовите .Start() из шага 3 заново, затем `game.ServerStorage.Game1GoldWorldLab.RecoverFirst:Invoke(game.Players:GetPlayers()[1])`. Snapshot снова 10. Истёкший неподдерживаемый мир также допускает возврат только исходному владельцу.
6. Остановите Play без сохранения. Нажмите Ctrl+C **в окне своего Gold runner**, удалите созданный Local Secret. Не оставляйте работающий listener без нужды. Атрибуты выставлялись только в Play.

## Границы

- Нет client Remote и нет подключения к обычному runtime/startup. Без Studio, server-контекста, обоих флагов, совпадающего владельца и тестового listener ничего не включится. При обрыве связи метки исчезают; повторный Drop сохраняет тот же UUID до подтверждения. UI строится только по текущему Open, не по квитанции записи.
- В рабочей игре лаборатория не добавляет передачу, выброс или оплату Gold. Основной rollout ещё не начат.
- Rojo-сборка отдельного Place и автоматические тесты прошли. Нативный Play с Local Secret автоматикой не выполнялся. Не считать это включением Gold в основном проекте.
- В дальнейшем нужны безопасный server-only транспорт, управление миром и лимиты предметов; отдельная миграция legacy возможна только после запрета записи старых серверов и сверки фактических сумм. Не запускать миграции из тестовой копии против рабочего DSN.
