"""Shared Blender mechanism for every Roblox Model FBX publication.

Only staging scenes may call this module. Source FBX and artist scenes stay intact.
The policy matches character publication: all authored bones get >=5% coverage
on at least one vertex; at most four influences. Rest transforms never change.
"""
import bpy
from math import isfinite
from pathlib import Path
from bone_weight_survival import (
    MAX_INFLUENCES, SURVIVAL_WEIGHT, plan_publication_weights,
    normalize_positive_weights, STATIC_ROOT, stationary_vertex_indices, has_rigid_hinge,
)

POSITIVE_EPSILON = 1e-8
ROBLOX_MAX_INFLUENCES = MAX_INFLUENCES

def clean_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for collection in (bpy.data.armatures, bpy.data.meshes, bpy.data.materials):
        for item in list(collection):
            collection.remove(item)


def linked_meshes(armature):
    result = []
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH":
            continue
        linked = obj.parent == armature
        if not linked:
            linked = any(
                mod.type == "ARMATURE" and getattr(mod, "object", None) == armature
                for mod in obj.modifiers
            )
        if linked:
            result.append(obj)
    return sorted(result, key=lambda obj: obj.name.casefold())


def rest_snapshot(armature):
    snapshot = {}
    for bone in armature.data.bones:
        snapshot[bone.name] = {
            "parent": bone.parent.name if bone.parent else "",
            "head": tuple(float(v) for v in bone.head_local),
            "tail": tuple(float(v) for v in bone.tail_local),
            "matrix": tuple(float(v) for row in bone.matrix_local for v in row),
        }
    return snapshot


def assert_rest_unchanged(armature, before):
    after = rest_snapshot(armature)
    if before.keys() != after.keys():
        raise RuntimeError("publication preparation changed the bone set")
    for name, old in before.items():
        new = after[name]
        if old["parent"] != new["parent"]:
            raise RuntimeError(f"publication preparation changed parent of bone {name!r}")
        for field in ("head", "tail", "matrix"):
            if any(abs(a - b) > 1e-10 for a, b in zip(old[field], new[field])):
                raise RuntimeError(
                    f"publication preparation changed rest transform of bone {name!r} ({field})"
                )


def active_bone_weights(mesh_obj, vertex, index_to_name):
    result = {}
    for membership in vertex.groups:
        bone_name = index_to_name.get(membership.group)
        if bone_name is None:
            continue
        weight = float(membership.weight)
        if weight > POSITIVE_EPSILON:
            result[bone_name] = weight
    return result



def normalize_existing_component_skin(armature, mesh):
    """Validate an authored Character skin and normalize only its existing weights.

    This is called in the isolated Blender FBX-import process, BEFORE Inspect
    hashes the part and BEFORE extracting its staged publication FBX. The
    artist's .blend and the selected source FBX are never edited. No nearest
    bone selection, added bone influences or four-weight pruning is allowed:
    those are not safe assumptions for facial animation.

    Changes are planned first, so a mesh with any invalid vertex is rejected
    without partially normalizing its other vertices.
    """
    bone_names = {bone.name for bone in armature.data.bones}
    groups = {group.index: group.name for group in mesh.vertex_groups
              if group.name in bone_names}
    changes = []
    used_bones = set()
    for vertex in mesh.data.vertices:
        weights = {}
        for assignment in vertex.groups:
            name = groups.get(assignment.group)
            if name is None:
                continue  # Non-bone vertex groups remain untouched.
            weight = float(assignment.weight)
            if not isfinite(weight) or weight < 0:
                raise ValueError(f'{mesh.name}: vertex {vertex.index} has invalid bone weight for {name}')
            if weight > POSITIVE_EPSILON:
                weights[name] = weight
        if not weights:
            raise ValueError(f'{mesh.name}: vertex {vertex.index} has no weights to bones of '
                             f'{armature.name}; assign deform weights in Blender')
        if len(weights) > MAX_INFLUENCES:
            raise ValueError(f'{mesh.name}: vertex {vertex.index} has {len(weights)} bone influences '
                             '(Roblox supports at most 4; adjust the skinning in Blender)')
        total = sum(weights.values())
        if not isfinite(total) or total <= 0:
            raise ValueError(f'{mesh.name}: vertex {vertex.index} has invalid bone weight sum')
        if abs(total - 1.0) > 1e-4:
            changes.append((vertex.index, normalize_positive_weights(weights)))
        used_bones.update(weights)

    # Only relative proportions change; no bind transforms, membership or
    # extra (non-bone) vertex group weights are altered.
    for index, weights in changes:
        for name, weight in weights.items():
            mesh.vertex_groups.get(name).add([index], weight, 'REPLACE')
    return {'used_bones': sorted(used_bones), 'normalized_vertices': len(changes)}


