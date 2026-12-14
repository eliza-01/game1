"""M146: contract and layering checks for Real Estate socket interactions."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'src'

class HouseSocketInteractions(unittest.TestCase):
    def text(self, path):
        return (SRC / path).read_text(encoding='utf8')

    def test_blender_socket_names_have_explicit_handlers(self):
        shared = self.text('shared/world/HouseSocketContract.luau')
        for name in ('door_01_hinge_socket',
                     'door_01_padlock_01_inside_socket','door_01_padlock_01_outside_socket',
                     'chimney_01_socket','elevator_01_socket','chest_01_socket',
                     'house_floor_01_spawn_socket','house_floor_02_spawn_socket'):
            self.assertIn(name,shared)
        self.assertIn('door_01_hinge_socket', (ROOT/'system/studio-plugin/modules/StudioRealEstateModel.luau').read_text(encoding='utf8'))
        for name in ('door_01_padlock_01_outside_socket','chimney_01_socket'):
            self.assertIn('interact = false',next(line for line in shared.splitlines() if f'name = "{name}"' in line))
        self.assertNotIn('door_01_handle_inside_socket', shared)
        self.assertNotIn('door_01_handle_outside_socket', shared)
        self.assertNotIn('DebugRadius',shared)

    def test_volume_access_is_authoritatively_validated(self):
        runtime = self.text('server/world/HouseSocketService.luau')
        self.assertIn('Enum.KeyCode.F else Enum.KeyCode.E',runtime)
        self.assertIn('prompt.Style = Enum.ProximityPromptStyle.Custom',runtime)
        self.assertIn('prompt.RequiresLineOfSight = false',runtime)
        self.assertIn('prompt.MaxActivationDistance = 0',runtime)
        self.assertIn('Volumes.Allows(house,name,pos,origin,direction)',runtime)
        self.assertIn('rootPosition(player)',runtime)
        self.assertIn('cooldown[player]',runtime)
        self.assertIn('Workspace.DescendantAdded',runtime)
        self.assertNotIn('.Triggered:Connect',runtime)
        self.assertNotIn('radiusFor',runtime)

    def test_moving_door_and_stubs_are_independent(self):
        door = self.text('server/world/HouseDoorService.luau')
        visuals = self.text('server/world/HouseSocketEffects.luau')
        self.assertIn('door:PivotTo(frame)', door)
        self.assertIn('Game1DoorClosedLocalPivot',door)
        self.assertIn('clearAnimation(door)',door)
        self.assertNotIn('Bone.Transform',door.split('function Doors.Toggle')[1])
        self.assertIn('Instance.new("Part")',visuals)
        self.assertIn('Instance.new("WeldConstraint")',visuals)
        self.assertIn('Instance.new("ParticleEmitter")',visuals)
        self.assertIn('emitter.Enabled = true', visuals)

    def test_client_ui_and_debug_are_isolated(self):
        hud=self.text('client/world/HouseSocketPromptController.luau')
        debug=self.text('client/dev/HouseSocketDebugController.luau')
        loadout=self.text('client/dev/TestLoadoutController.luau')
        for required in ('Instance.new("ScreenGui")','"Game1HousePrompt"','prompt.KeyboardKeyCode.Name','Registry.Use','Registry.Aim','ActionText'):
            self.assertIn(required,hud)
        self.assertIn('TeleportTestHouseSpawn',debug)
        self.assertIn('Registry.DebugVolumes(root.Position)',debug)
        self.assertIn('if not panel.Visible then return end',debug)
        self.assertNotIn('Workspace:GetDescendants()',debug)
        self.assertNotIn('SetTestHouseSocketRadius',debug)
        self.assertIn('HouseSocketDebugController.AttachLauncher',loadout)
        self.assertIn('HouseSocketPromptController.Start()',self.text('client/init.client.luau'))
        server=self.text('server/dev/HouseSocketDebugService.luau')
        self.assertIn('PublishedDebugAccess.ServerAllowed(player)',server)
        self.assertIn('Service.TeleportDebug',server)

    def test_failure_is_visible_when_import_culls_unweighted_sockets(self):
        runtime=self.text('server/world/HouseSocketService.luau')
        self.assertIn('Game1RuntimeMissingSockets',runtime)
        self.assertIn('if duplicate or not found then',runtime)
        self.assertNotIn('Instance.new("Bone")',runtime)

if __name__ == '__main__': unittest.main()
