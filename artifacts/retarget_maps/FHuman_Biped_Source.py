import bpy

skeleton = bpy.context.object.data.retarget_retarget

# a_teleporter_FHuman_m00 (3ds Max Biped)
skeleton.spine.head = 'Bip01 head'
skeleton.spine.neck = 'Bip01 Neck'
skeleton.spine.spine2 = 'bip01 spine2'
skeleton.spine.spine1 = 'Bip01 Spine1'
skeleton.spine.spine = 'Bip01 Spine'
skeleton.spine.hips = 'Bip01 Pelvis'

skeleton.right_arm.shoulder = 'Bip01 R Clavicle'
skeleton.right_arm.arm = 'Bip01 R UpperArm'
skeleton.right_arm.forearm = 'Bip01 R Forearm'
skeleton.right_arm.hand = 'Bip01 R Hand'

skeleton.left_arm.shoulder = 'Bip01 L Clavicle'
skeleton.left_arm.arm = 'Bip01 L UpperArm'
skeleton.left_arm.forearm = 'Bip01 L Forearm'
skeleton.left_arm.hand = 'Bip01 L Hand'

skeleton.right_leg.upleg = 'Bip01 R Thigh'
skeleton.right_leg.leg = 'Bip01 R Calf'
skeleton.right_leg.foot = 'Bip01 R Foot'
skeleton.right_leg.toe = 'Bip01 R Toe0'

skeleton.left_leg.upleg = 'Bip01 L Thigh'
skeleton.left_leg.leg = 'Bip01 L Calf'
skeleton.left_leg.foot = 'Bip01 L Foot'
skeleton.left_leg.toe = 'Bip01 L Toe0'

skeleton.right_fingers.thumb.a = 'Bip01 R Finger0'
skeleton.right_fingers.thumb.b = 'Bip01 R Finger01'
skeleton.right_fingers.thumb.c = 'Bip01 R Finger0Nub'
skeleton.right_fingers.index.a = 'Bip01 R Finger1'
skeleton.right_fingers.index.b = 'Bip01 R Finger11'
skeleton.right_fingers.index.c = 'Bip01 R Finger1Nub'

skeleton.left_fingers.thumb.a = 'Bip01 L Finger0'
skeleton.left_fingers.thumb.b = 'Bip01 L Finger01'
skeleton.left_fingers.thumb.c = 'Bip01 L Finger0Nub'
skeleton.left_fingers.index.a = 'Bip01 L Finger1'
skeleton.left_fingers.index.b = 'Bip01 L Finger11'
skeleton.left_fingers.index.c = 'Bip01 L Finger1Nub'
