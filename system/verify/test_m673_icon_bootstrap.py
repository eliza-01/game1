"""M680: stable atlas data, native readiness and shared press feedback mock."""
import json
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class M673(unittest.TestCase):
    def test_rojo_source_and_registry_contract(self):
        tree = json.loads((ROOT / 'default.project.json').read_text(encoding='utf8'))['tree']
        client = ROOT / tree['StarterPlayer']['StarterPlayerScripts']['Game1Client']['$path']
        registry = (client / 'HudIconArt.luau').read_text(encoding='utf8')
        self.assertRegex(registry, r'Image = "(?:rbxassetid://[0-9]+)?"')
        data = json.loads((ROOT / 'assets/authoring/ui/interface_gameplay_01_640x512_atlas.json').read_text(encoding='utf8'))
        for name, rect in data['sprites'].items():
            self.assertIn(f'[{json.dumps(name)}] = table.freeze({{{", ".join(map(str, rect["offset"] + rect["size"]))}}})', registry)
        renderer = (client / 'HudIcons.luau').read_text(encoding='utf8')
        self.assertNotIn('GameplayIconRegistry', renderer)
        self.assertNotIn('ReplicatedStorage', renderer)
        self.assertIn('local Registry = Art.Atlas', renderer)
        self.assertIn('image:GetPropertyChangedSignal("IsLoaded")', renderer)
        self.assertFalse((ROOT / 'src/shared/interface/GameplayIconRegistry.luau').exists())

    def test_actual_renderer_loaded_late_failed_missing_and_invalid(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('stock Lua interpreter unavailable; run native Studio acceptance')
        code = (ROOT / 'src/client/HudIcons.luau').read_text(encoding='utf8')
        # Adapt only existing Luau syntax not supported by stock Lua.
        code = code.replace('if sprite then nil else assert(Art[state], "Unknown HUD icon: " .. state)', 'nil\n    if not sprite then paths = assert(Art[state], "Unknown HUD icon: " .. state) end')
        code = code.replace('(if sprite then 1 else .70)', '(sprite and 1 or .70)')
        code = re.sub(r': (?:GuiObject|TextButton|string|Color3|number|UDim2|boolean)\??(?=[,)=\s])', '', code)
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / 'HudIcons.lua'
            target.write_text(code, encoding='utf8')
            press = (ROOT / 'src/client/HudPressFeedback.luau').read_text(encoding='utf8')
            press = re.sub(r': (?:GuiButton|GuiObject)(?=[,)=\s])', '', press)
            press_target = Path(tmp) / 'HudPressFeedback.lua'
            press_target.write_text(press, encoding='utf8')
            subprocess.run([lua, str(ROOT / 'system/verify/m673_icon_bootstrap.lua'), str(target), str(ROOT / "src/client/HudIconArt.luau"), str(press_target)], check=True, timeout=15)
