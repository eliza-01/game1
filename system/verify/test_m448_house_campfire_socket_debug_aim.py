"""M661 replaces M448 sphere/occlusion policy; preserve shared fire HUD and debug authority."""
from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[2]
def src(path):return (ROOT/path).read_text(encoding='utf-8')
class SocketDebugM448(unittest.TestCase):
    def test_house_fireplace_uses_registered_boxes(self):
        self.assertIn('Volumes.Allows(',src('src/server/world/HouseSocketService.luau'))
        self.assertIn('Registry.Use(',src('src/client/world/HouseFireplaceController.luau'))
        self.assertIn('Registry.Aim(',src('src/client/world/HouseFireplaceController.luau'))
    def test_campfire_has_separate_authority_and_read_only_mount(self):
        contract=src('src/shared/world/CampfireSocketContract.luau')
        self.assertIn('name = "cooking_pot_01_socket", role = "pot_mount"',contract)
        self.assertIn('interact = false',contract)
        self.assertNotIn('Radius',contract)
        house=src('src/shared/world/HouseSocketContract.luau')
        self.assertNotIn('"fire_socket"',house);self.assertNotIn('"cooking_pot_01_socket"',house)
    def test_debug_is_authorized_and_no_global_scan(self):
        server=src('src/server/world/LocationCampfireService.luau');debug=src('src/server/dev/HouseSocketDebugService.luau')
        self.assertIn('function Service.GetDebugStatus(player: Player)',server)
        self.assertNotIn('Workspace:GetDescendants()',server)
        self.assertIn('PublishedDebugAccess.ServerAllowed(player)',debug)
        self.assertIn('GetTestCampfireSockets',debug)
        self.assertNotIn('SetTestCampfireSocketRadius',debug)
    def test_debug_is_nonphysical(self):
        client=src('src/client/dev/HouseSocketDebugController.luau')
        self.assertIn('BoxHandleAdornment',client);self.assertIn('Registry.DebugVolumes',client)
        self.assertNotIn('Instance.new("Part")',client)
    def test_status_renders_even_when_no_action_offered(self):
        client=src('src/client/world/HouseFireplaceController.luau')
        for marker in ('CameraController.CursorPoint()', 'Registry.Query(root and root.Position, "fireplace")','Registry.Use(', 'Registry.Aim(', 'dock:Present("fireplace", nil, "", false)','dock:Forget(socket)'):
            self.assertIn(marker,client)
        self.assertNotIn('prompt.Enabled',client)
        self.assertIn('collapsed[currentSource] = true',src('src/client/world/InformativeWindowDock.luau'))
