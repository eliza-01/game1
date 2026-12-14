"""Explicit Blender authoring migration; does not save/export/publish any file.

Run against an open house .blend in Object Mode via runpy.run_path(...).
The raw published asset manifests must continue to describe the actual IDs.
"""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'control-center'))
from real_estate.rig_features import legacy_plant_name


def migrate_rig(rig, meshes):
    bones = list(rig.data.bones)
    plan = [(bone, bone.name, legacy_plant_name(bone.name)) for bone in bones]
    result_names = [target or old for _, old, target in plan]
    if len(set(result_names)) != len(result_names):
        raise ValueError('Duplicate houseplant target name; resolve before migration')
    plan = [(bone, old, target) for bone, old, target in plan if target]
    old_names = {old for _, old, _ in plan}
    for mesh in meshes:
        indices = {g.index for g in mesh.vertex_groups if g.name in old_names}
        if any(group.group in indices and group.weight > 0
               for vertex in mesh.data.vertices for group in vertex.groups):
            raise ValueError(f'{mesh.name}: plant socket has visible skin weights; remove weights first')
    applied = []
    try:
        for bone, old, target in plan:
            bone.name = target
            applied.append((bone, old))
            if bone.name != target:
                raise ValueError(f'Blender rejected canonical name {target}')
    except BaseException:
        for bone, old in reversed(applied):
            bone.name = old
        raise
    return len(plan)


def main():
    import bpy
    if bpy.context.mode != 'OBJECT':
        raise ValueError('Switch Blender to Object Mode first')
    objects = list(bpy.context.scene.objects)
    rigs = [obj for obj in objects if obj.type == 'ARMATURE' and obj.name.casefold() == 'house_armature']
    if len(rigs) != 1:
        raise ValueError('Expected exactly one house_armature in the current scene')
    rig = rigs[0]
    meshes = [obj for obj in objects if obj.type == 'MESH' and
              (obj.parent == rig or any(m.type == 'ARMATURE' and m.object == rig for m in obj.modifiers))]
    count = migrate_rig(rig, meshes)
    print(f'House plant sockets migrated: {count}. Review, then save/export manually.')


if __name__ == '__main__':
    main()
