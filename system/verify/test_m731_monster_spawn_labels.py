"""M731: actual distinct level numbers in both species pickers."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'system/studio-plugin/modules/StudioMonsterSpawnAuthoring.luau'


class MonsterSpawnLabels(unittest.TestCase):
    def test_shared_species_picker_keeps_existing_actions(self):
        source = SOURCE.read_text(encoding='utf-8')
        self.assertIn('button(speciesCaption(species), function() levels(species) end)', source)
        self.assertEqual(source.count('button(speciesCaption(species)'), 1)
        self.assertIn('switchPage("monsters")', source)
        self.assertNotIn('#species.levels .. " levels"', source)
        self.assertIn('choose(row, rebindRecord or copyRecord, copyRecord ~= nil)', source)
        self.assertIn('draft.balanceId = row.id; draft.level = row.level', source)

    def test_production_formatter(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Standalone Lua unavailable')
        source = SOURCE.read_text(encoding='utf-8')
        formatter = source.split('local function speciesCaption(species)', 1)[1].split('\nfunction Authoring.new', 1)[0]
        script = 'local function speciesCaption(species)' + formatter + '''
local rows = {{level=10}, {level=2}, {level=1}, {level=2}, {level=4}}
assert(speciesCaption({nameEn="Gremlin", key="gremlin", levels=rows}) == "Gremlin Lvl 1/2/4/10")
assert(#rows == 5 and rows[1].level == 10 and rows[2].level == 2)
assert(speciesCaption({nameEn="Gremlin", key="gremlin", levels={{level=1},{level=2},{level=4}}}) == "Gremlin Lvl 1/2/4")
assert(speciesCaption({nameEn="Toad", key="toad", levels={{level=7}}}) == "Toad Lvl 7")
assert(speciesCaption({nameEn="", key="monster_0001", levels={{level=3}}}) == "monster_0001 Lvl 3")
assert(speciesCaption({nameEn="Gremlin", key="gremlin", levels={}}) == "Gremlin")
'''
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'caption.lua'
            path.write_text(script, encoding='utf-8')
            subprocess.run([lua, str(path)], check=True, timeout=10)
