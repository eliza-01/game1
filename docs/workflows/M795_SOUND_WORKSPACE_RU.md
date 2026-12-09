# M795 · Sound workspace & Zones

## Scope

Реорганизация Control Center поверх M794; не изменение звукового Runtime. Ресурсы, публикации и привязки — три разных понятия. M747–M751 остаются источником реализации.

- Sounds → Library: общий каталог Common/Unique, All owners по умолчанию. Фильтр Owner списка не влияет на Owner регистрации; регистрация Common по умолчанию. Назначение владельца Unique, канонические имена, варианты, события, SHA256, Audio ID, WAV preview, Reassign, настройки и явная публикация используют прежний API и SQLite. Publish pending относится к текущим фильтрам (включая All owners) и дедуплицируется по SHA. Нет автоматического Create.
- Animations → Monsters: прежний Sound Timeline, тот же набор клипов и меток, тот же Studio editor. Gameplay → Monsters: прежние независимые игровые события. Владелец привязок общий для этих двух представлений, независим от регистрации. При смене монстра несохранённые привязки требуют подтверждения. При переходе между Library/Animations/Gameplay черновики привязок не удаляются; Studio preview polling и WAV preview останавливаются. Смена владельца ресурса запрещена, пока есть несохранённые привязки; сохранённые зависимости проверяет прежний backend.
- Environment → Events/Zones/Assets/Materials, Animations → Characters/NPCs, Gameplay other events, Interface и Mixer пока недоступны (явно помечены). Не создаём пустые записи/фиктивные настройки.
- Locations → Zones: переименованы раздел навигации, заголовок, редактор и видимые подписи. Внутренние `locations`, `locationId`, `/api/locations`, `assets/manifests/locations.json`, `LocationRegistry.luau`, `Game1Authoring/Locations`, bridge, сохранённый порядок навигации и маркеры остаются теми же контрактами. Это не второй реестр и не Monster Spawn Zones. Location Assets не переименовываем.

Никакой миграции данных, перепубликации, изменения Runtime/Place или нового плагина. Лимит WAV 60 s / 20 MiB и mono PCM16 сохраняется до отдельной поддержки музыки/ambience.

## Следующие этапы (KBN-0045)

- M796: единый playback engine / mixer с отдельными бюджетами one-shot и loop/music; переиспользовать spatial pool, не создавать отдельные schedulers по источникам.
- M797: Events / Zones; существующий реестр полигонов (XZ), единый resolver текущей зоны, приоритет перекрытия и crossfade. Подписка на существующее состояние среды; не дублировать погоду/время. Для длинного/stereo audio отдельно согласовать формат и ограничения импорта.
- M798: Assets / Materials; привязка к стабильным slug и механическим событиям, существующий soundFamily, не инстанс Sound на каждое размещение.
- M799: Animations Characters / NPCs, совместимость с действующими timeline/rig contracts.
- M800: оставшиеся Gameplay / Interface. Все номера предварительные.

## Проверки

`python -m unittest discover -s system/verify -p 'test_m795*.py' -v` (Chromium + Playwright при наличии; API направлен в реальные временные SoundCatalog/SoundTimelines/LocationStore; Studio bridge имитирован). Регрессии `test_m74[789]*sound*.py`, `test_m75[01]*sound*.py`, `verify.py`.

Native/Windows приёмка открыта: Library — все старые ресурсы, фильтр, Preview, регистрация и явная публикация; Animations — выбрать монстра, изменить метку, перейти в Library и вернуться, сохранить, Open Studio preview; Gameplay — сохранить действительное событие, убедиться в неизменности меток; Zones — открыть имеющуюся территорию, Select in Studio, Validate, при необходимости Draw/Save новой. Studio Play и DEV — прежние шаги/атака/death/hit, без изменения громкости и дистанции. Не считать браузерный WAV тест подтверждением прав Roblox Audio.