def _fixed_root(armature):
    """One independent rest bone, created only in the new authoring revision."""
    existing = armature.data.bones.get(STATIC_ROOT)
    if existing is not None:
        if existing.parent or any(b.parent == existing for b in armature.data.bones):
            raise ValueError(f'{STATIC_ROOT} must be an independent root without children')
        return
    before = rest_snapshot(armature)
    # Reuse an existing carrier triangle position: the fixed root must not
    # enlarge the technical mesh bounds or shift the imported model pivot.
    head = before[min(before)]['head']
    bpy.ops.object.select_all(action='DESELECT')
    armature.select_set(True)
    bpy.context.view_layer.objects.active = armature
    bpy.ops.object.mode_set(mode='EDIT')
    try:
        bone = armature.data.edit_bones.new(STATIC_ROOT)
        bone.head = head
        bone.tail = (head[0], head[1] + 0.01, head[2])
        bone.use_deform = True
    finally:
        bpy.ops.object.mode_set(mode='OBJECT')
    after = rest_snapshot(armature)
    if after.pop(STATIC_ROOT, None) is None or after.keys() != before.keys():
        raise ValueError('stationary root creation changed the authored rig')
    for name, old in before.items():
        new = after[name]
        if old['parent'] != new['parent'] or any(
                abs(a - b) > 1e-6 for field in ('head', 'tail', 'matrix')
                for a, b in zip(old[field], new[field])):
            raise ValueError(f'stationary root creation changed authored bone {name}')


def _detach_static_visual(mesh, armature):
    """A wholly stationary mesh does not need a skeleton at all."""
    world = mesh.matrix_world.copy()
    for mod in list(mesh.modifiers):
        if mod.type == 'ARMATURE' and mod.object == armature:
            mesh.modifiers.remove(mod)
    if mesh.parent == armature:
        mesh.parent = None
    mesh.matrix_world = world


def assert_stationary_skin(armature, meshes):
    """The technical fixed bone cannot move or blend with moving bones."""
    fixed = armature.data.bones.get(STATIC_ROOT)
    if fixed is None:
        return
    if fixed.parent or any(b.parent == fixed for b in armature.data.bones):
        raise ValueError(f'{STATIC_ROOT} must be an independent root without children')
    names = {b.name for b in armature.data.bones}
    for mesh in meshes:
        groups = {g.index: g.name for g in mesh.vertex_groups if g.name in names}
        for vertex in mesh.data.vertices:
            weights = {groups[g.group]: float(g.weight) for g in vertex.groups
                       if g.group in groups and g.weight != 0}
            if STATIC_ROOT in weights and (len(weights) != 1 or abs(weights[STATIC_ROOT] - 1) > 1e-4):
                raise ValueError(f'{mesh.name}: vertex {vertex.index} blends fixed and moving bones')


