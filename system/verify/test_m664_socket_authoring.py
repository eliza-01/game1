"""M664: Studio authoring flow and canonical door anchor contract."""
import shutil
import subprocess
import unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
def read(p): return (ROOT/p).read_text(encoding='utf-8')
class M664(unittest.TestCase):
    def test_actual_anchor_resolution(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua unavailable')
        subprocess.run([lua,str(ROOT/'system/verify/socket_authoring_m664.lua'),str(ROOT)],check=True,timeout=15)
    def test_editor_stages_and_single_geometry_store(self):
        s=read('system/studio-plugin/modules/StudioSocketVolumeAuthoring.luau')
        self.assertIn('layout.SortOrder=Enum.SortOrder.LayoutOrder',s)
        self.assertIn('if pending then',s)
        self.assertIn('if draft then',s)
        self.assertIn('local function groupChoices',s)
        self.assertIn('Create USE / AIM',s)
        self.assertIn('assert(pending.group and table.find(socketGroups(),pending.group)',s)
        self.assertIn('if Plot.Volume(plotFolder,Workspace) then table.insert(groups,1,Plot.Group)',s)
        self.assertIn('anchor=Frames.RootAnchor',s)
        self.assertIn('save(candidate);cleanup()',s)
        self.assertIn('folder.Archivable=false',s)
        self.assertNotIn('draft.group=groups[i%#groups+1]',s)
        self.assertNotIn('groupButton.Activated:Connect',s)
    def test_am_compact_rows_and_cache_revision(self):
        s=read('system/control-center/static/socket-volumes.js')
        for marker in ('socket-card','socket-record-details','Authoring coverage · diagnostics','Needs setup','Registered'):
            self.assertIn(marker,s)
        html=read('system/control-center/static/index.html')
        self.assertRegex(html,r'socket-volumes\.js\?v=[0-9]+[a-z]*')
        self.assertRegex(html,r'asset-manager\.css\?v=[0-9]+[a-z]*')
        self.assertIn('local Frames = require(script.Parent:WaitForChild("SocketVolumeFrames"))',read('src/shared/world/SocketVolumeBindings.luau'))
if __name__=='__main__':unittest.main()
