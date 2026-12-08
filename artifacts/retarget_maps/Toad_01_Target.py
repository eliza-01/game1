import bpy

skeleton = bpy.context.object.data.retarget_retarget

# toad_01_armature quadruped target map for Direct Retarget.
skeleton.spine.hips = 'Bip01 Pelvis'
skeleton.spine.spine = 'Bip01 Spine'
skeleton.spine.spine1 = 'Bip01 Spine1'
skeleton.spine.neck = 'Bip01 Neck'
skeleton.spine.head = 'Bip01 Head'
skeleton.face.jaw = 'Bip01 Chin'

skeleton.front_left.shoulder = 'Bip01 Clavicle.L'
skeleton.front_left.upper = 'Bip01 UpperArm.L'
skeleton.front_left.lower = 'Bip01 Forearm.L'
skeleton.front_left.foot = 'Bip01 Hand.L'
skeleton.front_left.toe = 'Bip01 Finger0.L'

skeleton.front_right.shoulder = 'Bip01 Clavicle.R'
skeleton.front_right.upper = 'Bip01 UpperArm.R'
skeleton.front_right.lower = 'Bip01 Forearm.R'
skeleton.front_right.foot = 'Bip01 Hand.R'
skeleton.front_right.toe = 'Bip01 Finger0.R'

skeleton.rear_left.upper = 'Bip01 Thigh.L'
skeleton.rear_left.lower = 'Bip01 Calf.L'
skeleton.rear_left.foot = 'Bip01 Foot.L'
skeleton.rear_left.toe = 'Bip01 Toe0.L'

skeleton.rear_right.upper = 'Bip01 Thigh.R'
skeleton.rear_right.lower = 'Bip01 Calf.R'
skeleton.rear_right.foot = 'Bip01 Foot.R'
skeleton.rear_right.toe = 'Bip01 Toe0.R'
