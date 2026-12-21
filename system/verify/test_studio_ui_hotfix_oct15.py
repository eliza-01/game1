"""Studio debug dock and Weapon Registry filter regression contracts."""
import shutil
import subprocess
import textwrap
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CLIENT = ROOT / "src/client/dev"
STATIC = ROOT / "system/control-center/static"


class StudioDebugDockTests(unittest.TestCase):
    def test_dock_is_shared_and_windows_are_below_single_button_row(self):
        dock = (CLIENT / "StudioDebugDock.luau").read_text(encoding="utf-8")
        for token in ('TL = 0', 'CS = 1', 'HS = 2', 'local TOP = 8', 'local BUTTON_GAP = 8', 'local WINDOW_TOP = TOP + BUTTON_SIZE + BUTTON_GAP'):
            self.assertIn(token, dock)
        for file, slot in (
            ("TestLoadoutController.luau", 'DEBUG_PANEL_ID'),
            ("CustomScalingDebugController.luau", '"CS"'),
        ):
            content = (CLIENT / file).read_text(encoding="utf-8")
            self.assertIn('StudioDebugDock.ButtonPosition(' + slot + ')', content)
            self.assertIn('StudioDebugDock.WindowPosition(' + slot + ',', content)
            self.assertIn('Game1DebugPanelOpen', content)

    def test_radius_is_centered_with_half_stud_server_authoritative_steps(self):
        content = (CLIENT / "TestLoadoutController.luau").read_text(encoding="utf-8")
        for token in ('radiusBox.TextXAlignment = Enum.TextXAlignment.Center',
                      'bindGeometryInput(radiusBox, radiusMinus, radiusPlus, radiusReset, "Radius", 0.5,',
                      'minus.Activated:Connect', 'plus.Activated:Connect',
                      'changeBy(-step)', 'changeBy(step)',
                      'radiusRemote:InvokeServer(value)', 'applyValue("default")'):
            self.assertIn(token, content)

    @unittest.skipUnless(shutil.which("node"), "Node.js required for DOM behavior test")
    def test_advanced_model_library_filter_persists(self):
        script = textwrap.dedent(r'''
            const fs=require('fs');const vm=require('vm');
            const elements={};const saved={};
            function elem(id){if(!elements[id])elements[id]={_html:'',textContent:'',value:'',children:[],set innerHTML(v){this._html=v;this.children=[]},get innerHTML(){return this._html},
              replaceChildren(...v){this.children=v;},append(v){this.children.push(v);}};return elements[id];}
            function Option(text,value){this.textContent=text;this.value=value}
            const context={window:{},$:elem,Option,esc:x=>String(x),toast:()=>{},request:async()=>({}),
                confirm:()=>false,localStorage:{getItem:key=>saved[key],setItem:(key,value)=>{saved[key]=value}},
                console,document:{createElement:()=>({innerHTML:''})}};
            vm.createContext(context);
            vm.runInContext(fs.readFileSync(process.argv[1],'utf8'),context);
            vm.runInContext("weaponState.data={options:{weaponTypes:['sword','dagger','1hs']},items:[{slug:'z',weapon_type:'sword',name_en:'Zed'},{slug:'a',weapon_type:'dagger',name_en:'Dagger'},{slug:'b',weapon_type:'sword',name_en:'Blade'}]};weaponRenderLibrary();",context);
            const tree=elem('weapon-tree');
            if(tree.children.length!==3||!tree.children[0].innerHTML.includes('Dagger')||
               !tree.children[1].innerHTML.includes('Blade'))throw Error('type/name order wrong');
            const filter=elem('weapon-list-type');filter.value='sword';filter.onchange();
            if(tree.children.length!==2||!tree.children.every(x=>x.innerHTML.includes('sword')))throw Error('wrong type in model rail');
            if(saved['game1.weapon.listType']!=='sword')throw Error('filter not persisted');
            if(elements['weapon-rows'])throw Error('reintroduced duplicate item table');
            console.log('weapons filter / sort DOM contract passed');
        ''')
        result = subprocess.run([shutil.which('node'), '-e', script, str(STATIC / 'weapon-assets.js')],
                                capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
