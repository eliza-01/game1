"""Pure authoring contract for Real Estate bones, sockets and rigid hinges.

This module does not infer parenting from Blender names, nor implement gameplay.
Existing legacy rigs remain loadable, even when they have no hinge marker.
"""
from __future__ import annotations

import re

HOUSE_SOCKETS = frozenset({
    'chimney_01_socket', 'elevator_01_socket',
    'elevator_02_socket', 'elevator_03_socket',
    'house_floor_01_spawn_socket', 'house_floor_02_spawn_socket',
    'house_floor_03_spawn_socket',
    'chest_01_socket',
})
DOOR_HINGE = 'door_01_hinge_socket'
STATIC_ROOT = 'rig_static'
SHUTTER_HINGE = re.compile(r'window_(?:0[1-9]|[1-9][0-9])_shutter_0[12]_socket')
RETIRED_DOOR_HANDLES = frozenset({'door_01_handle_inside_socket', 'door_01_handle_outside_socket'})
DOOR_CHILD_SOCKETS = frozenset({
    'door_01_padlock_01_inside_socket', 'door_01_padlock_01_outside_socket',
})


def legacy_plant_name(name: str) -> str | None:
    match = re.fullmatch(r'houseplant_(\d+)', name)
    if match and 1 <= int(match.group(1)) <= 15:
        return f'houseplant_{int(match.group(1)):02d}_socket'
    return None


def is_shutter_hinge(name: str) -> bool:
    return isinstance(name, str) and SHUTTER_HINGE.fullmatch(name) is not None


def shutter_hinges(mesh: dict) -> set[str]:
    return {name for name in mesh.get('influencedBones') or [] if is_shutter_hinge(name)}


def assert_shutter_revision(previous: dict, replacement: dict) -> None:
    # The full source owns the technical carrier's bone partition. A scoped
    # visual revision cannot silently change which hinges that source owns.
    if shutter_hinges(previous) != shutter_hinges(replacement):
        raise ValueError('Shutter hinge ownership changed; replace the complete house FBX (including rig_carrier).')


def inspect_rigid_skin(mesh, influences: set[str]) -> dict:
    """Blender vertex groups: distinguish fixed geometry from hinge geometry."""
    groups = {g.index: g.name for g in mesh.vertex_groups if g.name in influences}
    unweighted = blended = 0
    for vertex in mesh.data.vertices:
        count = sum(1 for g in vertex.groups if g.group in groups and g.weight > 1e-8)
        unweighted += count == 0
        blended += count > 1
    return {'unweightedVertices': unweighted, 'blendedVertices': blended}


def inspect_visual_skin(mesh, record: dict) -> None:
    """Record rigid coverage before any publication weight preparation."""
    influences = set(record.get('influencedBones') or [])
    if DOOR_HINGE in influences:
        record['doorSkin'] = inspect_rigid_skin(mesh, {DOOR_HINGE})
    if shutter_hinges(record):
        record['shutterSkin'] = inspect_rigid_skin(mesh, influences)


def bone_role(part: str, name: str) -> str:
    if name == DOOR_HINGE or is_shutter_hinge(name):
        return 'hinge'
    if name.endswith('_socket') or legacy_plant_name(name):
        return 'socket'
    return 'bone'


def visual_weight_error(mesh: dict) -> str | None:
    """Authoring: fixed vertices are allowed, blended independent hinges are not."""
    influences = set(mesh.get('influencedBones') or [])
    shutters = shutter_hinges(mesh)
    if influences and influences != {DOOR_HINGE} and influences != shutters:
        return (f"{mesh['name']}: invalid visual bone weights; only {DOOR_HINGE} "
                "or canonical window_NN_shutter_01/02_socket hinges are allowed, "
                "not both on the same mesh. Weighted bones: " + ', '.join(sorted(influences)))
    if not shutters:
        return None
    if mesh.get('name') == 'door':
        return 'door: shutter skin must be on a separate visual mesh, outside DoorAssembly'
    bones = {b['name']: b for b in mesh.get('bones', [])}
    for name in sorted(shutters):
        if name not in bones or bones[name].get('parent') or any(
                b.get('parent') == name for b in bones.values()):
            return f"{mesh['name']}: shutter hinge {name} must be an independent root bone without children"
    skin = mesh.get('shutterSkin') or {}
    if skin.get('blendedVertices', 0):
        return (f"{mesh['name']}: {skin['blendedVertices']} vertices blend independent shutter hinges; "
                "each moving vertex must belong to one hinge.")
    return None


def house_moving_meshes(house: dict) -> dict[str, set[str]]:
    return {mesh['name']: hinges for mesh in (house.get('skeleton') or {}).get('meshes', [])
            if (hinges := moving_hinges(mesh))}


def moving_hinges(mesh: dict) -> set[str]:
    return {name for name in mesh.get('influencedBones') or []
            if name == DOOR_HINGE or is_shutter_hinge(name)}


def needs_static_root(mesh: dict) -> bool:
    # Historical manifests do not prove the revised publication was staged.
    return mesh.get('hingeSkinVersion') == 2 and bool(moving_hinges(mesh)) and bool(
        (mesh.get('doorSkin') or mesh.get('shutterSkin') or {}).get('unweightedVertices', 0))


