import bpy

skeleton = bpy.context.object.data.retarget_retarget

# wolf_01_armature quadruped target map for Direct Retarget.
skeleton.spine.hips = 'spine.004'
skeleton.spine.spine = 'spine.005'
skeleton.spine.spine1 = 'spine.006'
skeleton.spine.spine2 = 'spine.008'
skeleton.spine.neck = 'spine.009'
skeleton.spine.neck1 = 'spine.011'
skeleton.spine.head = 'face'
skeleton.face.jaw = 'jaw'

skeleton.tail.base = 'spine.003'
skeleton.tail.mid1 = 'spine.002'
skeleton.tail.mid2 = 'spine.001'
skeleton.tail.tip = 'spine'

skeleton.front_left.shoulder = 'shoulder.L'
skeleton.front_left.upper = 'front_thigh.L'
skeleton.front_left.lower = 'front_shin.L'
skeleton.front_left.foot = 'front_foot.L'
skeleton.front_left.toe = 'front_toe.L'

skeleton.front_right.shoulder = 'shoulder.R'
skeleton.front_right.upper = 'front_thigh.R'
skeleton.front_right.lower = 'front_shin.R'
skeleton.front_right.foot = 'front_foot.R'
skeleton.front_right.toe = 'front_toe.R'

skeleton.rear_left.upper = 'thigh.L'
skeleton.rear_left.lower = 'shin.L'
skeleton.rear_left.foot = 'foot.L'
skeleton.rear_left.toe = 'toe.L'

skeleton.rear_right.upper = 'thigh.R'
skeleton.rear_right.lower = 'shin.R'
skeleton.rear_right.foot = 'foot.R'
skeleton.rear_right.toe = 'toe.R'
