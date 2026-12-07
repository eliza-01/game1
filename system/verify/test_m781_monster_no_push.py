"""M781: production contact math, single movement owner and narrow scope."""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class MonsterNoPushM781(unittest.TestCase):
    def test_swept_contact(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Standalone Lua unavailable; Studio acceptance still required')
        result = subprocess.run([lua, str(ROOT / 'system/verify/monster_movement_contact_m781.lua'),
                                 str(ROOT / 'src/client/character/MonsterMovementContact.luau')],
                                capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_single_owner_including_swim_and_air(self):
        movement = read('src/client/character/MovementController.luau')
        contact = read('src/client/character/MonsterMovementContact.luau')
        wrapper = movement.split('local function simulateMovement(', 1)[1].split('function MovementController.SetTouchMovement', 1)[0]
        self.assertLess(wrapper.index('updateMovement(deltaTime)'), wrapper.index('MonsterContact.Limit('))
        self.assertIn('not navigationRoot.Anchored', wrapper)
        self.assertIn('== "Alive"', wrapper)
        self.assertIn('PerformanceProbe.Wrap("Character.Movement", simulateMovement)', movement)
        self.assertEqual(movement.count('PreSimulation:Connect('), 1)
        self.assertEqual(contact.count('Workspace:GetPartBoundsInBox('), 1)
        self.assertNotIn('GetDescendants', contact)
        self.assertNotIn('ApplyImpulse', contact)
        self.assertNotIn('Instance.new', contact)
        self.assertNotIn('RunService', contact)
        self.assertIn('Vector3.new(0,velocity.Y,0)', contact)

    def test_server_matrix_scope(self):
        policy = read('src/server/actor/ActorCollisionPolicy.luau')
        self.assertIn('CollisionGroupSetCollidable(CHARACTER_GROUP, MONSTER_GROUP, false)', policy)
        self.assertIn('CollisionGroupSetCollidable(CHARACTER_GROUP, NON_PLAYER_GROUP, true)', policy)
        self.assertIn('CollisionGroupSetCollidable(NON_PLAYER_GROUP, MONSTER_GROUP, false)', policy)
        self.assertIn('CollisionGroupSetCollidable(MONSTER_GROUP, MONSTER_GROUP, false)', policy)
        self.assertIn('CollisionGroupSetCollidable(group, "Default", true)', policy)
        self.assertIn('root.CanCollide = true', policy)
        self.assertIn('descendant.CanCollide = false', policy)
        self.assertIn('root:SetNetworkOwner(nil)', read('src/server/actor/MnpcNavigationShell.luau'))
        self.assertIn('sensorPart.CollisionGroup = navigationRoot.CollisionGroup', read('src/server/character/CharacterRigService.luau'))

if __name__ == '__main__':
    unittest.main()
