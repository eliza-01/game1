# M721 · Приоритетная загрузка и косметическая репликация

База M720. CODE_COMPLETE (локальные тесты); Studio/DEV NOT_RUN.

## Загрузка
В M605 весь MNPC-каталог прогревался при старте и вход в мир ждал его завершения в пределах общего дедлайна. Теперь существующий `MnpcLodController:_observe` формирует demand по уникальному ключу monster:/npc: и ближайшей дистанции для desired FULL (включая ожидание сборки и pinned). Для отключённого профиля LOD необязательный прогрев ограничен FULL-радиусом либо pin. LOD1 и UNLOADED не требуют прогрева. `WorldAnimationPreloader.Update` выбирает ближайшие профили, внутри профиля idle/walk/run/combat_idle/attack (включая verified Lower)/death прежде остальных. Один worker, пакет не более 4, успешные URI уникальны за сессию, ошибки повторяются не раньше 15 секунд и только при сохранённом demand. Смена зоны или исчезновение root отменяет ещё не отправленные запросы. Уже начатый PreloadAsync нельзя прервать; следующий пакет читает актуальный demand. Это не гарантия выгрузки из engine cache. Свои mesh/animation readiness, preview и optional CharacterCreation component warm, world mesh LOD loader и native on-demand остаются. Вход не ждёт дальних MNPC.

## Сеть
`VisualAimReplicationPolicy`: cosmetic-only пороги 0.15 stud / 0.35°, minimum interval 0.12 s; keepalive 0.5 s для восстановления после потери unreliable packet. Первый пакет каждой новой атаки сразу; локальный pose остаётся покадровым, серверная валидация прежняя. `AttackPresentationState` сравнивает с последней опубликованной позой, не пишет тот же атрибут повторно. Никаких изменений серверной melee/bow aim, release/hit, movement, damage или native animation replication.

## Проверка
Lua doubles: nearest, cancellation during yield, bounded batch, dedup, retries, stationary/change/keepalive/new-attack policy. Native: первый бой после входа и перемещения в новую область (idle, attack, death), наблюдатель при неподвижном и меняющемся прицеле. Сравнить cold/warm RAM, время входа и сетевые счётчики отдельно; количественного результата пока нет.

## Отложено
Автоматического объединения Light нет: вручную использовать SurfaceLight на статичном Part с действующим Fire Tuner/LOD. Shadows и анимации LOD1 отложены по решению владельца.