def staged_skin_error(mesh: dict, expected: dict) -> str | None:
    """Every vertex belongs to exactly one rigid motion class, including fixed."""
    if not moving_hinges(expected):
        return None
    skin = mesh.get('rigidPublicationSkin')
    if not skin or skin.get('unweightedVertices') or skin.get('blendedVertices'):
        return 'staged hinge skin has missing or cross-hinge weights'
    fixed = (expected.get('doorSkin') or expected.get('shutterSkin') or {}).get('unweightedVertices', 0)
    if expected.get('hingeSkinVersion') == 2 and bool(fixed) != bool(skin.get('stationaryVertices')):
        return 'staged hinge skin lost stationary geometry'
    return None


def inspect_publication_skin(mesh, record: dict) -> None:
    # Child padlock markers move with their door hinge. Assigning coverage to
    # one of those children must never affect a fixed or a shutter vertex.
    bones = {b['name']: b for b in record.get('bones', [])}
    classes = {}
    for name in bones:
        cursor = name
        seen = set()
        while cursor in bones and cursor not in seen:
            seen.add(cursor)
            if cursor == STATIC_ROOT or cursor == DOOR_HINGE or is_shutter_hinge(cursor):
                classes[name] = cursor
                break
            cursor = bones[cursor].get('parent') or ''
    groups = {g.index: classes[g.name] for g in mesh.vertex_groups if g.name in classes}
    unweighted = blended = stationary = 0
    for vertex in mesh.data.vertices:
        active = {groups[g.group] for g in vertex.groups if g.group in groups and g.weight > 1e-8}
        unweighted += not active
        blended += len(active) > 1
        stationary += active == {STATIC_ROOT}
    record['rigidPublicationSkin'] = {'unweightedVertices': unweighted,
        'blendedVertices': blended, 'stationaryVertices': stationary}

def shutter_ownership_errors(analysis: dict) -> list[dict]:
    owners = {}
    errors = []
    canonical = {b['name'] for b in analysis.get('houseArmatureBones') or []}
    for mesh in analysis.get('meshes', []):
        for name in sorted(shutter_hinges(mesh)):
            if name in owners:
                errors.append({'part': mesh['name'], 'code': 'duplicate_shutter_owner',
                    'message': f'{name}: already weighted by {owners[name]}; keep each shutter in one visual MeshPart'})
            owners[name] = mesh['name']
            if canonical and name not in canonical:
                errors.append({'part': mesh['name'], 'code': 'shutter_outside_house_rig',
                    'message': f'{name}: absent from the complete house_armature; replace full house FBX'})
    return errors


def feature_warnings(analysis: dict) -> list[dict]:
    """Report provable inconsistencies, not absence of optional features."""
    result = shutter_ownership_errors(analysis)
    # Report old source names once; immutable publication metadata is not
    # rewritten to claim that Roblox already contains the new bone names.
    authored = analysis.get('houseArmatureBones') or [
        b for m in analysis.get('meshes', []) for b in m.get('bones', [])]
    names = {b.get('name') for b in authored if isinstance(b, dict) and isinstance(b.get('name'), str)}
    for name in sorted(names):
        target = legacy_plant_name(name)
        if target:
            result.append({'part': 'rig_carrier', 'code': 'legacy_plant_socket',
                           'message': f'{name} → {target}; rename the source bone before the next FBX revision.'})
        elif name in RETIRED_DOOR_HANDLES:
            result.append({'part': 'door', 'code': 'retired_handle_socket',
                           'message': f'{name} is no longer an interaction socket; remove from the next source rig.'})
    for mesh in analysis.get('meshes', []):
        bones = {b.get('name'): b for b in mesh.get('bones', []) if isinstance(b, dict)}
        influences = set(mesh.get('influencedBones') or [])
        weight_error = visual_weight_error(mesh)
        if weight_error:
            result.append({'part': mesh['name'], 'code': 'invalid_visual_weights',
                           'message': weight_error})
        if DOOR_HINGE not in influences:
            # A visual part named door with the authored hinge but no weights
            # is an identifiable rigid door authoring mistake. Unweighted
            # arbitrary static parts sharing the skeleton are not doors.
            if mesh.get('name') == 'door' and DOOR_HINGE in bones:
                result.append({'part': mesh['name'], 'code': 'door_hinge_unweighted',
                               'message': f'{DOOR_HINGE} must carry the rigid door mesh weights.'})
            continue
        if DOOR_HINGE not in bones:
            # Legacy door_bone rigs and non-rigged doors still import. The UI
            # labels them as legacy, without a misleading missing_door_bone.
            continue
        if bones[DOOR_HINGE].get('parent'):
            result.append({'part': mesh['name'], 'code': 'door_hinge_not_root',
                           'message': f'{DOOR_HINGE} must be a root bone (pivot of the entire door).'})
        for child in sorted(DOOR_CHILD_SOCKETS.intersection(bones)):
            if bones[child].get('parent') != DOOR_HINGE:
                result.append({'part': mesh['name'], 'code': 'door_socket_outside_hinge',
                               'message': f'{child} must be parented to {DOOR_HINGE}.'})
        stray = sorted((influences & DOOR_CHILD_SOCKETS))
        if stray:
            result.append({'part': mesh['name'], 'code': 'door_socket_deforms_mesh',
                           'message': 'Interaction sockets must not deform the door: ' + ', '.join(stray)})
    return result
