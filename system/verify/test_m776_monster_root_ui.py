"""M776: detached root normalization and width-safe shared unassigned UI."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
MODULES = ROOT / 'system/studio-plugin/modules'
STATIC = ROOT / 'system/control-center/static'

class MonsterRootUI(unittest.TestCase):
    def test_root_contract_and_fail_before_replacement(self):
        s = (MODULES / 'StudioModelLoadCommands.luau').read_text(encoding='utf-8')
        monster = s.split('local function placeMonsterRig(',1)[1].split('local function placeWeaponModel(',1)[0]
        self.assertIn('if actorKind == "monster" then\n            CharacterTemplate.NormalizeMonsterRoot(importedRig)', monster)
        self.assertLess(monster.index('CharacterTemplate.NormalizeMonsterRoot'), monster.index('previousRig.Name ='))
        self.assertEqual(s.count('CharacterTemplate.NormalizeMonsterRoot('), 1)
        t = (MODULES / 'CharacterTemplate.luau').read_text(encoding='utf-8')
        normalizer = t.split('function CharacterTemplate.NormalizeMonsterRoot',1)[1].split('function CharacterTemplate.EnsureCanonicalRoot',1)[0]
        for forbidden in ('Instance.new', ':Destroy()', ':PivotTo(', 'object.Parent =', 'root.CFrame =', 'root.PivotOffset ='):
            self.assertNotIn(forbidden,normalizer)
        self.assertIn('remember(object, "Transform")',normalizer)
        self.assertIn('remember(object, "Parent")',normalizer)
        self.assertIn('assert(importedRig.Parent == nil',normalizer)

    def test_actual_template_with_lua_doubles(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('standalone Lua unavailable')
        s = (MODULES / 'CharacterTemplate.luau').read_text(encoding='utf-8')
        s = s.replace('(object :: any)', 'object').replace('(entry.object :: any)', 'entry.object')
        s = re.sub(r': \(BasePart, any\)', '', s)
        s = re.sub(r': (?:BasePart|Model|Instance|any|string)\??(?=[,)=\n ])', '', s)
        s = re.sub(r'in (importedRig:GetDescendants\(\)|frames|\{.*?\}) do', r'in ipairs(\1) do',s,flags=re.S)
        with tempfile.TemporaryDirectory() as d:
            p = Path(d)/'template.lua'; p.write_text(s,encoding='utf-8')
            subprocess.run([lua,str(ROOT/'system/verify/monster_root_m776.lua'),str(p)],check=True,timeout=15)

    def test_shared_ui_width_contract(self):
        css = (STATIC/'asset-manager.css').read_text(encoding='utf-8')
        self.assertIn('.unassigned-row{display:flex;flex-wrap:wrap;',css)
        self.assertIn('.unassigned-file{flex:1 0 100%;min-width:0;',css)
        self.assertNotIn('.monster-unassigned-row{grid-template-columns:',css)
        self.assertIn('asset-manager.css?v=776',(STATIC/'index.html').read_text(encoding='utf-8'))
        for kind in ('monster','npc'):
            js=(STATIC/f'{kind}-assets.js').read_text(encoding='utf-8')
            self.assertIn('class="unassigned-list"',js)
            self.assertIn('data-assign class="primary"',js)

if __name__=='__main__': unittest.main()
