# M817a · Asset audit identity / Real Estate FBX diagnostics

## Причина

Дампы 10–13 декабря 2026: `game1.db/texture_atlas_legacy_publications/1`, Image ID `130407188742566`, неизменная исходная запись. До M803d alias `christmas_tree → christmas_tree_01` с timestamp позволял импортировать исторический ключ `christmas_tree`; после удаления alias MySQL получает иной ключ для той же операции. Аудит fail-closed блокирует публикацию/удаление независимо от домена.

## Контракт

- `location_publication_audit_keys` — отдельная authoring-таблица; per-source-table + row ID, original/current slug и SHA-256 неизменной provenance. Не является активным alias или игровым реестром.
- Location rename/delete и явные retirement-миграции фиксируют оригинальный ключ до изменения/удаления aliases. Только rename меняет current slug. Importer проверяет provenance и current slug, не принимает подмену. Неопубликованные операции не фиксируются до появления Asset ID. MySQL operation/source IDs, данные и защита неизменны; сообщение конфликта включает таблицу/строку и оба ключа.
- `m817a_restore_location_audit_key.py` восстанавливает только проверенную по дампу запись; при несовпадении источника останавливается; создаёт SQLite backup до записи. Повтор безопасен. Ни одну регистрацию/atlas/FBX/Place не удаляет. Не возвращает retired alias.
- Real Estate: `visual_weight_error` — единый источник диагноза для inspection warning и публикационного guard. В Blender статический mesh должен иметь ноль ненулевых весов костей; сохранить `house_armature`/сокеты и корректные веса hinge на двери/ручках. Источник FBX не модифицируется, старые записи доступны для исправления.

## Установка и проверка

Остановить Control Center, применить патч, запустить `python system/control-center/migrations/m817a_restore_location_audit_key.py`, профильные тесты, `verify.py`, запустить Control Center. GET `/api/asset-replacements?limit=1` выполняет глобальный sync и проверяет реальный MySQL; без успешного запроса аудит не принят. В Real Estate повторить Replace full FBX / Publish после удаления весов со статичного меша. Удалять регистрацию только явно через Keep used assets, если требуется; cloud assets / shared atlases должны сохраниться. Сокеты и Respawn не изменены.

## Результат

Offline: восстановление на копии последнего дампа + сверка 504 событий с прежними снимками, реальный API удаления с SQLite и строгим имитатором MySQL, idempotence, provenance, reuse slug, статический меш/rig carrier. Live MySQL, Blender с новым FBX, Open Cloud, Studio Play и Runtime: NOT_RUN. Патч не заявляет нативную приёмку. Старые тесты M199 и M371/372 имеют исходные ошибки, воспроизводимые на M817.
