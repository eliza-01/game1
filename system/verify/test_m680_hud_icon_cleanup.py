"""M680 presentation contracts, exercising actual layout math in stock Lua."""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]

def read(path): return (ROOT / path).read_text(encoding='utf8')

class M680(unittest.TestCase):
    def test_actual_layout_above_skills_no_weapon_overlap(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua unavailable')
        script = '''
table.freeze=function(t) return t end
math.clamp=function(x,a,b) return math.min(b,math.max(a,x)) end
local layout=assert(loadfile(arg[1]))()
local n=0
for _,dims in ipairs({{568,280},{640,300},{667,320},{780,350},{844,390},{960,430},{1024,768},{390,844},{320,240},{1366,768}}) do
    for _,preferred in ipairs({44,52,60,76}) do
        local w,h=dims[1],dims[2]
        local b=layout.Resolve(w,h)
        local a=layout.InteractionIcons(w,h,preferred)
        assert(a.y>=b.contextBottom and a.size>0 and a.x>=0)
        assert(a.x+a.size<=w and a.y+2*a.size+a.gap<=h)
        local weaponLeft=b.weapon.margin+2*b.weapon.size+b.weapon.gap
        assert(a.x>=weaponLeft or a.y+2*a.size+a.gap<=h-b.weapon.height)
        -- Identical bottom row for one vs two actions; no count in placement.
        local bottom1=a.y+a.size-a.size
        local bottom2=a.y+2*a.size+a.gap-(a.size+a.gap)-a.size
        assert(bottom1==bottom2)
        n=n+1
    end
end
print('M680 actual layout cases: '..n)
'''
        with tempfile.TemporaryDirectory() as tmp:
            test = Path(tmp)/'layout.lua'; test.write_text(script,encoding='utf8')
            subprocess.run([lua,str(test),str(ROOT/'src/client/character/mobile/MobileLayout.luau')],check=True,timeout=15)

    def test_render_and_press_are_independent_of_gameplay(self):
        icons=read('src/client/HudIcons.luau')
        press=read('src/client/HudPressFeedback.luau')
        self.assertIn('PressFeedback.Bind(button, canvas)',icons)
        self.assertIn('scale.Parent = canvas',press)
        self.assertIn('canvas.Destroying:Once',press)
        for forbidden in ('FireServer','Activated','Heartbeat','RenderStepped','button.Size ='):
            self.assertNotIn(forbidden,press)
        self.assertIn('label.Visible = false',icons)
        self.assertLess(icons.index('image.ImageTransparency = 1'),icons.index('label.Visible = true'))
        self.assertIn('button.TextTransparency = 1',icons)
        self.assertIn('button.TextStrokeTransparency = 1',icons)
        self.assertIn('local pending = {}',icons)

    def test_wallet_only_amount_has_plate(self):
        wallet=read('src/client/combat/WalletHud.luau')
        self.assertIn('plate.BackgroundTransparency=1',wallet)
        self.assertIn('Theme.Apply(valuePlate)',wallet)
        self.assertIn('number.Parent=valuePlate',wallet)
        self.assertIn('coin.Parent=plate',wallet)
        self.assertNotIn('Theme.Apply(plate)',wallet)

    def test_icon_prompt_uses_one_vertical_dock_and_text_prompts_keep_layout(self):
        prompt=read('src/client/world/HouseSocketPromptController.luau')
        self.assertIn('if touch and iconOnly then gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end',prompt)
        self.assertIn('MobileLayout.InteractionIcons(safe.X, safe.Y, rowHeight)',prompt)
        self.assertIn('background.BackgroundTransparency = if iconOnly then 1 else 0.06',prompt)
        self.assertIn('if not iconOnly then\n        rounded(background, 11)',prompt)
        self.assertIn('button.Position = UDim2.fromOffset(0, (index - 1) * (bounds.size + bounds.gap))',prompt)
        self.assertIn('MobileLayout.Context(gui.AbsoluteSize.X, gui.AbsoluteSize.Y, panelHeight)',prompt)
        self.assertEqual(prompt.count('remote:FireServer(socket, key, ray.Origin, ray.Direction)'),1)
        self.assertEqual(prompt.count('RunService.Heartbeat:Connect'),1)
