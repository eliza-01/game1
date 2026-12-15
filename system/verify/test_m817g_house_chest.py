"""M817g: shared lock/dispatch, actual chest modules under Lua doubles, options/UI."""
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import urlparse
import json
import re
import shutil
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'system/control-center'))
from options_store import OptionsStore, normalize_asset_mechanics
from mechanics.catalog import snapshot, permitted_source
from socket_volume_store import TYPES
from api.mechanics import route as mechanics_route


def read(path):
    return (ROOT/path).read_text(encoding='utf-8')


def untyped_lock():
    code=read('src/server/world/HousePadlockService.luau')
    code=code.replace('local RunService = game:GetService("RunService")', 'local RunService = {IsStudio=function() return true end}')
    return re.sub(r': (?:Model|Player|boolean|string\?|\(boolean, string\))', '', code).replace('typeof(', 'type(')


class HouseChestM817g(unittest.TestCase):
    def test_options_upgrade_validation_and_generated_runtime(self):
        defaults={'openDegrees':55.0,'openSeconds':0.4,'closeSeconds':0.4,'reverse':False}
        self.assertEqual(normalize_asset_mechanics({})['chest_01'], defaults)
        for row in ({'openDegrees':0},{'openDegrees':181},{'openDegrees':True},
                    {'openSeconds':0},{'closeSeconds':11},{'reverse':1},
                    {'openDegrees':float('nan')},{'closeSeconds':float('inf')},{'axis':'X'}):
            with self.subTest(row=row), self.assertRaises(ValueError):
                normalize_asset_mechanics({'chest_01':row})
        with TemporaryDirectory() as tmp:
            store=OptionsStore(Path(tmp))
            old=store.update({'assetMechanics':{'gates_01':{'openSeconds':2.5,'reverse':True},'grass_02':{'windDegrees':15}}})
            old['assetMechanics'].pop('chest_01')
            store.manifest_path.write_text(json.dumps(old),encoding='utf-8')
            store=OptionsStore(Path(tmp)); upgraded=store.snapshot(); other=deepcopy(upgraded)
            self.assertEqual(other['assetMechanics'].pop('chest_01'),defaults)
            self.assertEqual(other,old)
            saved=store.update({'assetMechanics':{'chest_01':{'openDegrees':70,'closeSeconds':0.8,'reverse':True}}})
            self.assertEqual(saved['assetMechanics']['gates_01'],old['assetMechanics']['gates_01'])
            self.assertEqual(saved['assetMechanics']['grass_02'],old['assetMechanics']['grass_02'])
            self.assertEqual(OptionsStore(Path(tmp)).snapshot(),saved)
            self.assertIn('openDegrees = 70',store.registry_path.read_text(encoding='utf-8'))
        actual=json.loads(read('assets/manifests/options.json'))['assetMechanics']
        self.assertEqual(normalize_asset_mechanics(actual),actual)
        self.assertIn('chest_01 = table.freeze({',read('src/shared/GameOptionsRegistry.luau'))

    def test_contract_uses_house_socket_only_and_reuses_mount(self):
        server=read('src/server/world/HouseSocketService.luau')
        chest=read('src/server/world/HouseChestService.luau')
        mount=read('src/server/world/HouseSocketAssetMount.luau')
        client=read('src/client/world/HouseHingeVisualController.luau')
        rig=read('src/shared/world/HouseChestRig.luau')
        self.assertIn('chest_01_socket',TYPES['real_estate'])
        for internal in ('chest_01_hinge_socket','chest_01_padlock_socket'):
            self.assertIn(internal,rig)
            self.assertNotIn(internal,TYPES['real_estate'])
            self.assertNotIn(internal,read('src/shared/world/HouseSocketContract.luau'))
        self.assertNotIn('Game1ChestPlaceholder',read('src/server/world/HouseSocketEffects.luau'))
        self.assertNotIn('definition.placeholder',server)
        self.assertIn('Chest.Register(house, socket',server)
        self.assertLess(server.index('Volumes.Allows(house,name,pos,origin,direction)'),server.index('Chest.Interact(house, player, doorAction)'))
        self.assertIn('previous.unlockedSocket == name',server)
        self.assertIn('Chest.Unregister(house)',server)
        self.assertIn('Mount.Spawn, SLUG, nil, socket',chest)
        self.assertIn('chest_01 = true',mount)
        self.assertNotIn('CloneAtSocket', mount)
        self.assertIn('parent: Instance?', mount)
        self.assertIn('SpawnOrientation.Upright(socketFrame, fromBone, 0)', mount)
        self.assertLess(chest.index('Mount.Spawn, SLUG, nil, socket'), chest.index('pcall(Rig.Bind, model)'))
        self.assertLess(chest.index('pcall(Rig.Bind, model)'), chest.index('model.Parent = house'))
        self.assertIn('Padlock.Toggle(house, player, true, open, entry.moving, LOCK)',chest)
        self.assertIn('Visuals.SetAttached(entry.model',chest)
        self.assertNotIn('Instance.new(',chest)
        self.assertNotIn('RemoteEvent',chest+client)
        self.assertNotIn('Heartbeat',chest+client)
        self.assertIn('frameConnection:Disconnect()',client)
        self.assertIn('GetInstanceRemovedSignal(tag)',client)
        self.assertIn('ModelStreamingMode.Atomic',chest)
        self.assertIn('HouseHingeVisualController',read('src/client/init.client.luau'))
        self.assertIn('Chest.Actions(house)',server)
        self.assertIn('if definition.interact and authored and authored.sockets[definition.name]', read('src/server/world/HouseSocketService.luau'))
        card=next(i for i in snapshot()['domains'][0]['items'] if i['id']=='chest')
        for source in card['sources']:
            self.assertTrue((ROOT/source['path']).is_file())
            self.assertEqual(permitted_source('chest',source['id'])[0],source['path'])
        self.assertEqual(mechanics_route(urlparse('/api/mechanics/source?item=chest&source=chest-service'))[0],200)

    def test_actual_lua_rig_and_chest_lifecycle(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Lua unavailable; native Roblox remains NOT_RUN')
        rig=read('src/shared/world/HouseChestRig.luau')
        # Narrow, explicit Luau syntax adaptations; retain actual functions/control flow.
        shared=read('src/shared/world/HouseHingeRig.luau').split('function Rig.Apply',1)[1]
        shared='local Hinge=(function() local Rig={}\nfunction Rig.Apply'+shared+'\nend)()'
        rig=rig.replace('local Hinge = require(script.Parent:WaitForChild("HouseHingeRig"))',shared)
        rig=re.sub(r'^export type .*\n','',rig,flags=re.M)
        rig=rig.replace('local node: Instance?','local node').replace('local joints: {Joint}','local joints').replace('local lock: Attachment?','local lock').replace('local hingeFrame: CFrame?','local hingeFrame').replace(': {[BasePart]: boolean}','')
        rig=re.sub(r': (?:Instance|CFrame|Model|Binding|number|BasePart\?|boolean|\(Binding\?, string\?\)|\(number, boolean\))','',rig)
        rig=rig.replace('in model:GetDescendants() do','in ipairs(model:GetDescendants()) do').replace('in binding.joints do','in ipairs(binding.joints) do')
        rig=rig.replace('if opening then openSeconds else closeSeconds','opening and openSeconds or closeSeconds').replace('(if opening then smooth else 1 - smooth)','(opening and smooth or 1 - smooth)')
        service=read('src/server/world/HouseChestService.luau').split('local Service = {}',1)[1]
        service='local Service = {}'+service
        service=re.sub(r'^type Entry = .*\n','',service,flags=re.M)
        service=service.replace('local entries: {[Model]: Entry}','local entries').replace('local warned: {[string]: boolean}','local warned').replace('local entry: Entry','local entry')
        service=re.sub(r': (?:Model|Attachment|Player|Entry\?|Entry|any|string|\(\) -> \(\)|\(boolean, string\))','',service)
        service=service.replace('if bound then reason else binding','bound and reason or binding').replace('if open then Workspace:GetServerTimeNow() - Settings.openSeconds - 1 else 0','open and (Workspace:GetServerTimeNow() - Settings.openSeconds - 1) or 0').replace('if targetOpen then now else -now','targetOpen and now or -now').replace('if targetOpen then Settings.openSeconds else Settings.closeSeconds','targetOpen and Settings.openSeconds or Settings.closeSeconds')
        program='''table.freeze=function(t)return t end
math.clamp=function(x,l,h)return math.max(l,math.min(h,x)) end
typeof=type
local function signal()
 local s={handlers={}}
 function s:Connect(fn)self.handlers[fn]=true;return {Disconnect=function()self.handlers[fn]=nil end}end
 function s:Fire(...)for fn in pairs(self.handlers)do fn(...)end end
 return s
end
local function obj(kind,parent,name)
 local o={kind=kind,attrs={},Parent=parent,Name=name,AncestryChanged=signal()}
 function o:IsA(k)return k==self.kind or (self.kind=="Bone" and k=="Attachment") or (self.kind=="MeshPart" and k=="BasePart")end
 function o:GetAttribute(k)return self.attrs[k]end
 function o:SetAttribute(k,v)self.attrs[k]=v end
 function o:IsDescendantOf(root)local n=self.Parent;while n do if n==root then return true end;n=n.Parent end;return false end
 function o:Destroy()self.Parent=nil;self.destroyed=true;self.AncestryChanged:Fire()end
 return o
end
local vecmt={__sub=function(a,b)return {Magnitude=math.abs(a.x-b.x)}end}
local function frame(x,id)
 local v={Dot=function()return 1 end}
 return {Position=setmetatable({x=x},vecmt),LookVector=v,UpVector=v,VectorToObjectSpace=function(_,axis)assert(axis=="width");return id end}
end
CFrame={fromAxisAngle=function(axis,angle)return {axis=axis,angle=angle}end}
local function chestModel(bad)
 local model=obj("Model");local carrier=obj("MeshPart",model,"rig_carrier");local wood=obj("MeshPart",model,"wood");local metal=obj("MeshPart",model,"metal")
 model.PrimaryPart=carrier
 function model:GetPivot()return {RightVector="width"}end
 local a=obj("Bone",carrier,"chest_01_hinge_socket");a.WorldCFrame=frame(0,"carrier-axis")
 local b=obj("Bone",wood,"chest_01_hinge_socket");b.WorldCFrame=frame(0,"wood-axis")
 local c=obj("Bone",metal,"chest_01_hinge_socket");c.WorldCFrame=frame(bad=="hinge" and 1 or 0,"metal-axis")
 local l=obj("Bone",wood,"chest_01_padlock_socket");l.WorldCFrame=frame(3,"lock-wood")
 local lc=obj("Bone",carrier,"chest_01_padlock_socket");lc.WorldCFrame=frame(bad=="lock" and 4 or 3,"lock-carrier")
 model.parts={wood,carrier,metal,a,b,c,l,lc}
 if bad=="missing" then model.parts={wood,carrier,metal,a,b,c}end
 if bad=="duplicate" then local d=obj("Bone",wood,"chest_01_hinge_socket");d.WorldCFrame=frame(0,"bad");table.insert(model.parts,d)end
 function model:GetDescendants()return self.parts end
 return model,a,b,c,lc
end
local Rig=(function()
'''+rig+'''\nend)()
local Padlock=(function()
'''+untyped_lock()+'''\nend)()
local Policy=assert(loadfile(arg[1]))()
local m,a,b,c,lc=chestModel();local binding=assert(Rig.Bind(m));assert(#binding.joints==3 and binding.lock==lc)
Rig.Apply(binding,math.rad(55));assert(a.Transform.axis=="carrier-axis" and b.Transform.axis=="wood-axis" and c.Transform.axis=="metal-axis");assert(a.Transform.angle==math.rad(55))
for _,bad in ipairs({"hinge","lock","missing","duplicate"})do assert(not Rig.Bind(chestModel(bad)),bad)end
local function fraction(tr,now,value,moving)
 local f,active=Rig.Fraction(tr,now,.4,.6);assert(math.abs(f-value)<1e-8 and active==moving,tostring(f).." "..tostring(active))
end
fraction(0,100,0,false);fraction(100,100,0,true);fraction(100,100.2,.5,true);fraction(100,100.41,1,false)
fraction(-100,100,1,true);fraction(-100,100.3,.5,true);fraction(-100,100.61,0,false);fraction(100,120,1,false)
local Workspace={now=100,GetServerTimeNow=function(self)return self.now end}
local Registry={assets={}}
local Settings={openSeconds=.4,closeSeconds=.6,openDegrees=55,reverse=false}
local Enum={ModelStreamingMode={Atomic="Atomic"}}
local CollectionService={AddTag=function(_,model,tag)model.tag=tag end}
local loads,model,bad=0,nil,nil
local Mount={Spawn=function(slug,parent,socket)assert(slug=="chest_01" and parent==nil and socket.Parent~=nil);loads=loads+1;model=chestModel(bad);return model end}
local Visuals={SetAttached=function(root,sockets,locked,names)assert(root.kind=="Model" and #names==1 and names[1]==Rig.LockName and sockets[names[1]]);root.visual=locked end,Clear=function(root)root.visual=nil end}
local warnings=0;local function warn(_)warnings=warnings+1 end
local deferred,delayed={},{}
local task={defer=function(fn)table.insert(deferred,fn)end,delay=function(sec,fn)table.insert(delayed,{sec,fn})end}
local function flush()local q=deferred;deferred={};for _,fn in ipairs(q)do fn()end end
local function finish(sec)local q=delayed;delayed={};for _,item in ipairs(q)do assert(item[1]==sec);item[2]()end end
local Chest=(function()
'''+service+'''\nend)()
local h=obj("Model",Workspace);local socket=obj("Bone",h);local p=obj("Player");local callbacks=0
local function changed()callbacks=callbacks+1 end
local function action(key,house)local e,f=Chest.Actions(house or h);if key=="E" then return e else return f end end
local function invoke(key,house)return Chest.Interact(house or h,p,action(key,house))end
Padlock.Ensure(h,true,false)
Chest.Register(h,socket,changed);assert(loads==0 and not action("E") and socket.attrs.Game1ChestStatus:find("not registered"));Chest.Unregister(h)
Registry.assets.chest_01={status="PUBLISHED"};bad="missing";Chest.Register(h,socket,changed);flush();assert(not action("E") and model.destroyed and socket.attrs.Game1ChestStatus:find("invalid"));Chest.Unregister(h)
bad=nil;Chest.Register(h,socket,changed);assert(not action("E") and socket.attrs.Game1ChestStatus=="loading");flush()
assert(socket.attrs.Game1ChestStatus=="ready" and model.tag==Rig.Tag and model.ModelStreamingMode=="Atomic" and model.visual==true)
assert(action("E").icon=="LockOpen" and not action("F"));assert(Padlock.IsAttached(h,true))
Padlock.SetTestKey(p,false);assert(not invoke("E") and model.visual==true)
Padlock.SetTestKey(p,true);assert(invoke("E") and model.visual==false and Padlock.IsAttached(h,true))
assert(action("E").opening and action("F").icon=="LockClosed");local stale=action("E");assert(invoke("E"))
assert(h.attrs.Game1ChestOpen and model.attrs[Rig.Transition]==100 and not action("E") and not action("F"));assert(not Chest.Interact(h,p,stale))
finish(.4);assert(action("E").opening==false and not action("F"));assert(not invoke("F"))
Workspace.now=102;assert(invoke("E"));assert(model.attrs[Rig.Transition]==-102);assert(not action("F"));finish(.6)
assert(invoke("F") and model.visual==true and action("E").icon=="LockOpen" and Padlock.IsAttached(h,true))
-- Opening/lock states survive explicit rebind of the same house; other house is independent.
assert(invoke("E"));Workspace.now=103;assert(invoke("E"));finish(.4);local old=model;Chest.Unregister(h);assert(old.destroyed and old.visual==nil)
Chest.Register(h,socket,changed);flush();assert(h.attrs.Game1ChestOpen and not model.visual and action("E").opening==false)
assert(Rig.Fraction(model.attrs[Rig.Transition],Workspace.now,.4,.6)==1)
local h2=obj("Model",Workspace);local s2=obj("Bone",h2);Chest.Register(h2,s2,changed);flush();assert(action("E",h2).icon=="LockOpen" and action("E").opening==false)
-- In-flight work is cancelled by unregister. Model removal disables actions immediately.
model.Parent=nil;model.AncestryChanged:Fire();assert(not action("E",h2) and s2.attrs.Game1ChestStatus:find("removed"));Chest.Unregister(h2)
Chest.Register(h2,s2,changed);Chest.Unregister(h2);local before=loads;flush();assert(loads==before)
Chest.Unregister(h);assert(not action("E") and socket.attrs.Game1ChestStatus==nil)
print("M817g actual rig, timestamp, lock policy, server lifecycle and rebind: PASS")
'''
        with TemporaryDirectory() as tmp:
            p=Path(tmp)/'chest.lua';p.write_text(program,encoding='utf-8')
            subprocess.run([lua,str(p),str(ROOT/'src/server/world/HouseDoorActions.luau')],check=True,timeout=15)

    def test_browser_mechanics_settings_real_store(self):
        try: from playwright.sync_api import sync_playwright
        except ImportError: self.skipTest('Playwright unavailable')
        chromium=shutil.which('chromium') or shutil.which('google-chrome')
        with TemporaryDirectory() as tmp, sync_playwright() as pw:
            if not chromium and not Path(pw.chromium.executable_path).exists(): self.skipTest('Chromium unavailable')
            store=OptionsStore(Path(tmp))
            browser=pw.chromium.launch(executable_path=chromium,headless=True,args=['--no-sandbox'])
            try:
                page=browser.new_page();errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
                html='''<!doctype html><meta charset="utf-8"><div id="mechanics-view"><button id="mechanics-refresh">Refresh</button><input id="mechanics-search"><div id="mechanics-status"></div><div id="mechanics-domains"></div><div id="mechanics-domain-title"></div><div id="mechanics-domain-description"></div><div id="mechanics-result-count"></div><div id="mechanics-list"></div></div><script src="/mechanics.js"></script>'''
                def bridge(path,options=None):
                    if path=='/api/mechanics': return [200,snapshot()]
                    if path=='/api/options':
                        try: return [200,store.update(json.loads(options['body'])) if options and options.get('method')=='POST' else store.snapshot()]
                        except ValueError as e:return [400,{'error':str(e)}]
                    return [404,{'error':'not found'}]
                page.set_content(html.split('<script')[0]);page.expose_function('bridge',bridge)
                page.evaluate("""()=>{window.fetch=async(path,options)=>{const [status,data]=await bridge(path,options);return {ok:status<400,status,json:async()=>data}}}""")
                page.add_script_tag(path=str(ROOT/'system/control-center/static/mechanics.js'));page.evaluate('window.game1MechanicsLoad()')
                card=page.locator('[data-id="chest"]');card.locator('summary').click();field=card.locator('input[name="openDegrees"]');field.wait_for();self.assertEqual(field.input_value(),'55')
                field.fill('65');card.locator('input[name="closeSeconds"]').fill('0.8');card.locator('input[name="reverse"]').check()
                card.locator('button[type="submit"]').click()
                page.wait_for_function("!document.querySelector('[data-id=chest] button[type=submit]').disabled")
                self.assertEqual(store.snapshot()['assetMechanics']['chest_01'],{'openDegrees':65.0,'openSeconds':0.4,'closeSeconds':0.8,'reverse':True})
                page.locator('#mechanics-refresh').click();card.locator('summary').click();field.wait_for();self.assertEqual(field.input_value(),'65');self.assertEqual(errors,[])
            finally:browser.close()

if __name__=='__main__':unittest.main()
