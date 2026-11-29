# M653 · Character Hitbox Precompute

> Исторический этап: M667 удаляет runtime oracle и fallback. Актуальный контракт — `M667_HITBOX_RUNTIME_ONLY_RU.md`.

**M653 · Character Hitbox Precompute (KBN-0039-T02/T03): CODE_COMPLETE, native capture open.** M652 Studio log: Gremlin, Guard, Warsmith accepted; 0 MNPC source reads in startup; Character 11 reads / ~5.6 s. M653: Characters → Combat hitboxes · Character components → Capture Character hitboxes · Studio. Detached canonical CharacterAssemblyBuilder + CharacterRigService placement, shared publication loader and authenticated Edit bridge; default assembly + one choice at a time (7 assemblies in current catalog), no Cartesian product. Same oracle per MeshPart, strict MeshId/scale/used-bone/head-plane signature; unpadded head union then single padding/min-axis, original body order, conservative broad radius. Capture compares composed bounds against whole oracle before import. Atomic scoped registry replacement preserves 4 MNPC rows and other archetypes. Runtime all-or-nothing component lookup before geometry; fallback retained for unsupported/mismatched variants. Real Character captures, native hitbox parity, latency/RAM and GP coverage NOT_RUN; no changes to damage, physics, animation, LOD. См. `docs/workflows/M653_CHARACTER_HITBOX_COMPONENTS_RU.md`.

## Контракт

- Registry v2 расширен необязательным `component` только для ключей `component|`; исходные MNPC entries не переписываются патчем. Dependency list — имена всех реально использованных bone influences, head + parent включаются в signature. Сохраняются локальные body boxes, raw head min/max, vertex count и broad radius.
- Runtime использует один общий decoder/compatibility (frame tolerance 0.0002 как M652), remap recordIndex, лексикографическую сортировку исходного oracle, union raw head и один padding. Root center влияет только на консервативный broad radius; при неоднозначном совпадении fallback. Нет новых Heartbeat/remotes.
- Offline план: существующие опубликованные archetypes; по текущим human_male 3 и human_female 4 сборки. Один временный кэш Model ID на capture; каждый раз detached template и entity уничтожаются. Текущие manifest fingerprints проверяются до/после; Studio проверяет публикации и assembly fingerprint. Capture прекращается при несовпадении, отсутствии mesh permission, превышении bridge budget либо oracle parity mismatch. При повторном захвате заменяются только component rows данного archetype, не MNPC.
- Нет автоматического переиздания при publish: повторить capture после изменения геометрии. Цвета и текстуры не участвуют в runtime ключе. Необработанная геометрия, новая поза, дополнительные части и неоднозначности используют прежний расчёт (не удалять до полной native coverage).

## Приёмка

1. Установить plugin, перезапустить Studio, sync Rojo в Edit. Characters → Combat hitboxes · Character components → Capture Character hitboxes · Studio. Проверить, что оба archetype без ERROR. Дождаться синхронизации registry; начать новый Play.
2. Создать male и female, проверить несколько причёсок и совместную смену hair/eyebrows у female. Лог `[game1][hitbox-components] accepted ...` и `CombatHitboxDefinitionSource=component_asset` до geometry reads; сравнить с M652 11 source reads / 5.6 s (не полноценный бенчмарк).
3. Проверить вход/респавн, попадания по игроку и ответный урон, Headshot в GP/мультиклиенте. При `uncaptured component` или pose mismatch прислать лог; не отключать oracle. Native coverage, latency/RAM и все игровые acceptance пока NOT_RUN.
