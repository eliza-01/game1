# M800a · Замена неопубликованного WAV

> Исторический контракт. M800b расширяет его на опубликованные звуки: [M800B_PUBLISHED_SOUND_REPLACE_RU.md](M800B_PUBLISHED_SOUND_REPLACE_RU.md).

Sounds → Library: выбрать WAV с существующим каноническим именем (включая variant). Совпадение имени подставляет owner/name/event/variant, включая Unique; ручная смена owner остаётся явной. Кнопка Replace WAV… и подтверждение заменяют содержимое существующей записи; Cancel не отправляет POST. Для другого файла/варианта Register работает как раньше. Если исходное имя неканоническое и без номера варианта, нужно указать существующие name/event/variant вручную: исходный basename не хранился в M747.

Контракт: существующий POST `/api/sounds/register` принимает опциональный `replace: {id, sha}` (ожидаемые ID/SHA строки). Сервер валидирует WAV прежним нормализатором, сверяет logical variant и ожидаемую ревизию, не разрешает заменять источник, по которому есть любая публикационная запись (включая pending/uncertain/failed или другого creator, даже при текущем registered). Публикация читает SHA под тем же publication lock, что и замена. Старый blob не мутируется и остаётся доступен другим alias; новый content-addressed WAV может дедуплицироваться с уже существующим контентом. Меняется только sha у sound_variants, без смены ID/filename/owner/name/event/variant/profile/events. Прежний экспорт проверяет approval. Нового API route, схемы, runtime loop, Studio plugin нет.

Проверки: `python -m unittest discover -s system/verify -p 'test_m800a*.py' -v`, browser regression в `test_m795_sound_sections.py` (Chromium + Playwright при наличии). Реальная cloud publication не вызывается, Studio и DEV не изменялись.
