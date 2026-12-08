import bpy

skeleton = bpy.context.object.data.retarget_retarget

# pet_wolf_a_m00 quadruped source map for Direct Retarget.
skeleton.spine.hips = 'Bip01 Pelvis'
skeleton.spine.spine = 'Bip01 Spine'
skeleton.spine.spine1 = 'Bip01 Spine1'
skeleton.spine.spine2 = 'bip01 spine2'
skeleton.spine.neck = 'Bip01 Neck'
skeleton.spine.neck1 = 'Bip01 Neck1'
skeleton.spine.head = 'Bip01 head'
skeleton.face.jaw = 'Bip01 Ponytail1'

skeleton.tail.base = 'Bip01 Tail'
skeleton.tail.mid1 = 'Bip01 Tail1'
skeleton.tail.mid2 = 'Bip01 Tail2'
skeleton.tail.tip = 'Bip01 Tail3'

skeleton.front_left.shoulder = 'Bip01 L Clavicle'
skeleton.front_left.upper = 'Bip01 L UpperArm'
skeleton.front_left.lower = 'Bip01 L Forearm'
skeleton.front_left.foot = 'Bip01 L Hand'
skeleton.front_left.toe = 'Bip01 L Finger01'

skeleton.front_right.shoulder = 'Bip01 R Clavicle'
skeleton.front_right.upper = 'Bip01 R UpperArm'
skeleton.front_right.lower = 'Bip01 R Forearm'
skeleton.front_right.foot = 'Bip01 R Hand'
skeleton.front_right.toe = 'Bip01 R Finger01'

skeleton.rear_left.upper = 'Bip01 L Thigh'
skeleton.rear_left.lower = 'Bip01 L Calf'
skeleton.rear_left.foot = 'Bip01 L HorseLink'
skeleton.rear_left.toe = 'Bip01 L Toe0'

skeleton.rear_right.upper = 'Bip01 R Thigh'
skeleton.rear_right.lower = 'Bip01 R Calf'
skeleton.rear_right.foot = 'Bip01 R HorseLink'
skeleton.rear_right.toe = 'Bip01 R Toe0'
