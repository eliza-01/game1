import bpy

skeleton = bpy.context.object.data.retarget_retarget

# human_female_armature
skeleton.spine.head = 'head'
skeleton.spine.neck = 'neck'
skeleton.spine.spine2 = 'spine_03'
skeleton.spine.spine1 = 'spine_02'
skeleton.spine.spine = 'spine_01'
skeleton.spine.hips = 'pelvis'

skeleton.right_arm.shoulder = 'clavicle_r'
skeleton.right_arm.arm = 'upper_arm_r'
skeleton.right_arm.forearm = 'forearm_r'
skeleton.right_arm.hand = 'hand_r'

skeleton.left_arm.shoulder = 'clavicle_l'
skeleton.left_arm.arm = 'upper_arm_l'
skeleton.left_arm.forearm = 'forearm_l'
skeleton.left_arm.hand = 'hand_l'

skeleton.right_leg.upleg = 'thigh_r'
skeleton.right_leg.leg = 'shin_r'
skeleton.right_leg.foot = 'foot_r'
skeleton.right_leg.toe = 'toe_r'

skeleton.left_leg.upleg = 'thigh_l'
skeleton.left_leg.leg = 'shin_l'
skeleton.left_leg.foot = 'foot_l'
skeleton.left_leg.toe = 'toe_l'

# The target thumb has a palm/metacarpal plus two phalanges.
skeleton.right_fingers.thumb.a = 'palm_01_r'
skeleton.right_fingers.thumb.b = 'thumb_01_r'
skeleton.right_fingers.thumb.c = 'thumb_02_r'
skeleton.right_fingers.index.a = 'index_01_r'
skeleton.right_fingers.index.b = 'index_02_r'
skeleton.right_fingers.index.c = 'index_03_r'

skeleton.left_fingers.thumb.a = 'palm_01_l'
skeleton.left_fingers.thumb.b = 'thumb_01_l'
skeleton.left_fingers.thumb.c = 'thumb_02_l'
skeleton.left_fingers.index.a = 'index_01_l'
skeleton.left_fingers.index.b = 'index_02_l'
skeleton.left_fingers.index.c = 'index_03_l'
