# M799b · Local Step Sync

## Причина и контракт

В M798b холодный шаг может быть запущен через 250 ms после пересечения метки. Это конкретный механизм запаздывания, не доказательство причины каждого наблюдаемого несовпадения в Studio. Исходная нормализованная фаза Timeline и TrackCueSampler не меняются. Локальный owner считывается каждый кадр на существующем Heartbeat SoundEngine (после animation evaluation); spatial scan 4 Hz, remote/NPC/monster, pool/zone work прежние. Нет нового Heartbeat, серверного запроса или physics step. Локальный приоритет OwnStep=4 в существующих 24 one-shot slots; остальные priorities unchanged. Одновременные слои и reverse/hitch guards сохранены. M799 surface выбирает только группу, не время.

При появлении локального профиля/нового Model готовим до 16 уникальных Audio IDs из walk/run и применимых Materials (один вариант каждой группы в первую очередь). Sound instances принадлежат только существующему pool; общий cap 24+6+2=32. Варианты не загружаются заново на каждом шаге; тёплые idle voices могут быть переиспользованы другими событиями при необходимости. При локальной метке выбирается готовый вариант той же группы, если выбранный случайный вариант холодный. Если готового нет и назначенный Sound не IsLoaded — пропустить только этот контакт, оставить объект для загрузки, без pending Play. Remote policy M798b сохранена. Данные Timeline, Audio IDs, gain/distance, материалы не переписываются.

## Native QA (обязательно)

В Studio Play, Client Command Bar: `workspace:SetAttribute("Game1SoundStepTrace", true)`; пробежать 10–15 s на обычной и медленной скорости, записать `[STEP_SYNC]`. Поля clip, marker, phase, speed, len, group, audio, result. `play` означает вызов Sound:Play в момент sample (не измерение вывода звуковой карты); `cold` — не готов, `pool` — недоступный слот. При correct marker/phase и play, но слышимом несовпадении проверить точку фактического контакта в Timeline и leading silence исходного WAV/декодированного аудио; не двигать метки без проверки. Трасса только Studio, выключается `workspace:SetAttribute("Game1SoundStepTrace", nil)` или Stop Play. Проверить slow/normal и terrain/asset transitions, обратное движение, отсутствие двойного шага. Native/DEV NOT_RUN; новых изменений authoring и плагинов нет. Rojo sync before Play; для Runtime собрать и проверить сохранённый Place штатным путём.

## Проверки

35/35 M798, M798a, M796, M799, M748, M797, Studio Luau guard: реальный Lua код с Roblox doubles, SQLite/API/Chromium, без native acoustic measurement. Тесты: один scheduler, локальная frame cadence и remote 30 Hz, warm dedup/cap, выбор ready group variant, отсутствие позднего Play холодного local step, surface warm eligibility, существующие phases/voices. Verify.py PASS. Native Studio and DEV NOT_RUN.
