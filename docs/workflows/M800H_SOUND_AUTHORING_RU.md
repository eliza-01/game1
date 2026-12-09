# M800h · Sound authoring organization

База M800g, KBN-0045. UI-only. Sounds → Environment → Events: вертикальный список по категориям Weather (Wind), Time of day (Dawn, Nightfall). Rain/Thunder/Storm ещё не имеют авторитетного игрового события, фиктивные bindings не создаются. Sounds → Gameplay → Events: Water contact (enter, exit), общие для всех акторов; swim stroke остаётся в Animations Timeline. Monster gameplay bindings и Combat contacts без изменений.

Существующий `/api/sounds/environment` и `events` сохраняются без изменения схемы/ключей. Каждая вкладка отправляет полный profile для валидации revision CAS, но изменяет только свои события, остальные берёт из последней сохранённой конфигурации. Черновики других вкладок не записываются при Save и не теряются при переходе. Audio ID, WAV, ссылки, generated runtime и механика воспроизведения не меняются по смыслу. Нет миграции данных, новых таймеров, raycasts или сетевых сообщений в игре.

Materials → Roblox material categories: поиск по подстроке имени без учёта регистра, счётчик совпадений из 45, empty state. DOM фильтр только скрывает строки, не меняет draft. Enter в поиске не инициирует Save. Save сохраняет все изменения (включая скрытые), Reset восстанавливает все defaults как черновик, не только видимые строки. Текущее раскрытие и запрос сохраняются при перерисовке, Save, Reset, Reload и переходе между вкладками до перезагрузки страницы браузера. Air/Water остаются неизменяемыми.

Проверки: M800h 2/2 Chromium с реальными catalog/API/store, 49/49 M795, M797 environment, M799, M800–M800h (включая новые 2). Проверены независимый Save событий, существующие bindings, отсутствие случайной публикации, case-insensitive search, сохранение невидимых изменений, отсутствие submit по Enter, reset и ручное закрытие. JS syntax, verify.py и git apply/reverse — см. итоговую проверку. Runtime code unchanged; native Studio/DEV не запускались.

M800i: раздельные native карты Terrain / Roblox Parts, общие звуковые банки; Reset действует только на выбранный источник. См. [Independent native material categories](M800I_NATIVE_MATERIAL_SOURCES_RU.md).
