"""M782: earned level-up uses the existing server HP recovery authority."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class LevelUpHealM782(unittest.TestCase):
    def test_existing_reward_path_and_healing_owner(self):
        view = read('src/server/character/CharacterProgressionView.luau')
        self.assertIn('WaitForChild("CharacterHealing")', view)
        self.assertEqual(view.count('Healing.Restore('), 1)
        gate = 'if earned == true and level > previousLevel then'
        self.assertLess(view.index('Stats.SetProgressionLevel'), view.index(gate))
        self.assertLess(view.index(gate), view.index('Healing.Restore('))
        self.assertLess(view.index('Healing.Restore('), view.index('Feedback.PublishLevelUp('))
        self.assertNotIn('SetAttribute("HP"', view)
        self.assertIn('publish(player, attacker, xp, gold, true)', read('src/server/character/CharacterProgressionService.luau'))
        self.assertIn('ProgressionView.Publish(character, selection.xp, selection.gold, true)', read('src/server/dev/GameplayTestLoadout.luau'))
        healing = read('src/server/character/CharacterHealing.luau')
        for guard in ('not character.Parent', 'GetAttribute("LifeState") ~= "Alive"', 'GetAttribute("Damageable") ~= true', 'hp <= 0 or hp >= maxHP', 'math.min(amount, maxHP - hp)'):
            self.assertIn(guard, healing)

    def test_production_publish_and_restore_with_lua_doubles(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Standalone Lua unavailable; Studio acceptance still required')
        view = read('src/server/character/CharacterProgressionView.luau')
        publish = 'function View.Publish(' + view.split('function View.Publish(', 1)[1].split('return table.freeze(View)', 1)[0]
        publish = publish.replace('character: Model, xp: number, gold: number, earned: boolean?', 'character, xp, gold, earned')
        source = read('src/server/character/CharacterHealing.luau')
        restore = 'function Healing.Restore(' + source.split('function Healing.Restore(', 1)[1].split('function Healing.OnDamage(', 1)[0]
        restore = restore.replace('character: Model, amount: number): number', 'character, amount)')
        fixture = '''
local View, Healing, Stats, Balance, Feedback = {}, {}, {}, {}, {}
math.clamp = function(v, lo, hi) return math.min(hi, math.max(lo, v)) end
Balance.LevelForXP = function(xp) return math.floor(xp / 100) + 1 end
Balance.Threshold = function(level) return (level - 1) * 100 end
Balance.Level = function(level) return {xpNext = 100} end
Stats.SetProgressionLevel = function(c, level)
    c:SetAttribute("Level", level)
    c:SetAttribute("MaxHP", 100 + (level - 1) * 20 + 30)
    c:SetAttribute("Damage", 10 + level * 2)
end
Feedback.PublishLevelUp = function(c, level, hpGain, attackGain)
    c.notifications = c.notifications + 1
    c.hpGain = hpGain
    c.attackGain = attackGain
    c.hpAtFeedback = c:GetAttribute("HP")
end
local function actor(hp, life, damageable, parent)
    local c = {attrs={Level=1, MaxHP=130, HP=hp, Damage=12, LifeState=life, Damageable=damageable}, Parent=parent, notifications=0}
    function c:GetAttribute(k) return self.attrs[k] end
    function c:SetAttribute(k, v) self.attrs[k] = v end
    return c
end
'''
        cases = '''
local c = actor(15, "Alive", true, true)
View.Publish(c, 100, 4, true)
assert(c.attrs.HP == 150 and c.attrs.MaxHP == 150)
assert(c.notifications == 1 and c.hpAtFeedback == 150 and c.hpGain == 20 and c.attackGain == 2)
c.attrs.HP = 23
View.Publish(c, 120, 6, true)
assert(c.attrs.HP == 23 and c.notifications == 1)
View.Publish(c, 120, 6, true)
assert(c.attrs.HP == 23 and c.notifications == 1)
View.Publish(c, 300, 6, true)
assert(c.attrs.HP == 190 and c.notifications == 2)
local loaded = actor(19, "Alive", true, true)
View.Publish(loaded, 100, 0)
assert(loaded.attrs.HP == 19 and loaded.notifications == 0)
for _, c in ipairs({actor(0, "Alive", true, true), actor(0, "Dying", false, true), actor(8, "Dead", false, true), actor(10, "Alive", false, true), actor(10, "Alive", true, nil)}) do
    local before = c.attrs.HP
    View.Publish(c, 100, 0, true)
    assert(c.attrs.HP == before)
end
'''
        with tempfile.TemporaryDirectory() as tmp:
            script = Path(tmp) / 'level_up.lua'
            script.write_text(fixture + restore + publish + cases, encoding='utf-8')
            result = subprocess.run([lua, str(script)], capture_output=True, text=True, timeout=20)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
