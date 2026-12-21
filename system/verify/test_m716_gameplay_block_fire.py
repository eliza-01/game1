"""M716 gameplay heat sources share the authoring native profile."""
from pathlib import Path
import shutil
import subprocess
import unittest
ROOT=Path(__file__).resolve().parents[2]
def read(path): return (ROOT/path).read_text(encoding='utf-8')
class GameplayBlockFireM716(unittest.TestCase):
    def test_actual_profile_mapping(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        subprocess.run([lua,'system/verify/block_fire_profile_m716.lua'],cwd=ROOT,check=True,timeout=30)
    def test_shared_editor_and_runtime_module(self):
        editor=read('system/studio-plugin/fire-tuner/fire_block.lua')
        install=read('system/studio-plugin/install-fire-tuner.ps1')
        ui=read('system/studio-plugin/fire-tuner/fire_bone.lua')
        server=read('src/server/world/HouseFireplaceService.luau')
        self.assertIn('Profile.apply(emitter,settings,true)',editor)
        self.assertIn('BlockProfile.apply(fire,firePreset,false,scale)',server)
        self.assertIn('BlockFireProfile.luau',install)
        self.assertEqual(editor.count('__GAME1_BLOCK_PROFILE__'),1)
        self.assertIn('Block.saveGameplay(mode,Block.read(currentBlock))',ui)
        self.assertIn('Block.loadGameplay(mode)',ui)
        self.assertIn('Workspace:SetAttribute(key,value)',editor)
        self.assertIn('BlockProfile.load(Workspace,HttpService,mode)',server)
        self.assertNotIn('not Block.gameplay(bone)',editor)
    def test_cold_sources_and_state_transitions(self):
        server=read('src/server/world/HouseFireplaceService.luau')
        visual=server.split('local function ensureFireVisual',1)[1].split('local function ensureSteam',1)[0]
        self.assertNotIn('Instance.new("Fire")',server)
        self.assertIn('fire: ParticleEmitter?',server)
        self.assertIn('state.fire = child',visual)
        self.assertIn('state.visualMode ~= visualMode',visual)
        self.assertLess(visual.index('if not enabled and not fire then'),visual.index('Instance.new("ParticleEmitter")'))
        self.assertIn('fire:SetAttribute("Game1GameplayFireEnabled",enabled)',visual)
        self.assertIn('fire.Enabled = enabled',visual)
        discard = server.split('local function discardPot', 1)[1].split('settleCook = function', 1)[0]
        enqueue = server.split('local function enqueue', 1)[1].split('local function collect', 1)[0]
        for pot in (discard, enqueue):
            self.assertIn('syncFireVisual(state, hasHeat(state, now()))', pot)
            self.assertNotIn('fuelEndsAt =', pot)
            self.assertNotIn('fuelRevision +=', pot)
        embers=server.split('local function transitionToEmbers',1)[1].split('armFuelTimer = function',1)[0]
        self.assertIn('Mount.Spawn("embers_01", nil, state.socket', embers)
        self.assertIn('syncFireVisual(state, false)', embers)
        self.assertIn('syncFireVisual(state, false)', server.split('local function register(',1)[1])
    def test_existing_lod_and_bone_update(self):
        lod=read('src/client/world/LocationCompositeEffects.luau')
        bone=read('src/client/world/BoneFireController.luau')
        self.assertIn('GetAttributeChangedSignal("Game1GameplayFireEnabled")',lod)
        self.assertIn('entry.gameplayConnection:Disconnect()',lod)
        self.assertIn('state.active and desired',lod)
        self.assertIn('if state.dynamicOffset then',bone)
        self.assertEqual(bone.count('RunService.Heartbeat:Connect'),1)
        self.assertNotIn('Heartbeat',lod)
if __name__=='__main__': unittest.main()
