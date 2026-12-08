import bpy

skeleton = bpy.context.object.data.retarget_retarget

# poison_toad_m00 quadruped source map for Direct Retarget.
skeleton.spine.hips = 'Bip01 Pelvis'
skeleton.spine.spine = 'Bip01 Spine'
skeleton.spine.spine1 = 'Bip01 Spine1'
skeleton.spine.neck = 'Bip01 Neck'
skeleton.spine.head = 'Bip01 head'
skeleton.face.jaw = 'Bip01 Ponytail1'

skeleton.front_left.shoulder = 'Bip01 L Clavicle'
skeleton.front_left.upper = 'Bip01 L UpperArm'
skeleton.front_left.lower = 'Bip01 L Forearm'
skeleton.front_left.foot = 'Bip01 L Hand'
skeleton.front_left.toe = 'Bip01 L Finger0'

skeleton.front_right.shoulder = 'Bip01 R Clavicle'
skeleton.front_right.upper = 'Bip01 R UpperArm'
skeleton.front_right.lower = 'Bip01 R Forearm'
skeleton.front_right.foot = 'Bip01 R Hand'
skeleton.front_right.toe = 'Bip01 R Finger0'

skeleton.rear_left.upper = 'Bip01 L Thigh'
skeleton.rear_left.lower = 'Bip01 L Calf'
skeleton.rear_left.foot = 'Bip01 L Foot'
skeleton.rear_left.toe = 'Bip01 L Toe0'

skeleton.rear_right.upper = 'Bip01 R Thigh'
skeleton.rear_right.lower = 'Bip01 R Calf'
skeleton.rear_right.foot = 'Bip01 R Foot'
skeleton.rear_right.toe = 'Bip01 R Toe0'
