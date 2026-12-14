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
RETIRED_DOOR_HANDLES = frozenset({'door_01_handle_inside_socket', 'door_01_handle_outside_socket'})
DOOR_CHILD_SOCKETS = frozenset({
    'door_01_padlock_01_inside_socket', 'door_01_padlock_01_outside_socket',
})


def legacy_plant_name(name: str) -> str | None:
    match = re.fullmatch(r'houseplant_(\d+)', name)
    if match and 1 <= int(match.group(1)) <= 15:
        return f'houseplant_{int(match.group(1)):02d}_socket'
    return None


def bone_role(part: str, name: str) -> str:
    if name == DOOR_HINGE:
        return 'hinge'
    if name.endswith('_socket') or legacy_plant_name(name):
        return 'socket'
    return 'bone'


def visual_weight_error(mesh: dict) -> str | None:
    """Shared authoring/publication diagnosis; static sockets never deform meshes."""
    influences = set(mesh.get('influencedBones') or [])
    if influences and influences != {DOOR_HINGE}:
        return (f"{mesh['name']}: static mesh has bone weights; only {DOOR_HINGE} "
                "is allowed on moving door/handles. Weighted bones: "
                + ', '.join(sorted(influences))
                + '. Remove weights to non-hinge bones in Blender; keep the armature and sockets.')
    return None


def feature_warnings(analysis: dict) -> list[dict]:
    """Report provable inconsistencies, not absence of optional features."""
    result = []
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
