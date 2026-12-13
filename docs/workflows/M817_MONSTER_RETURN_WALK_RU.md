# M817 · Monster Return Walk

## Контракт

- Home Leash / Death Chase отвечают за разрешение преследования и условия выхода из боя. Не выбирают скорость Wander или Return. Радиусы, целевая политика, aggro, таймеры, AI scheduling неизменны.
- Chase / active attack pursuit используют Run. Return из любой точки использует Walk через общую CharacterMovementConfig (0.5 текущего RunSpeed с бонусами; существующие множители навигационного recovery остаются). Wander использует MonsterLocomotionMode независимо от положения.
- Retry/BlockedWait — неподвижный combat idle; существующий StuckTimeout → HomeRecall остаётся исключением для недоступного маршрута. При повторном нападении штатная политика разрешает Chase/Attack.
- MonsterNavigationDispatch передаёт одинаковую базовую Walk speed обеим существующим реализациям навигации. MonsterCombatPresentation владеет Walk/Run/attack/idle tracks, включая поздний rig binding. Walk использует опубликованный walk, если он имеется; при отсутствии — существующий run track с половинной скоростью. При одинаковом ID второй трек не создаётся. Stop/attack/death/release прекращают Walk; binding уничтожает все принадлежащие ему tracks. MonsterSoundController уже принимает walk/run и выбирает звук по активному track.
- Wander отменяется по generation; deferred combat signal не перезаписывает Humanoid.MoveTo, WalkSpeed или AutoRotate, принадлежащие AI. No new remotes, frame loops, raycasts, DB fields, or profile schema changes. Один дополнительный Walk track только для активного rig с отдельным опубликованным Walk.

## Проверки

`python -m unittest discover -s system/verify -p 'test_m817*.py' -v`: реальный Wander, функции расчёта скоростей, перехода Return и презентации с подменой Roblox API; разные положения (до 1000 studs), повторное aggro, атака, возврат, ожидание recovery, exceptional recall, отмена/освобождение track, оба порядка delivery. Два теста PASS в Linux / texlua. Широкая выборка 71 тест: 56 PASS, 15 ранее существовавших FAIL/ERROR воспроизведены на M816 (M91/M102/M103/M104/M105/M396/M557/M615/M617/M629). Обновлены только source assertions, относящиеся к изменённому контракту. Native Studio и Published Runtime NOT_RUN.

## Нативная приёмка (открыта)

1. Обычный монстр: инициировать Chase, покинуть Home Leash, проверить Walk от любой точки до спавна, включая crossing границы. Проверить скорость и анимацию, шаги. Параметры `MonsterAIState`, `MonsterAnimationState`, `Humanoid.WalkSpeed` наблюдать в Studio.
2. Нанести урон на Return из разрешённой зоны: штатный Run/Attack, без одновременного Walk. Повторить с потерей цели и отменой Wander, проверить отсутствие остановки старым маршрутом.
3. Проверить препятствия/recovery и особый StuckTimeout; Legacy / Experimental, поздняя загрузка rig и смерть во время Return. Проверить authored Run/Wander за Home Leash, Death Chase без изменения политики.
4. Runtime Draft / Published DEV с двумя клиентами; визуальная синхронизация, звук шагов, профиль CPU. До этой проверки патч не считается полностью принятым.
