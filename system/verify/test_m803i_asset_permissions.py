"""M803i: API payload, partial receipts, exact scope, approval hook and build gate."""
import json
from urllib.parse import urlparse
from unittest.mock import patch
import unittest
import test_m748_sound_timelines as fixture
import test_m795_sound_sections as workspace
from api import sounds, write_world
from services.asset_permissions import AssetPermissions
from services.sound_catalog import SoundCatalog
import opencloud_assets as cloud


class Permissions(unittest.TestCase):
    def setUp(self):
        self.f=fixture.SoundTimelineTest();self.f.setUp();self.addCleanup(self.f.doCleanups)
        self.store=self.f.catalog;self.p=self.store.permissions
        self.deps=dict(sounds=self.store,sound_timelines=self.f.timeline,publication_config=lambda:self.f.config,
                       publication_credentials=lambda:dict(self.f.config,apiKey='test-secret'))
    def write(self,action,data):
        return sounds.write('/api/sounds/'+action,lambda:data,self.deps)
    def configure(self,universe='10775940789',auto=True):
        code,res=self.write('permission-settings',{'universe':universe,'automatic':auto});self.assertEqual(code,200,res);return res
    def grant(self,universe='10775940789'):
        code,res=self.write('permission-grant',{'universe':universe});self.assertEqual(code,200,res);return res
    def test_official_transport_and_validation(self):
        with patch.object(cloud,'_json_http',return_value={'successAssetIds':[7,10]}) as request:
            self.assertEqual(cloud.grant_universe_use('42',['10','7','7'],api_key='secret'),{'successAssetIds':[7,10]})
            req,timeout=request.call_args.args
            self.assertEqual(req.full_url,'https://apis.roblox.com/asset-permissions-api/v1/assets/permissions')
            self.assertEqual(req.get_method(),'PATCH');self.assertEqual(req.get_header('X-api-key'),'secret')
            self.assertEqual(json.loads(req.data),{'subjectType':'Universe','subjectId':'42','action':'Use','requests':[{'assetId':7,'grantToDependencies':False},{'assetId':10,'grantToDependencies':False}]})
        for id_ in ('0','-1','abc','1.2','9223372036854775808'):
            with self.assertRaises(cloud.OpenCloudAssetError):cloud.grant_universe_use(id_,['7'],api_key='secret')
    def test_batch_dedup_partial_retry_and_universe_isolation(self):
        self.f.register();self.f.register(name='alias');self.f.register(value=1);self.f.register(value=2,approve=False)
        self.assertEqual(self.p.settings(),{'universe':'','automatic':False})
        self.configure()
        with patch.object(cloud,'grant_universe_use',return_value={'successAssetIds':[900],'errors':[{'assetId':901,'code':'CannotManageAsset'}]}) as request:
            res=self.grant();self.assertEqual(request.call_args.args,('10775940789',['900','901']))
            self.assertEqual(res['confirmed'],1);self.assertEqual(res['entries']['901']['state'],'failed')
        with patch.object(cloud,'grant_universe_use',return_value={'successAssetIds':[901]}) as request:
            self.assertEqual(self.grant()['confirmed'],2);self.assertEqual(request.call_args.args[1],['901'])
            self.assertEqual(self.grant()['confirmed'],2);self.assertEqual(request.call_count,1)
        self.configure('123',False)
        self.assertEqual(self.p.snapshot(self.store.snapshot(self.f.config)['items'])['confirmed'],0)
        with patch.object(cloud,'grant_universe_use') as request:
            self.assertEqual(self.write('permission-grant',{'universe':'10775940789'})[0],400);request.assert_not_called()
        self.assertEqual(SoundCatalog(self.f.root,self.f.anim).permissions.settings()['universe'],'123')
    def test_batch_limit_and_incomplete_response(self):
        self.configure();ids={str(i) for i in range(1,107)}
        with patch.object(cloud,'grant_universe_use',side_effect=lambda u,ids,**kw:{'successAssetIds':list(map(int,ids[:-1]))}) as request:
            self.p.grant(ids,{'apiKey':'test-secret'},expected_universe='10775940789')
            self.assertEqual([len(c.args[1]) for c in request.call_args_list],[50,50,6])
        records=self.p.receipts('10775940789');self.assertEqual(sum(r['state']=='granted' for r in records.values()),103)
        self.assertEqual(records['50']['state'],'unverified')
        with patch.object(cloud,'grant_universe_use',side_effect=cloud.OpenCloudAssetError('403 test-secret')) as request:
            self.p.grant(ids|{str(i) for i in range(200,300)}, {'apiKey':'test-secret'}, expected_universe='10775940789')
            self.assertEqual(request.call_count,1)
        self.assertNotIn('test-secret',self.p.receipts('10775940789')['50']['detail'])
        with patch.object(cloud,'grant_universe_use',return_value={'successAssetIds':[50],'errors':['bad schema']}):
            self.p.grant({'50'},{'apiKey':'test-secret'},expected_universe='10775940789')
        self.assertEqual(self.p.receipts('10775940789')['50']['state'],'unverified')
    def test_approval_auto_and_failed_grant_independent(self):
        item=self.f.register(approve=False);row=self.store.row(item['id']);self.configure()
        self.store._set(row['sha'],'user:10',state='pending',operation='operations/test')
        with patch.object(cloud,'get_operation',return_value={'done':True,'response':{'assetId':'901','moderationResult':{'moderationState':'Reviewing'}}}),patch.object(cloud,'grant_universe_use') as grant:
            code,res=self.write('refresh',{'id':item['id']});self.assertEqual(code,200,res);grant.assert_not_called()
        with patch.object(cloud,'get_asset',return_value={'moderationResult':{'moderationState':'Approved'}}),patch.object(cloud,'grant_universe_use',side_effect=cloud.OpenCloudAssetError('denied')):
            code,res=self.write('refresh',{'id':item['id']});self.assertEqual(code,200,res);self.assertEqual(res['moderation'],'Approved');self.assertEqual(res['permissions']['confirmed'],0)
        with patch.object(cloud,'get_asset',return_value={'moderationResult':{'moderationState':'Approved'}}),patch.object(cloud,'grant_universe_use',return_value={'successAssetIds':[901]}):
            code,res=self.write('refresh',{'id':item['id']});self.assertEqual(code,200,res);self.assertEqual(res['permissions']['confirmed'],1)
    def test_preflight_and_prepare_recheck(self):
        self.f.register();self.f.save(self.f.marker());self.configure()
        class Build:
            def preflight(self, payload): return {'token':'test'}
            def prepare(self, payload): return {'buildId':'test'}
        deps={**self.deps,'lod_manager':Build()}
        def route(action): return write_world.route('/api/lod-manager/'+action,lambda:{},deps)
        self.assertEqual(route('preflight')[0],400);self.assertEqual(route('prepare')[0],400)
        with patch.object(cloud,'grant_universe_use',return_value={'successAssetIds':[900]}):self.grant()
        self.assertEqual(route('preflight')[1]['audioPermissions']['confirmed'],1)
        self.assertEqual(route('prepare')[1]['audioPermissions']['confirmed'],1)
        self.configure('123',False);self.assertEqual(route('prepare')[0],400)

    def test_effective_fallback_and_runtime_gate(self):
        item=self.f.register();self.f.register(value=1,name='unused');self.f.save(self.f.marker(variant=item['filename']))
        self.configure();ids=set();self.f.timeline.export(audio_ids=ids);self.assertEqual(ids,{'900'})
        with self.assertRaisesRegex(ValueError,'unconfirmed'):self.p.require_runtime(ids)
        with patch.object(cloud,'grant_universe_use',return_value={'successAssetIds':[900]}):self.p.grant(ids,{'apiKey':'test-secret'},expected_universe='10775940789')
        self.assertEqual(self.p.require_runtime(ids)['confirmed'],1)
        # Replacement pending preserves original approved audio and its receipt.
        import base64
        from test_m747_sound_catalog import wav
        old=self.store.row(item['id']);self.store.register(dict(name=old['name'],owner=old['owner'],event=old['event'],variant=old['variant'],sourceFilename=old['filename'],replace={'id':old['id'],'sha':old['sha']},wav=base64.b64encode(wav(value=8)).decode()))
        ids=set();self.f.timeline.export(audio_ids=ids);self.assertEqual(ids,{'900'});self.assertEqual(self.p.require_runtime(ids)['confirmed'],1)
        self.assertIn('900',self.p.catalog_ids(self.store.snapshot(self.f.config)['items']))
        self.store._set(self.store.row(item['id'])['sha'],'user:10',state='published',asset_id='999',moderation='Approved')
        ids=set();self.f.timeline.export(audio_ids=ids);self.assertEqual(ids,{'999'})
        with self.assertRaisesRegex(ValueError,'999'):self.p.require_runtime(ids)


