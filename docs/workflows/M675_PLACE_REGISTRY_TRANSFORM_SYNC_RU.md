# M675 · Place Registry Transform Sync

## Причина и границы

В M674 Collision Blueprint уже строится от реального visual anchor, а Repair исправляет только metadata. У `stone_ladder_02` Blueprint r2 содержит Wedge с неидеально ортогональной относительно visual anchor ориентацией (около 0.000859 rad); при неравномерном Size возможен отказ strict shear. Ветка точного Wedge/Cylinder также передавала локальные базисные векторы в мировой CFrame. Конкретный нативный отказ пользователя не записан, поэтому причина проверяется новым Scan, не объявляется подтверждённой.

## Контракт

- Scan остаётся read-only. Для current canonical Location, v2 Blueprint, одного MeshPart и неактуальной коллизии: проверка anchor ID, ratios, pivot, структуры; предложение Transform Sync при отличающихся Size ratios / pivot. Один MeshPart — источник истины. Неоднозначность, duplicate ID, старый rig и внешнее владение не дают разрешения на Transform Sync. Сложные иерархии с дополнительными Parts, Bones, Attachments и сокетами не деформируются. Обычный Sync without pivot доступен как отдельное явное действие.
- `StudioPlaceRegistryTransform` владеет только pivot metadata. Целевой pivot: currentMesh.CFrame * translation(scaleXYZ * inverse(capturedAnchor).Position) * inverse(capturedAnchor).Rotation. Не использовать Model:ScaleTo / PivotTo, не менять Size/CFrame MeshPart, `GetScale()` и PrimaryPart. При наличии primary visual обновляется PivotOffset; иначе WorldPivot. При обычном Sync pivot не изменяется.
- `StudioLocationCollisionTransform` остаётся единственным affine mapping для Collision.Current/Prepare/ValidateGeometry. При точной ортогональности локальные оси преобразуются в world space. Для почти ортогонального Wedge/CornerWedge (abs dot ≤ 0.01) разрешена нормализация только при доказанной верхней границе смещения всех точек ≤ 0.02 studs. Больше — существующая процедура Instance Manager с явным preview/approval; без автоматической замены Wedge на Block. Ошибка показывается в Scan до мутации.
- `transform-sync` — отдельная операция UI → coordinator → bridge → Studio Commands → существующий Sync transaction. Повторно проверяются текущий scan token, identity, размеры, CFrame, pivot, иерархия и collision state. Коллизия стадируется до записи. В результате проверяются исходный Size/CFrame, pivot и Collision.Current. Undo — существующая Studio ChangeHistoryService + journal; rollback восстанавливает предыдущую мировую позу pivot, старые managed Parts и audit. Не записываются глобальные asset manifests/blueprints.
- Runtime compiler уже принимает реальный visual Size/CFrame и Model pivot из Scan. После правок нужен новый Scan и, для compiled Runtime, новый build из сохранённого Place; форматы Runtime и механики не изменены.

## Приёмка

1. Studio Edit: растянуть один visual MeshPart по одной оси, сдвинуть или повернуть при необходимости, удалить только generated collision.
2. Scan Place → Transform Sync → подтверждение. Если предложен Repair identity, сначала Repair и повторный Scan.
3. Сравнить визуал до/после, проверить collision и model pivot. Повторный Scan должен показать актуальную collision без Transform Sync. Проверить Undo на тестовом экземпляре.
4. Если Scan сообщает excessive shear, использовать существующий Instance Manager preview; автоматически произвольный shear не принимается.

Проверки в изолированной среде: численная модель Wedge r2, Python/API/journal/Chromium, профильные regression suites, Luau ambiguity preflight, verify.py. Нативный Studio Edit/Play и compiled Runtime не выполнялись.
