from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


class ShutterStaticCollisionM817w(unittest.TestCase):
    def test_runtime_keeps_shutter_colliders_static(self):
        service = (ROOT / "src/server/world/HouseHingeService.luau").read_text("utf-8")
        collision = (ROOT / "src/server/world/HouseDoorCollision.luau").read_text("utf-8")
        shared = (ROOT / "src/shared/world/HouseHingeCollider.luau").read_text("utf-8")

        self.assertIn('staticCollider=isShutter(name)', service)
        self.assertIn('if item.staticCollider then return end', service)
        self.assertIn('Collision.SetClosed(item.colliders,false)', service)
        self.assertIn('Collision.SetClosed(item.colliders,not item.open)', service)
        self.assertIn('function Collision.SetClosed(items, closed)', collision)
        self.assertIn('Game1HouseHingeClosedCanCollide', shared)

    def test_door_collision_motion_is_preserved(self):
        service = (ROOT / "src/server/world/HouseHingeService.luau").read_text("utf-8")
        self.assertIn('Collision.Pose(item.colliders,joint.bone.WorldCFrame,item.angle*fraction)', service)
        self.assertIn('active[item]=token', service)
        self.assertIn('startCollisionClock()', service)


if __name__ == "__main__":
    unittest.main()
