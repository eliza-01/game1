"""M817o: reuse the M817d migration for the remaining old house pivots."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center/migrations'))
import m817d_rebase_house_placement as m

I = m.IDENTITY
OLD = [1.,-10.,2.,1.,0.,0.,0.,0.,-1.,0.,1.,0.]
TURN = [2.,-12.,3.,1.,0.,0.,0.,0.,-1.,0.,1.,0.]
YAW = [0.,0.,0.,0.,0.,1.,0.,1.,0.,-1.,0.,0.]
SLUG = 'house_level3_01'


class HousePivotCohorts(unittest.TestCase):
    def setUp(self):
        temp=TemporaryDirectory();self.addCleanup(temp.cleanup)
        self.root=Path(temp.name)
        (self.root/'.control-center').mkdir()
        manifests=self.root/'assets/manifests';manifests.mkdir(parents=True)
        self.manifest=manifests/'real-estate.json'
        self.houses=[{'slug':f'house_level{n}_01','skeleton':{'primaryPart':'rig_carrier','meshes':[{'name':'walls','authoredPlacement':{'version':3}}]},
                    'publicationCurrent':{'model':True,'walls':False},'model_sha256':'test','model_asset_id':str(n),
                    'revision':9,'rigAssets':{'walls':{'assetId':'456'},'rig_carrier':{'assetId':str(n)}}} for n in range(1,6)]
        self.write_manifest()
        self.store=m.RealEstatePlacementStore(self.root,None)
        for n in range(1,6):
            for i in range(1,6):
                self.bind(f'house_level{n}_01',i,OLD if i<3 else I,scale=2. if i in (2,4) else 1.)
        # Old L3 root-only captures are a distinct cohort, one modern row untouched.
        with m.connect(self.store.db) as db:
            db.execute('UPDATE real_estate_placements SET house_anchor_local_cframe_json=NULL WHERE house_slug=? AND plot_index IN (3,4)',(SLUG,))
        self.store.export()
        self.before=self.read()

    def write_manifest(self):
        self.manifest.write_text(json.dumps({'items':self.houses}),encoding='utf-8')

    def read(self):
        with m.connect(self.store.db) as db:
            return m.rows(db)

    def bind(self,slug,n,anchor,scale=1.,local=None):
        plot = [300.+n,10.,20.]+YAW[3:]
        if local is None: local = [float(n),2.,3.]+(YAW[3:] if n%2==0 else I[3:])
        world=m.mul(plot,local)
        return self.store.bind(slug,n,{'schemaVersion':2,'houseSlug':slug,'plotIndex':n,
            'plotVolume':f'plot_{n:02d}_volume','localCFrame':local,'worldCFrame':world,
            'plotCFrame':plot,'houseAnchorLocalCFrame':anchor,
            'houseAnchorWorldCFrame':m.mul(world,anchor),'scale':scale})

    def calibrate(self,slug,n,turn=TURN):
        old=self.before[slug,n]
        return self.bind(slug,n,I,scale=old['model_scale'],local=m.mul(m.frame(old,'local_cframe_json'),turn))

    def test_two_cohorts_and_other_levels_untouched(self):
        self.assertEqual(m.prepare(self.root,slug=SLUG),4)
        plan=json.loads(m.paths(self.root,SLUG)[3].read_text())
        self.assertEqual(plan['referencePlots'],{'mesh':1,'root':3})
        refs={n:self.calibrate(SLUG,n) for n in (1,3)}
        # Other houses can be calibrated in parallel without overwriting them.
        self.calibrate('house_level2_01',1)
        preapply=self.read()
        self.assertEqual(m.apply(self.root,SLUG),2)
        after=self.read()
        for k,r in after.items():
            if k not in [(SLUG,2),(SLUG,4)]: self.assertEqual(r,preapply[k])
        for n,ref in [(2,1),(4,3)]:
            row=after[SLUG,n];old=self.before[SLUG,n]
            self.assertTrue(m.near(m.frame(row,'house_anchor_local_cframe_json'),I))
            self.assertEqual(row['revision'],old['revision']+1)
            self.assertEqual(row['model_scale'],2.)
            delta=m.derive(self.before[SLUG,ref],after[SLUG,ref])
            expected=m.mul(m.old_anchor(old),[v*2 for v in delta[:3]]+delta[3:])
            self.assertTrue(m.near(m.frame(row,'local_cframe_json'),expected))
            self.assertTrue(m.near(m.frame(row,'world_cframe_json'),m.mul(m.frame(row,'plot_cframe_json'),expected)))
        self.assertEqual(m.apply(self.root,SLUG),0)
        self.assertEqual(after,self.read())
        self.assertEqual(json.loads((self.root/'assets/manifests/real-estate-placements.json').read_text()),self.store.snapshot())

    def test_requires_both_references_before_any_write(self):
        m.prepare(self.root,slug=SLUG);self.calibrate(SLUG,1)
        old=self.read()
        with self.assertRaisesRegex(ValueError,'needs a fresh Bind'):m.apply(self.root,SLUG)
        self.assertEqual(old,self.read())

    def test_old_publication_rejected_before_backup(self):
        self.houses[2]['skeleton']['meshes'][0]['authoredPlacement']['version']=2;self.write_manifest()
        with self.assertRaisesRegex(ValueError,'shared pivot v3'):m.prepare(self.root,slug=SLUG)
        self.assertFalse(m.paths(self.root,SLUG)[1].exists())
        self.assertEqual(self.before,self.read())

    def test_modern_house_excluded(self):
        with self.assertRaisesRegex(ValueError,'Unsupported'):m.prepare(self.root,slug='house_level5_01')
        self.assertEqual(self.before,self.read())

    def test_current_binding_not_a_reference(self):
        with self.assertRaisesRegex(ValueError,'legacy binding'):m.prepare(self.root,5,SLUG)

    def test_changes_to_other_target_row_rejected(self):
        m.prepare(self.root,slug=SLUG);self.calibrate(SLUG,1);self.calibrate(SLUG,3);self.calibrate(SLUG,2)
        old=self.read()
        with self.assertRaisesRegex(ValueError,'Binding changed'):m.apply(self.root,SLUG)
        self.assertEqual(old,self.read())

    def test_publication_change_rejected(self):
        m.prepare(self.root,slug=SLUG);self.calibrate(SLUG,1);self.calibrate(SLUG,3)
        self.houses[2]['revision']+=1;self.write_manifest();old=self.read()
        with self.assertRaisesRegex(ValueError,'publication changed'):m.apply(self.root,SLUG)
        self.assertEqual(old,self.read())

    def test_multiple_reference_binds_use_final_capture(self):
        m.prepare(self.root,slug=SLUG)
        self.calibrate(SLUG,1)
        # A second valid capture adjusts height, retaining the original baseline.
        final_turn = [2.,-11.,3.] + TURN[3:]
        final_ref = self.calibrate(SLUG,1,turn=final_turn)
        self.calibrate(SLUG,3)
        self.calibrate(SLUG,3)
        preapply = self.read()
        self.assertEqual(preapply[SLUG,1]['revision'],self.before[SLUG,1]['revision']+2)
        self.assertEqual(m.apply(self.root,SLUG),2)
        after=self.read()
        self.assertEqual(self.store.get(SLUG,1),final_ref)
        for k,r in after.items():
            if k not in [(SLUG,2),(SLUG,4)]: self.assertEqual(r,preapply[k])
        d=m.derive(self.before[SLUG,1],after[SLUG,1])
        expected=m.mul(m.old_anchor(self.before[SLUG,2]),[v*2 for v in d[:3]]+d[3:])
        self.assertTrue(m.near(m.frame(after[SLUG,2],'local_cframe_json'),expected))
        self.assertEqual(m.apply(self.root,SLUG),0)
        self.assertEqual(after,self.read())

    def test_multiple_binds_do_not_bypass_geometry_guard(self):
        m.prepare(self.root,slug=SLUG)
        self.calibrate(SLUG,1);self.calibrate(SLUG,3)
        self.bind(SLUG,1,I,local=m.frame(self.before[SLUG,1],'local_cframe_json'))
        old=self.read()
        with self.assertRaisesRegex(ValueError,'about 90'):m.apply(self.root,SLUG)
        self.assertEqual(old,self.read())

    def test_rebind_after_success_cannot_overwrite_migrated_rows(self):
        m.prepare(self.root,slug=SLUG)
        self.calibrate(SLUG,1);self.calibrate(SLUG,3)
        self.assertEqual(m.apply(self.root,SLUG),2)
        self.calibrate(SLUG,1,turn=[2.,-11.,3.]+TURN[3:])
        old=self.read()
        with self.assertRaisesRegex(ValueError,'Binding changed'):m.apply(self.root,SLUG)
        self.assertEqual(old,self.read())
