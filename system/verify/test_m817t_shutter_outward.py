"""M817t: outward shutter defaults, per-socket tuning and independent triggers."""
from copy import deepcopy
from pathlib import Path
import shutil, subprocess, sys, tempfile, unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from socket_volume_store import validate, SocketVolumeStore


def box():
    return {'frame':[0,0,0,1,0,0,0,1,0,0,0,1], 'size':[3,4,5]}

class ShutterMotion(unittest.TestCase):
    def test_default_directions_and_door_unmodified(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua engine not installed')
        source=(ROOT/'src/shared/world/HouseHingeRig.luau').read_text('utf-8')
        section=source.split('function Rig.Settings(house, name)',1)[1].split('function Rig.BindHouse',1)[0]
        code='''local Rig={Door='door_01_hinge_socket'}
local Registry={real_estate={house_level2_01={sockets={}}}}
local Contract={IsShutter=function(n)return n:match('^window_%d%d_shutter_0[12]_socket$')~=nil end}
local house={GetAttribute=function(_,n)return 'house_level2_01' end}
function Rig.Settings(house,name)'''+section+'''
local door=Rig.Settings(house,Rig.Door)
assert(math.abs(door-math.rad(90))<1e-8)
local left,duration=Rig.Settings(house,'window_01_shutter_01_socket')
local right=Rig.Settings(house,'window_01_shutter_02_socket')
assert(math.abs(left-math.rad(-135))<1e-8 and math.abs(right-math.rad(135))<1e-8)
assert(duration==.42)
Registry.real_estate.house_level2_01.sockets.window_01_shutter_01_socket={motion={openDegrees=-158,seconds=.32}}
left,duration=Rig.Settings(house,'window_01_shutter_01_socket')
assert(math.abs(left-math.rad(-158))<1e-8 and duration==.32)
assert(math.abs(Rig.Settings(house,'window_01_shutter_02_socket')-math.rad(135))<1e-8)
print('M817t directions and per-socket overrides PASS')
'''
        code=code.replace('local degrees = if name == Rig.Door then 90 elseif name:match("_01_socket$") then -135 else 135','local degrees = (name == Rig.Door and 90 or (name:match("_01_socket$") and -135 or 135))')
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'hinge.lua';p.write_text(code,encoding='utf-8')
            subprocess.run([lua,str(p)],check=True,capture_output=True,text=True,timeout=10)

    def test_no_shared_cooldown_between_shutters(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua:self.skipTest('Lua engine not installed')
        source=(ROOT/'src/server/world/HouseSocketService.luau').read_text('utf-8')
        chunk='    local now = os.clock()'+source.split('    local now = os.clock()',1)[1].split('    if definition.role == "door" then',1)[0]
        chunk=chunk.replace('local current: InteractionCooldown','local current')
        code='''local now=100
local os={clock=function()return now end}
local cooldown={}
local INTERACTION_COOLDOWN=.45
local house={}
local player={}
local function accepts(role,name)
  local definition={role=role}
  local doorAction=nil
'''+chunk+'''  return true
end
assert(accepts('door','door_01_hinge_socket'))
now=100.01
assert(not accepts('door','door_01_hinge_socket'))
assert(accepts('shutter','window_01_shutter_01_socket'))
now=100.02
assert(accepts('shutter','window_01_shutter_02_socket'))
assert(not accepts('door','door_01_hinge_socket'))
now=100.5
assert(accepts('door','door_01_hinge_socket'))
print('M817t simultaneous independent shutter requests PASS')
'''
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'cooldown.lua';p.write_text(code,encoding='utf-8')
            subprocess.run([lua,str(p)],check=True,capture_output=True,text=True,timeout=10)
        hinge=(ROOT/'src/server/world/HouseHingeService.luau').read_text('utf-8')
        self.assertIn('if item.token then return false,"hinge is already moving" end',hinge)

    def test_motion_fields_validate_and_registry_roundtrip(self):
        sockets={}
        for side,angle in [(1,-135),(2,135)]:
            name=f'window_01_shutter_{side:02d}_socket'
            sockets[name]={'anchor':name,'group':'House','use':box(),'aim':box(),
                'motion':{'openDegrees':angle,'seconds':.42}}
        document={'groups':{'House':{'anchor':'$root','volume':box()}},'sockets':sockets}
        checked=validate('real_estate',document)
        self.assertEqual(checked['sockets']['window_01_shutter_01_socket']['motion']['openDegrees'],-135)
        self.assertEqual(checked['sockets']['window_01_shutter_02_socket']['motion']['openDegrees'],135)
        changed=deepcopy(checked)
        changed['sockets']['window_01_shutter_02_socket']['motion']['openDegrees']=175
        self.assertEqual(checked['sockets']['window_01_shutter_02_socket']['motion']['openDegrees'],135)
        registry=SocketVolumeStore._compiled({'revision':43,'records':{'real_estate':{'house_level2_01':changed},'location_assets':{}}})
        self.assertIn('"openDegrees"]=-135.0',registry)
        self.assertIn('"openDegrees"]=175',registry)
        for invalid in [0,-181,181]:
            row=deepcopy(changed)
            row['sockets']['window_01_shutter_01_socket']['motion']['openDegrees']=invalid
            with self.assertRaises(ValueError):validate('real_estate',row)

    def test_browser_two_independent_angle_forms_and_save(self):
        try:
            from playwright.sync_api import sync_playwright
        except ImportError:
            self.skipTest('Playwright unavailable')
        html='''<main>
<div id="socket-settings-panel"></div><div id="socket-assets-panel"></div>
<button id="socket-nav-real_estate"></button><button id="socket-nav-location_assets"></button>
<button id="socket-nav-settings"></button><button id="socket-refresh"></button>
<select id="socket-asset-select"></select><div id="socket-asset-status"></div>
<div id="socket-asset-records"></div></main>'''
        asset={'slug':'house_level2_01','allowed':['window_01_shutter_01_socket','window_01_shutter_02_socket'],
              'expected':['window_01_shutter_01_socket','window_01_shutter_02_socket'],'issues':[],'sourceKnown':True,'registered':True}
        record={'groups':{},'sockets':{}}
        for side in [1,2]:
            name=f'window_01_shutter_{side:02d}_socket'
            record['sockets'][name]={'anchor':name,'group':'$plot','use':box(),'aim':box()}
        snapshot={'revision':42,'plotGroup':'$plot','records':{'real_estate':{'house_level2_01':record},'location_assets':{}},
                  'types':{'real_estate':{s:'Window 01 · Shutter '+s[-9:-7] for s in record['sockets']},'location_assets':{}},
                  'assets':{'real_estate':[asset],'location_assets':[]}}
        tuning={'settings':{'HouseAttachmentScales':{}},'attachmentScaleLimits':[0.05,10]}
        import json
        with sync_playwright() as pw:
            try:browser=pw.chromium.launch(headless=True,executable_path='/usr/bin/chromium' if Path('/usr/bin/chromium').exists() else None)
            except Exception:self.skipTest('Chromium unavailable')
            try:
                page=browser.new_page()
                page.set_content(html)
                page.evaluate('''(args)=>{
                    window.$=(id)=>document.getElementById(id);
                    window.toast=()=>{};window.game1OptionsLoad=()=>{};
                    window.fixture=args.data;window.calls=[];
                    window.request=async(url,options)=>{
                        if(url==='/api/mechanics/fireplace-settings')return args.tuning;
                        if(url==='/api/socket-volumes'&&!options)return JSON.parse(JSON.stringify(window.fixture));
                        const body=JSON.parse(options.body);window.calls.push(body);
                        window.fixture.records[body.domain][body.slug]=body.record;
                        window.fixture.revision+=1;
                        return JSON.parse(JSON.stringify(window.fixture));
                    }
                }''',{'data':snapshot,'tuning':tuning})
                page.add_script_tag(path=str(ROOT/'system/control-center/static/socket-volumes.js'))
                page.evaluate('window.game1SocketsLoad()')
                forms=page.locator('.socket-shutter-row form')
                self.assertEqual(forms.count(),2)
                self.assertEqual([forms.nth(i).locator('input[name="openDegrees"]').input_value() for i in range(2)],['-135','135'])
                forms.nth(1).locator('input[name="openDegrees"]').fill('165')
                forms.nth(1).locator('button').click()
                page.wait_for_function('window.calls.length===1')
                called=page.evaluate('window.calls[0]')
                self.assertEqual(called['record']['sockets']['window_01_shutter_02_socket']['motion']['openDegrees'],165)
                self.assertNotIn('motion',called['record']['sockets']['window_01_shutter_01_socket'])
                page.wait_for_function('document.querySelectorAll(".socket-shutter-row form").length===2')
                self.assertEqual(page.locator('.socket-shutter-row form').nth(1).locator('input[name="openDegrees"]').input_value(),'165')
            finally:browser.close()

    def test_ui_editing_uses_existing_api_not_new_manifest(self):
        js=(ROOT/'system/control-center/static/socket-volumes.js').read_text('utf-8')
        self.assertIn("card('Shutter opening'",js)
        self.assertIn("key.endsWith('_01_socket')?-135:135",js)
        self.assertEqual(js.count("candidate.sockets[key].motion="),1)
        self.assertIn("request('/api/socket-volumes'",js)
        self.assertNotIn("Save motion'",js)
        css=(ROOT/'system/control-center/static/asset-manager.css').read_text('utf-8')
        self.assertIn('.socket-shutter-row',css)

if __name__=='__main__':unittest.main()
