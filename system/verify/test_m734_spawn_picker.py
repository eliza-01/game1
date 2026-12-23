"""M734: exercise actual list sorting/filtering and Studio picker event wiring."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'system/studio-plugin/modules/StudioMonsterSpawnAuthoring.luau'


class SpawnPicker(unittest.TestCase):
    def test_view_wiring(self):
        source = SOURCE.read_text(encoding='utf8')
        self.assertIn('add(speciesSection, button(speciesCaption(species)', source)
        self.assertIn('add(savedSection, item, record.monsterName', source)
        self.assertIn('switchPage("monsters")', source)
        self.assertNotIn('legacyAdd', source)
        self.assertIn('if here(record) then', source)
        self.assertIn('choose(row, rebindRecord or copyRecord, copyRecord ~= nil)', source)
        self.assertIn('draft.balanceId = row.id; draft.level = row.level', source)
        picker = source.split('local function pickerControls()', 1)[1].split('local function numberField', 1)[0]
        for forbidden in ('request(', 'renderList(', 'ClearAllChildren', 'task.wait', 'markers.'):
            self.assertNotIn(forbidden, picker)

    def test_actual_picker_controls(self):
        lua = shutil.which('texlua') or shutil.which('lua')
        if not lua:
            self.skipTest('Standalone Lua unavailable')
        source = SOURCE.read_text(encoding='utf8')
        helpers = source.split('local Authoring = {}', 1)[1].split('local function speciesCaption', 1)[0]
        picker = 'local function pickerControls()' + source.split('local function pickerControls()', 1)[1].split('    local function numberField', 1)[0]
        picker = picker.replace('order += 1', 'order = order + 1').replace('visible += 1', 'visible = visible + 1')
        doubles = '''
local function signal()
    return {Connect=function(self, fn) self.fire=fn end}
end
local Instance={new=function() return {} end}
local UDim2={new=function(...) return {...} end}
local content, order, busy = {}, 0, false
local runService={IsRunning=function() return false end}
local searchText, sortKey, descending = "", "name", false
local controls={}
local function line(parent, class, text, height)
    order=order+1
    local item={Text=text, Parent=parent, LayoutOrder=order, Visible=true, Activated=signal(), changed=signal()}
    function item:GetPropertyChangedSignal(key) assert(key=="Text"); return self.changed end
    table.insert(controls,item)
    return item
end
local function label(text,height) return line(content,"TextLabel",text,height) end
'''
        assertions = '''
local makeSection, add, finish, update = pickerControls()
local search, nameButton, levelButton=controls[1],controls[2],controls[3]
local first=makeSection("Species")
local function make(s,name,level,id)
    local b=line(content,"TextButton",name,32)
    add(s,b,name,level,id)
    return b
end
local wolf=make(first,"Wolf",10,"wolf")
local toad=make(first,"Toad",2,"toad")
local gremlin=make(first,"Gremlin",2,"gremlin")
local unknown=make(first,"Unknown",nil,"unknown")
finish(first)
local saved=makeSection("Saved")
local savedWolf=make(saved,"Wolf",1,"a")
local savedToad=make(saved,"Toad",20,"b")
finish(saved); update()
assert(gremlin.LayoutOrder < toad.LayoutOrder and toad.LayoutOrder < wolf.LayoutOrder)
assert(wolf.LayoutOrder < saved.start)
levelButton.Activated.fire()
assert(gremlin.LayoutOrder < toad.LayoutOrder and toad.LayoutOrder < wolf.LayoutOrder and wolf.LayoutOrder < unknown.LayoutOrder)
assert(savedWolf.LayoutOrder < savedToad.LayoutOrder)
levelButton.Activated.fire()
assert(wolf.LayoutOrder < gremlin.LayoutOrder and gremlin.LayoutOrder < toad.LayoutOrder and toad.LayoutOrder < unknown.LayoutOrder)
assert(savedToad.LayoutOrder < savedWolf.LayoutOrder)
local function query(text) search.Text=text; search.changed.fire() end
query("  WoL  ")
assert(wolf.Visible and savedWolf.Visible and not toad.Visible and not gremlin.Visible and not savedToad.Visible)
assert(not first.empty.Visible and not saved.empty.Visible)
query("%")
assert(first.empty.Visible and saved.empty.Visible and not wolf.Visible)
query("")
assert(wolf.Visible and toad.Visible and gremlin.Visible and unknown.Visible and not first.empty.Visible)
nameButton.Activated.fire(); nameButton.Activated.fire()
assert(wolf.LayoutOrder < toad.LayoutOrder and toad.LayoutOrder < gremlin.LayoutOrder)
assert(sortKey=="name" and descending)
local species={nameEn="",key="monster_0001",levels={{level=10},{level=2},{level=4}}}
assert(minimumLevel(species)==2 and species.levels[1].level==10)
assert(speciesName(species)=="monster_0001" and minimumLevel({levels={}})==nil)
query("toad")
local section2, add2, finish2, update2=pickerControls()
local choices=section2("Legacy")
local second=line(content,"TextButton","Toad",32)
add2(choices,second,"Toad",1,"toad"); finish2(choices); update2()
assert(second.Visible and searchText=="toad" and descending)
'''
        with tempfile.TemporaryDirectory() as temp:
            script = Path(temp) / 'picker.lua'
            script.write_text(helpers + doubles + picker + assertions, encoding='utf8')
            subprocess.run([lua, str(script)], check=True, timeout=10)
