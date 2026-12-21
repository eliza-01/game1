"""M817x: doors and shutters share one authored hinge collider contract.

The visual skinned MeshPart never collides. Studio Sync authors one rigid Box
per hinge bone; the server rotates exactly those boxes with the same signed
timestamp the client uses for Bone.Transform. The door restores authored
collision when closed, while shutters retain their opening-only suspension.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SERVICE = ROOT / 'src/server/world/HouseHingeService.luau'
COLLISION = ROOT / 'src/server/world/HouseDoorCollision.luau'
SHARED = ROOT / 'src/shared/world/HouseHingeCollider.luau'
STUDIO_HINGE = ROOT / 'system/studio-plugin/modules/StudioRealEstateHingeCollision.luau'
STUDIO_SYNC = ROOT / 'system/control-center/real_estate/studio_sync.py'


def body(source, start, end):
    return source.split(start, 1)[1].split(end, 1)[0]


class HingeCollisionParity(unittest.TestCase):
    def test_runtime_has_no_shutter_specific_collision_branch(self):
        service = SERVICE.read_text('utf-8')
        collision = COLLISION.read_text('utf-8')
        shared = SHARED.read_text('utf-8')

        for forbidden in ('isShutter', 'staticCollider', 'window_', 'SetClosed',
                          'Game1HouseHingeClosedCanCollide'):
            self.assertNotIn(forbidden, service + collision + shared)

    def test_every_hinge_poses_its_own_boxes(self):
        service = SERVICE.read_text('utf-8')
        pose = body(service, 'local function pose(item,fraction)', 'local function doorFlags')
        self.assertNotIn('return', pose)
        self.assertIn('local joint=item.binding.joints[1]', pose)
        self.assertIn('Collision.Pose(item.colliders,joint.bone.WorldCFrame,item.angle*fraction)', pose)

    def test_open_suspends_and_rest_close_restores(self):
        service = SERVICE.read_text('utf-8')
        toggle = body(service, 'function Service.Toggle(house,name,changed)', 'function Service.Cleanup(house)')
        finish = body(service, 'local function finish(item,token)', 'local function startCollisionClock')
        register = body(service, 'function Service.Register(house, anchors)', 'function Service.Ready(house,name)')

        self.assertIn('Collision.SetDoorPassable(item.colliders,true)', toggle)
        self.assertIn('item.snapshot=Collision.Suspend(item.colliders)', toggle)
        self.assertIn('active[item]=token', toggle)
        self.assertIn('startCollisionClock()', toggle)
        # The canonical door stays passable through closing; untouched shutters restore their snapshot.
        self.assertNotIn('Collision.SetClosed', toggle)
        self.assertIn('Collision.SetDoorPassable(item.colliders,item.open)', finish)
        self.assertIn('Collision.Restore(item.snapshot)', finish)
        self.assertIn('Collision.SetDoorPassable(item.colliders,open)', register)
        self.assertIn('pose(item,if open then 1 else 0)', register)

    def test_collision_clock_uses_the_replicated_timestamp(self):
        service = SERVICE.read_text('utf-8')
        clock = body(service, 'local function startCollisionClock()', 'function Service.Register(house, anchors)')
        self.assertIn('Rig.Fraction(item.transition,now,item.seconds,item.seconds)', clock)
        self.assertIn('pose(item,fraction)', clock)
        self.assertIn('if not moving then finish(item,token) end', clock)

    def test_studio_authors_one_box_per_hinge_and_never_collides_the_visual(self):
        studio = STUDIO_HINGE.read_text('utf-8')
        multi = body(studio, 'assert(type(bounds) == "table"', 'Collision.DisableVisual(mesh)')
        # The whole per-hinge envelope is enforced per authored Bone, so a
        # shutter leaf cannot silently reuse the mesh-local whole envelope.
        self.assertIn('for _, name in names do', multi)
        self.assertIn('local row=assert(bounds[name]', multi)
        self.assertIn('Collision.Create(mesh,name,frame,size*scale)', multi)
        self.assertIn('Collision.DisableVisual(mesh)', studio)

    def test_studio_hinge_boxes_do_not_inherit_visual_no_collide(self):
        studio = STUDIO_HINGE.read_text('utf-8')
        self.assertNotIn('if mesh.CanCollide then', studio)
        self.assertIn('part.CanCollide = true', studio)
        self.assertIn('part.CanQuery = true', studio)

    def test_sync_publishes_shutter_hinge_boxes_for_any_moving_hinge(self):
        sync = STUDIO_SYNC.read_text('utf-8')
        self.assertIn("'hingeParts': {mesh['name']: sorted(moving_hinges(mesh))", sync)
        self.assertIn("'hingeBounds': {mesh['name']: mesh['hingeBounds']", sync)
        self.assertIn('if moving_hinges(mesh)', sync)
        features = (ROOT / 'system/control-center/real_estate/rig_features.py').read_text('utf-8')
        self.assertIn('SHUTTER_HINGE', features)
        self.assertIn('DOOR_HINGE', features)


if __name__ == '__main__':
    unittest.main()
