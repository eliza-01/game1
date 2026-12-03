import bpy

skeleton = bpy.context.object.data.retarget_retarget

# Core body map shared by iron_golem_m00 and wooden_guardian_01_rig.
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