def prepare_hinged_location_skin(armature, meshes, *, has_carrier=False):
    """Preserve authored motion; never run nearest-bone or anchor injection.

    Call before building rig_carrier so it covers the optional fixed root too.
    A whole unweighted visual remains static. A mixed visual keeps its original
    mesh/UV and uses one stationary root for its zero-weight vertices.
    """
    names = {b.name for b in armature.data.bones}
    static_meshes, mixed = [], []
    for mesh in meshes:
        if mesh.name.casefold() == 'rig_carrier':
            continue
        if mesh.parent == armature and mesh.parent_type == 'BONE':
            raise ValueError(f'{mesh.name}: rigid hinged visual must use explicit skin weights, not bone parenting')
        if STATIC_ROOT not in names and mesh.vertex_groups.get(STATIC_ROOT) is not None:
            raise ValueError(f'{mesh.name}: {STATIC_ROOT} vertex group name is reserved for the fixed root')
        zero = stationary_vertex_indices(mesh, names)
        if zero and len(zero) == len(mesh.data.vertices):
            static_meshes.append(mesh)
        elif zero:
            mixed.append((mesh, zero))
    if mixed and STATIC_ROOT not in names and has_carrier:
        raise ValueError('mixed hinge skin needs a new authored rig_carrier; use the original FBX without rig_carrier')
    if mixed:
        _fixed_root(armature)
    for mesh in static_meshes:
        _detach_static_visual(mesh, armature)
    for mesh, indices in mixed:
        group = mesh.vertex_groups.get(STATIC_ROOT)
        if group is None:
            group = mesh.vertex_groups.new(name=STATIC_ROOT)
        group.add(indices, 1.0, 'REPLACE')
    normalized = 0
    for mesh in meshes:
        if mesh.name.casefold() == 'rig_carrier' or mesh in static_meshes:
            continue
        normalized += normalize_existing_component_skin(armature, mesh)['normalized_vertices']
    for bone in armature.data.bones:
        bone.use_deform = True
    assert_stationary_skin(armature, [m for m in meshes if m not in static_meshes])
    return {'unweightedVertexPolicy': 'rigid-stationary-root-v1',
            'stationaryVertices': sum(len(indices) for _, indices in mixed),
            'staticMeshes': sorted(m.name for m in static_meshes),
            'normalizedVertices': normalized, 'patchedBoneCount': 0,
            'staticRoot': STATIC_ROOT if mixed or STATIC_ROOT in names else None}


def count_over_limit(armature, meshes):
    bone_names = {bone.name for bone in armature.data.bones}
    total = 0
    for mesh_obj in meshes:
        index_to_name = {
            group.index: group.name
            for group in mesh_obj.vertex_groups
            if group.name in bone_names
        }
        for vertex in mesh_obj.data.vertices:
            weights = active_bone_weights(mesh_obj, vertex, index_to_name)
            if len(weights) > ROBLOX_MAX_INFLUENCES:
                total += 1
    return total


def prepare_publication_weights(armature, meshes, *, bone_subset=None, only_weighted=False):
    bones = [b for b in armature.data.bones if bone_subset is None or b.name in bone_subset]
    names = {bone.name for bone in bones}
    heads = {
        bone.name: tuple(armature.matrix_world @ bone.head_local)
        for bone in bones
    }
    vertices = []
    for mesh in meshes:
        group_names = {
            group.index: group.name for group in mesh.vertex_groups
            if group.name in names
        }
        for vertex in mesh.data.vertices:
            weights = active_bone_weights(mesh, vertex, group_names)
            if only_weighted and not weights:
                continue
            vertices.append({
                'mesh': mesh.name,
                'index': vertex.index,
                'object': mesh,
                'position': tuple(mesh.matrix_world @ vertex.co),
                'original': weights,
                'weights': dict(weights),
            })

    report = plan_publication_weights(heads, vertices)
    for bone in bones:
        bone.use_deform = True
    for vertex in vertices:
        old = vertex['original']
        new = vertex['weights']
        if old == new:
            continue
        mesh = vertex['object']
        index = vertex['index']
        # Remove dropped influences, including the fifth/seventh FBX weight.
        # Never touch non-armature vertex groups.
        for name in old.keys() - new.keys():
            group = mesh.vertex_groups.get(name)
            if group:
                group.remove([index])
        for name, weight in new.items():
            group = mesh.vertex_groups.get(name)
            if group is None:
                group = mesh.vertex_groups.new(name=name)
            if not old.get(name) or abs(old[name] - weight) > 1e-7:
                group.add([index], weight, 'REPLACE')
    if count_over_limit(armature, meshes) != 0:
        raise RuntimeError('publication skin still exceeds four influences per vertex')
    return report


