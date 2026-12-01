"""M723: exercise authored Firefly lifecycle and actual runtime controller via Lua doubles."""
from pathlib import Path
import shutil, subprocess, tempfile, unittest
from test_m720_world_effect_cpu import adapt
ROOT = Path(__file__).resolve().parents[2]
def read(path): return (ROOT/path).read_text(encoding='utf-8')

def editor_source():
    ui=read('system/studio-plugin/fire-tuner/fire_bone.lua')
    lifecycle=ui[ui.index('local function validTarget()'):ui.index('-- FIREFLY LIVE PREVIEW')].rsplit('-- ============================================================',1)[0]
    lifecycle=lifecycle.replace('if ok then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel',
        'ok and Enum.FinishRecordingOperation.Commit or Enum.FinishRecordingOperation.Cancel')
    lifecycle=lifecycle.replace('targetLabel.Text = if validTarget() then "Target: " .. currentTarget:GetFullName()\n        .. (if currentBlock or currentFire or currentLight or currentOrb then " · existing effects" else " · no effects")\n        else "Target: none · select a Bone or Part"',
        'targetLabel.Text = validTarget() and "Target: selected" or "Target: none"')
    preset=ui[ui.index('local function rgb(color)'):ui.index('-- One-shot authored rest pose')]
    return '''return function(Orb,CollectionService,Workspace,bone,node)
local currentTarget,currentBone=bone,bone
local currentFire,currentBlock,currentLight,currentOrb,orbConnection
local valueRefreshQueued,blockBusy=false,false
local targetLabel={}
local RunService={IsEdit=function() return true end}
local ChangeHistoryService={TryBeginRecording=function() return 1 end,FinishRecording=function() end}
local Enum={FinishRecordingOperation={Commit=1,Cancel=2}}
local Block={find=function() return nil end}
local LIGHT_CLASSES={"PointLight","SpotLight","SurfaceLight"}
local function refreshAll() end
local function activeLight() return nil end
local function findEffect() return nil end
local function createBlock() error("simulated texture failure") end
local function createLight() return nil end
local function directional() return false end
local function warn() end
''' + lifecycle + preset + '''
return {create=createFirefly,capture=capturePreset,apply=applyPreset,remove=function() editOrb("remove") end}
end
'''

class FireflyLifecycleM723(unittest.TestCase):
    def test_create_delete_preset_replace_runtime_reentry(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable; Studio acceptance required')
        with tempfile.TemporaryDirectory() as temp:
            paths = []
            for name in ('BoneFireController','BoneOrbController'):
                path = Path(temp)/(name+'.lua')
                path.write_text(adapt(read('src/client/world/'+name+'.luau')),encoding='utf-8')
                paths.append(str(path))
            editor=Path(temp)/'editor.lua'
            editor.write_text(editor_source(),encoding='utf-8')
            subprocess.run([lua,'system/verify/world_effect_cpu_m720.lua',*paths,
                'system/studio-plugin/fire-tuner/fire_orb.lua',str(editor)],cwd=ROOT,check=True,timeout=30)
    def test_editor_wiring_and_save(self):
        ui = read('system/studio-plugin/fire-tuner/fire_bone.lua')
        module = read('system/studio-plugin/fire-tuner/fire_orb.lua')
        install = read('system/studio-plugin/install-fire-tuner.ps1')
        self.assertEqual(ui.count('__GAME1_ORB_MODULE__'),1)
        self.assertIn('fire-tuner\\fire_orb.lua',install)
        self.assertIn('target.DescendantRemoving:Connect(changed)',ui)
        self.assertIn('target.DescendantAdded:Connect(changed)',ui)
        self.assertIn('currentOrb = orb',ui)
        self.assertIn('Orb.find(currentBone)',ui)
        self.assertIn('Orb.registered(currentOrb)',ui)
        self.assertIn('Orb.capture(currentOrb) or false',ui)
        preset=ui.split('local function applyPreset(data)',1)[1].split('local Suspension',1)[0]
        self.assertLess(preset.index('editOrb("apply",data.orb)'),preset.index('createBlock('))
        self.assertIn('editOrb("remove")',preset)
        self.assertIn('profile.enabled = true',module)
        self.assertIn('marker.Archivable = true',module)
        self.assertIn('marker:SetAttribute("LightEnabled", profile.lightEnabled == true)',module)
        self.assertIn('ChangeHistoryService:FinishRecording(recording, if ok',ui)
        self.assertIn('if orbConnection then orbConnection:Disconnect() end',ui)

if __name__ == '__main__': unittest.main()
