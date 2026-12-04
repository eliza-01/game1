from pathlib import Path
import re, shutil, subprocess, tempfile, unittest, sys
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'system/control-center'))
from services.mnpc_lod_resource import MnpcLodResource, _visual_identity, _digest

class AuthoredRig(unittest.TestCase):
    def test_native_default_and_pinned_compatibility(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua CLI unavailable')
        s = (ROOT/'src/server/monster/MonsterRigBuilder.luau').read_text()
        s = re.sub(r': (?:Model|any|Bone\?|number)(?=[,)\n])', '', s)
        s = s.replace('local animationRoot: Bone? = nil', 'local animationRoot = nil').replace('bridged += 1', 'bridged = bridged + 1')
        with tempfile.TemporaryDirectory() as d:
            f = Path(d)/'rig.lua'; f.write_text(s)
            subprocess.run([lua, str(ROOT/'system/verify/monster_authored_rig_m746.lua'), str(f)], check=True, timeout=15)

    def test_runtime_and_authoring_share_policy(self):
        s = (ROOT/'src/server/monster/MonsterSpawnerService.luau').read_text()
        self.assertIn('MonsterRigBuilder.Prepare(visual, resolved.definition)', s)
        self.assertIn('if not prepareVisual(model, visual, rigLease, resolved)', s)
        self.assertIn('if not prepareVisual(model, nextVisual, nextLease, resolved)', s)
        for name in ('StudioHitboxAssetCapture', 'StudioMnpcAssemblyCapture', 'StudioNativeLayerValidation'):
            s = (ROOT/'system/studio-plugin/modules'/f'{name}.luau').read_text()
            self.assertIn('.Prepare(visual, definition)', s)
            self.assertNotIn('EnsureRuntimeAnimationRoot', s)

    def test_only_changed_full_fingerprints_invalidate(self):
        owner = object.__new__(MnpcLodResource)
        row = dict(slug='gremlin', model_asset_id='87741870449847', status='PUBLISHED', model_sha256='a'*64, textures=[])
        before = _digest(_visual_identity(row))
        self.assertEqual(owner._full('monster',row)[0], before)
        for slug, model_id in [('wooden_guardian','134697766203090'),('gremlin','123'),('new_monster','87741870449847')]:
            changed = dict(row,slug=slug,model_asset_id=model_id)
            fingerprint, identity = owner._full('monster',changed)
            self.assertEqual(identity['animationRig'], 'authored-v1')
            self.assertNotEqual(fingerprint,_digest(_visual_identity(changed)))
        self.assertNotIn('animationRig',owner._full('npc',row,{})[1])
