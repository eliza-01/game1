# M746 — авторская иерархия монстров

Владелец подтвердил в Studio A/B: один published death clip `86253576244531`, два клона одного исходного рига, единственная разница — `EnsureRuntimeAnimationRoot`. A лежит, B стоит. Anchored не мешает падению A. M745 откатывается, M746 поверх M744.

- `MonsterRigBuilder.Prepare` по умолчанию не создаёт и не переподчиняет кости. Старый адаптер разрешён только для Gremlin, Model ID `87741870449847` (проверенная конфигурация M684/M685). Это ограниченная совместимость до отдельной native миграции, не автоэвристика и не настройка для новых монстров.
- Одинаковая политика в initial FULL, повторной загрузке FULL, StudioHitboxAssetCapture, StudioMnpcAssemblyCapture, StudioNativeLayerValidation. NPC, физика смерти, Animator и боевые параметры не изменены.
- FULL fingerprint изменяется для монстров с авторским ригом, старые LOD capture/LOD1 требуют актуализации. Gremlin и NPC не инвалидируются.

## После установки

1. Stop Play, обновить Studio plugin и Rojo, перезапустить Control Center, Studio.
2. LOD Manager → MNPC → Wooden Guardian → Combat hitboxes · FULL → Capture hitboxes · Studio. Старый capture содержит лишний RootBone в путях и не подходит; не ослаблять валидатор и не править registry руками. Sync Rojo. Если есть LOD1, повторить FULL capture и bake/publish по штатному workflow.
3. Play: убедиться, что Guardian спавнится, проигрывает idle/run/attack/death; смерть заканчивается лежащей позой, также при двух одновременных убийствах. Gremlin: те же клипы, NPC: контроль без изменений. Повторить после FULL unload/reacquire.
4. Native Studio/DEV patched acceptance пока NOT_RUN. Не считать исправление подтверждённым до этого теста.