def prepare_house_hinge_skin(armature, mesh, hinges):
    """Use the chest's fixed root, then guarantee helper coverage only within
    its own moving hinge class. Never mix independent shutter/fixed vertices."""
    before = rest_snapshot(armature)
    report = prepare_hinged_location_skin(armature, [mesh])
    # The door's padlock child markers share exactly the door transform.
    # The common coverage planner can safely normalize/inject within that
    # class only. Every other authored hinge remains its own rigid class.
    for hinge in sorted(hinges):
        chain = {hinge}
        while True:
            expanded = chain | {b.name for b in armature.data.bones
                                if b.parent and b.parent.name in chain}
            if expanded == chain:
                break
            chain = expanded
        if len(chain) > 1:
            prepare_publication_weights(armature, [mesh], bone_subset=chain, only_weighted=True)
    assert_skin_complete(armature, [mesh])
    after = rest_snapshot(armature)
    after.pop(STATIC_ROOT, None)
    if after.keys() != before.keys():
        raise ValueError('house hinge publication changed authored bone set')
    for name, old in before.items():
        new = after[name]
        if old['parent'] != new['parent'] or any(abs(a-b)>1e-8 for field in ('head','tail','matrix') for a,b in zip(old[field],new[field])):
            raise ValueError(f'house hinge publication changed rest bone {name}')
    return report


def prepare_rig(armature, meshes):
    before = rest_snapshot(armature)
    if not meshes:
        raise ValueError(f"Armature {armature.name} has no linked mesh")
    report = prepare_publication_weights(armature, meshes)
    assert_skin_complete(armature, meshes)
    assert_rest_unchanged(armature, before)
    return report


def assert_skin_complete(armature, meshes):
    """Validate actual Blender vertex groups, also after a staged FBX reimport.

    Meshes without an armature are static and must not call this validator.
    No repairs happen here: an incomplete export is rejected before upload.
    """
    names = {bone.name for bone in armature.data.bones}
    if not names:
        return
    influenced = set()
    for mesh in meshes:
        groups = {g.index: g.name for g in mesh.vertex_groups if g.name in names}
        for vertex in mesh.data.vertices:
            weights = [(groups[g.group], float(g.weight)) for g in vertex.groups
                       if g.group in groups and g.weight != 0]
            if (not weights or len(weights) > MAX_INFLUENCES
                    or any(not isfinite(w) or w <= 0 for _, w in weights)
                    or abs(sum(w for _, w in weights) - 1.0) > 0.0001):
                raise ValueError(f'{mesh.name}: invalid publication skin at vertex {vertex.index}; '
                                 'expected 1-4 positive normalized bone influences')
            influenced.update(name for name, _ in weights)
    missing = sorted(names - influenced)
    if missing:
        raise ValueError('publication lost bone influences: ' + ', '.join(missing))
    if STATIC_ROOT in names and has_rigid_hinge(names):
        assert_stationary_skin(armature, meshes)


def export_model(output, objects, *, embed_textures=False, no_textures=False):
    """One export contract for characters, estates and other model assets."""
    if no_textures and embed_textures:
        raise ValueError("geometry-only publication cannot embed textures")
    output = Path(output)
    for rig in objects:
        if rig.type == 'ARMATURE' and len(rig.data.bones):
            assert_skin_complete(rig, [mesh for mesh in linked_meshes(rig) if mesh in objects])
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    output.parent.mkdir(parents=True, exist_ok=True)
    result = bpy.ops.export_scene.fbx(
        filepath=str(output), use_selection=True, object_types={"ARMATURE", "MESH"},
        bake_anim=False, add_leaf_bones=False, use_armature_deform_only=False,
        axis_forward="-Z", axis_up="Y", global_scale=1.0,
        apply_unit_scale=True, apply_scale_options="FBX_SCALE_UNITS",
        use_space_transform=True, bake_space_transform=False,
        path_mode="STRIP" if no_textures else ("COPY" if embed_textures else "AUTO"),
        embed_textures=embed_textures,
    )
    if result != {'FINISHED'} or not output.is_file() or output.stat().st_size <= 0:
        raise RuntimeError("publication FBX was not written")
