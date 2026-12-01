"""M720: execute syntax-adapted production controllers with Lua Instance doubles."""
from pathlib import Path
import re, shutil, subprocess, tempfile, unittest
ROOT=Path(__file__).resolve().parents[2]
def read(path): return (ROOT/path).read_text(encoding='utf-8')

def adapt(source):
    source=re.sub(r'^type Flame = .*\n','',source,flags=re.M)
    source=re.sub(r'^(local \w+): [^\n=]+( = |\n)',r'\1\2',source,flags=re.M)
    source=re.sub(r'^(local function \w+\([^\n]*?\))\s*:\s*\w+\??\n',r'\1\n',source,flags=re.M)
    source=re.sub(r'(\b\w+): (?:Flame|Attachment)(?=[,)])',r'\1',source)
    source=re.sub(r' :: (?:Attachment|Bone)\b','',source)
    source=re.sub(r"(local \w+): Attachment\?",r"\1",source)
    source=source.replace('moving[fire] = if continuous then state else nil','moving[fire] = continuous and state or nil')
    source=source.replace('return if root and root:IsA("BasePart") then root.Position else nil','return root and root:IsA("BasePart") and root.Position or nil')
    source=source.replace('if typeof(authored) == "Color3" then authored else Color3.fromRGB(255, 224, 145)','typeof(authored) == "Color3" and authored or Color3.fromRGB(255, 224, 145)')
    source=source.replace('suffix += 1','suffix = suffix + 1').replace('accumulator += dt','accumulator = accumulator + dt').replace('accumulator %= STEP','accumulator = accumulator % STEP').replace('acc += dt','acc = acc + dt').replace('scan += dt','scan = scan + dt').replace('acc %= TICK','acc = acc % TICK').replace('pos += wander * state.roamRadius','pos = pos + wander * state.roamRadius')
    return source

class WorldEffectCpu(unittest.TestCase):
    def test_controller_lifecycle_and_cache(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        with tempfile.TemporaryDirectory() as temp:
            paths=[]
            for name in ('BoneFireController','BoneOrbController'):
                p=Path(temp)/(name+'.lua'); p.write_text(adapt(read('src/client/world/'+name+'.luau')),encoding='utf-8'); paths.append(str(p))
            subprocess.run([lua,'system/verify/world_effect_cpu_m720.lua',*paths],cwd=ROOT,check=True,timeout=30)
    def test_hot_paths(self):
        fire=read('src/client/world/BoneFireController.luau')
        orb=read('src/client/world/BoneOrbController.luau')
        self.assertEqual(fire.count('RunService.Heartbeat:Connect'),1)
        self.assertEqual(orb.count('RunService.Heartbeat:Connect'),1)
        tick=fire.split('local function ensureLoop()',1)[1].split('local function invalidate',1)[0]
        self.assertNotIn('pairs(tracked)',tick)
        self.assertIn('pairs(moving)',tick)
        self.assertIn('pairs(pending)',tick)
        self.assertIn('disconnectAll(state.poseConnections)',fire)
        move=orb.split('local function animate()',1)[1].split('function Controller.Start()',1)[0]
        for forbidden in ('GetAttribute(', 'FindFirstChildOfClass(', '.Brightness =', '.Color =', '.Size =', '.Shadows =', '.Range ='):
            self.assertNotIn(forbidden,move)
        self.assertIn('state.part.Position = pos',move)
        self.assertIn('state.changed:Disconnect()',orb)
if __name__=='__main__': unittest.main()
