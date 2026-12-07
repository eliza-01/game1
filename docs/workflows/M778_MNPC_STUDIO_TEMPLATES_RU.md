# M778 · Канонические шаблоны Monsters / NPC

База: диагностический архив 2026-12-07 22:05:04 после M777a. Нативная приёмка Studio: NOT_RUN.

## Контракт

`slug` — стабильный ключ записи/анимации/LOD/хитбоксов, `speciesSlug` — вид, `modelSlug` — вариант `_NN`. Физический путь шаблона: `ServerStorage.<monsters|npcs>.<speciesSlug>.model.<modelSlug>`. Один генератор `studio_template_parts` используется экспортом реестра и Studio Sync. Имена в игре и баланс не меняются. Runtime и Studio capture читают `serverStoragePath`; NPC Spawn Preview также использует реестр. Native Layer digest сохраняет прежнюю идентичность источника при чистом изменении пути, а проверка Studio по-прежнему использует реальный путь и Model ID.

## Миграция Place (однократно на каждый авторский Place)

1. Сохранить резервную копию Place. Закрыть Studio, применить патч, установить Game1Bridge, перезапустить host agent (обычный запуск Control Center пересоздаёт MonsterRegistry/NpcRegistry и manifests из существующих DB). Никаких изменений SQLite-путей/FBX/RBXM не нужно. Дождаться Rojo Sync. Открыть именно исходный авторский Place в Edit Mode.
2. В Edit Command Bar: `require(game.ServerScriptService.Game1Server.dev.MnpcTemplateMigration).Run(false)` — только план. Проверить строки `[M778]`; дубликат, неверная принадлежность, конфликт пути блокируют всё. `missing` означает, что физического шаблона нет; `stale` — что существующий Model ID отличается от текущей публикации. Не создаём пустые модели.
3. Выполнить `require(game.ServerScriptService.Game1Server.dev.MnpcTemplateMigration).Run(true)`. Перемещаются/переименовываются существующие wrapper Model (Name/Parent). Ни один потомок не пересоздаётся, свойства и связи рига не переписываются. При ошибке движения откатываются; после успешного движения удаляются только пустые legacy folders без тегов/атрибутов. Повторный запуск должен показать `move=0`. Сохранить Place.
4. Если опубликованный шаблон отсутствует/устарел, выполнить обычный Sync только для него. Остальным Sync и повторная публикация не нужны. Старый Studio Bridge не принимает новый actor model-load schema 2; новый Bridge не принимает старую actor схему и отказывается от Sync при старом шаблоне, чтобы не создать дубликат.
5. Проверить Play: все варианты появляются по прежним игровым ключам; смерть Mandragora/Gremlin/Guardian, NPC Guard 01/02, LOD, NPC spawn preview. Runtime Preflight на сохранённом XML отвергает старые пути, дубли и отсутствующие PUBLISHED шаблоны. Никакого fallback на старый путь в Runtime.

## Текущее состояние

- Monsters: `gremlin/model/gremlin_01`, `mandragora/model/mandragora_01`, `wooden_guardian/model/wooden_guardian_01`.
- NPC: `guard/model/guard_01`, `guard/model/guard_02`, `warsmith/model/warsmith_01`.
- Конфликт характеристик Guard из M777 не разрешался. RootPart, death binding, скелеты и Runtime shell не изменялись.
- На чистом дампе 22:05 уже обнаружены `full:mandragora` (нет hitbox capture) и отсутствующая authoritative timeline `monster__mandragora__attack__01`; verify.py падает на последней. Native Layer planner также уже выдаёт `expected exactly one upper-body bridge`. Эти дефекты не исправляются в M778.