@unittest.skipUnless(workspace.sync_playwright and workspace.shutil.which('chromium'),'Requires Chromium and Playwright')
class PermissionBrowser(unittest.TestCase):
    def test_permissions_controls(self):
        from types import SimpleNamespace
        from api import experience_access
        import test_m795_sound_sections as w
        f=fixture.SoundTimelineTest();f.setUp();self.addCleanup(f.doCleanups)
        for value in range(4): f.register(value=value)
        deps=dict(sounds=f.catalog,publication_config=lambda:f.config,
                  publication_credentials=lambda:dict(f.config,apiKey='test-secret'),
                  location_assets=SimpleNamespace(atlases=SimpleNamespace(catalog=lambda:[])))
        with w.sync_playwright() as pw:
            browser=pw.chromium.launch(executable_path=w.shutil.which('chromium'),args=['--no-sandbox'])
            p=browser.new_page();p.set_default_timeout(10000)
            html=(w.STATIC/'index.html').read_text(encoding='utf-8')
            self.assertNotIn('sounds-permission-panel',html)
            p.set_content('<div id="experience-access-view">'+html.split('<div id="experience-access-view" hidden>',1)[1].split('<div id="atlas-view"',1)[0])
            def request(path,method,body):
                return experience_access.read(path,deps) if method=='GET' else experience_access.write(path,lambda:body,deps)
            p.expose_function('game1TestRequest',request)
            p.evaluate("""() => {window.fetch = async (path,options={})=>{const [status,data]=await game1TestRequest(path,options.method||'GET',options.body?JSON.parse(options.body):null);return {ok:status<300,status,json:async()=>data};}}""")
            p.add_script_tag(path=str(w.STATIC/'experience-access.js'));p.evaluate('game1ExperienceAccessLoad()')
            p.wait_for_function("document.querySelector('#access-summary').textContent.includes('0/4')")
            p.locator('#access-universe').fill('10775940789');p.locator('#access-auto').check();p.on('dialog',lambda dialog:dialog.accept())
            p.locator('#access-save').click();p.wait_for_function("document.querySelector('#access-status').textContent==='Target saved.'")
            p.locator('#access-select').click()
            with patch.object(cloud,'grant_universe_use',side_effect=lambda u,ids,**kw:{'successAssetIds':list(map(int,ids))}):
                p.locator('#access-grant').click();p.wait_for_function("document.querySelector('#access-summary').textContent.includes('4/4')")
            self.assertTrue(p.locator('#access-grant').is_disabled())
            self.assertEqual(f.catalog.permissions.settings()['universe'],'10775940789')
            browser.close()
