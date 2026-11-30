# M677 · Local development lifecycle + Debug Dock

База M676 (функционально принята владельцем). Native Windows / Docker Desktop / Studio: NOT_RUN.

## Debug

Общий TOP = 8 + 44 px вместо 8. DBG, все launchers, reflow рядов и верхние окна используют одну точку отсчёта; нижние адаптивные окна остаются привязаны к нижнему краю с уменьшенным доступным пространством. Debug permissions, иконки и игровой HUD не менялись.

## Rojo

Rojo остаётся на Windows (rokit 7.7.1, 127.0.0.1:34882). Windows bind mount в Linux Docker может терять события изменения файлов; переезд в Docker не является исправлением этой причины. `sync.ps1` проверяет владельца порта и `/api/rojo` (projectName, sessionId). Healthy listener переиспользуется; если порта нет, verify и detached start с абсолютным путём project, stdout/stderr в `.control-center/rojo*.log`. После запуска проверяется фактическая готовность до 30 s. `-status` только читает состояние, `-restart` перезапускает только идентифицированный managed listener после verify. Чужой или неоднозначный PID не останавливается. Старый listener с канонической относительной командой и projectName game1 оставляется работающим; для перехода на managed запуск один раз остановить старый sync в его окне, затем `sync.ps1`. Если окно скрыто, сначала определить PID через `sync.ps1 -status`, вручную завершить именно старый процесс. Это не watchdog: восстановление при следующем ensure, не автоматический перезапуск в произвольный момент. Готовность сервера не означает, что Studio plugin подключён или уже применил все изменения. При изменении project manifest / tool версии или проблемах файлового наблюдения использовать `-restart` и переподключить Studio при необходимости. Не держать Studio Play при применении патча.

## Control Center

Раньше запуск всегда убивал агент, `docker compose up -d --build` пересобирал образ; stop выполнял compose down для всего проекта, включая DB. Теперь compose up -d согласует конфигурацию без принудительного build/down. Host Agent сохраняется, если его PID и путь скрипта совпадают; чужой listener блокирует запуск. HTTP readiness проверяется через существующий `/api/agent/info` и сверку projectRoot/владельца порта. Статические файлы монтируются read-only в тот же root `/app/static`; no-store сохранён, после обновления страницы видны изменения без рестарта. При первой установке Compose может пересоздать только web container из-за новой конфигурации mount. Python store constructors, миграции и экспорты остаются неизменными (не удаляем необходимые операции старта); избегаем их повторения при неизменном агенте.

| Изменение | После проверки |
|---|---|
| Luau runtime | `& .\sync.ps1` (не останавливает здоровый сервер) |
| JS/CSS/HTML | Обновить страницу, без restart |
| Docs/Kanban (читаются с диска) | Обновить страницу |
| Python Host Agent / startup exports / .env.local | `& .\control-center.ps1 -restartagent -nobrowser` |
| Web proxy / Dockerfile | `& .\control-center.ps1 -buildweb -nobrowser` |
| Compose config | `& .\control-center.ps1 -nobrowser` |
| Studio plugin | Existing install only if changed; restart Studio |
| Явное полное выключение | `& .\control-center-stop.ps1` |

Не рестартовать агент в процессе публикации, захвата, записи. Startup dependencies / config changes оцениваются по составу патча, автоматического reload Python нет. Измерения скорости и надежности на устройстве владельца не проведены.

## M678 · Исправление протокола Rojo

Rojo 7.7.1 использует `application/msgpack` вместо JSON. `system/tools/rojo_status.py` читает `/api/rojo` без proxy, проверяет поля projectName/serverVersion/sessionId. Для установки зависимости один раз выполнить `python -m pip install -r system/tools/requirements-rojo.txt`; bootstrap делает это автоматически. Ошибка декодирования отображается в диагностике и не разрешает останавливать чужой listener. Control Center не перезапускается. Native Windows NOT_RUN.

## M682a · Разделение readiness и ownership

В M682 владелец повторно получил `port 34882 already in use`, хотя `rojo_status.py` успешно прочитал API (`project: game1`, `process: rojo.exe`). Старый критерий одновременно требовал конкретную форму аргументов запуска; это не условие доступности сервера. Фактическая командная строка второго PID пока неизвестна.

`sync.ps1` и `-status` сохраняют отвечающий Rojo с ожидаемым именем проекта. Явный абсолютный путь к другому проекту/каталогу блокируется. Для bare `serve`, относительного пути или неизвестной формы запуска выводится предупреждение: имя проекта подтверждено API, каталог исходников не подтверждён. Такая сессия не перезапускается автоматически; `-restart` требует доказанной принадлежности через абсолютный аргумент. Перед остановкой повторно проверяются PID, CreationDate и путь. Успешный ensure не подтверждает подключение Studio или применение файлов. Нативная проверка Windows/Studio: NOT_RUN до запуска у владельца. Hotfix независим от M683; Control Center, Docker и игровые исходники не меняются.
