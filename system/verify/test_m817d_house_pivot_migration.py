"""M817d: calibrated one-shot conversion via existing Bind/export contract."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center/migrations'))
import m817d_rebase_house_placement as migration

I = migration.IDENTITY
SLUG = migration.SLUG
OLD = [0.,-7.,0.,1.,0.,0.,0.,0.,-1.,0.,1.,0.]
TURN = [0.,-13.,0.,1.,0.,0.,0.,0.,1.,0.,-1.,0.]


def shifted(x,y,z,rotation=None):
    return [x,y,z]+(I[3:] if rotation is None else rotation)


class HousePivotMigration(unittest.TestCase):
    def setUp(self):
        temp=TemporaryDirectory();self.addCleanup(temp.cleanup)
        self.root=Path(temp.name)
        (self.root/'.control-center').mkdir()
        manifests=self.root/'assets/manifests';manifests.mkdir(parents=True)
        self.manifest=manifests/'real-estate.json'
        self.house={'slug':SLUG,'skeleton':{'primaryPart':'rig_carrier','meshes':[{'name':'house','authoredPlacement':{'version':3}}]},
                    'publicationCurrent':{'model':True,'house':True},'model_sha256':'test','model_asset_id':'123',
                    'revision':9,'rigAssets':{'house':{'assetId':'456'},'rig_carrier':{'assetId':'123'}}}
        self.manifest.write_text(json.dumps({'items':[self.house]}),encoding='utf-8')
        self.store=migration.RealEstatePlacementStore(self.root,None)
        for n in range(1,41):
            rot=I[3:] if n%2 else [0,0,1,0,1,0,-1,0,0]
            self.bind(n,shifted(n,3,7,rot),OLD,scale=1. if n!=2 else 2.)
        self.bind(1,shifted(99,0,0),I,slug='house_level5_01')
        self.before=self.read()
        self.assertEqual(migration.prepare(self.root,1),40)

    def read(self):
        with migration.connect(self.store.db) as db:
            return migration.rows(db)

    def bind(self,n,local,anchor,scale=1.,slug=SLUG):
        plot=shifted(300+n,12,100,[0,0,-1,0,1,0,1,0,0])
        world=migration.mul(plot,local)
        return self.store.bind(slug,n,{'schemaVersion':2,'houseSlug':slug,'plotIndex':n,
            'plotVolume':f'plot_{n:02d}_volume','localCFrame':local,'worldCFrame':world,
            'plotCFrame':plot,'houseAnchorLocalCFrame':anchor,
            'houseAnchorWorldCFrame':migration.mul(world,anchor),'scale':scale})

    def calibrate(self):
        old=migration.frame(self.before[SLUG,1],'local_cframe_json')
        return self.bind(1,migration.mul(old,TURN),I)

    def test_roundtrip_scale_yaw_and_export(self):
        reference=self.calibrate();self.assertEqual(migration.apply(self.root),39)
        after=self.read()
        self.assertEqual(after['house_level5_01',1],self.before['house_level5_01',1])
        self.assertEqual(self.store.get(SLUG,1),reference)
        d=migration.derive(self.before[SLUG,1],after[SLUG,1])
        for n in range(1,41):
            key=SLUG,n;row=after[key];old=self.before[key]
            self.assertEqual(row['model_scale'],old['model_scale'])
            self.assertEqual(row['revision'],old['revision']+1)
            self.assertEqual(row['plot_cframe_json'],old['plot_cframe_json'])
            self.assertEqual(row['anchored'],old['anchored'])
            self.assertTrue(migration.near(migration.frame(row,'house_anchor_local_cframe_json'),I))
            # Independently recover normalized anchor-to-new-root transform.
            relative=migration.mul(migration.inv(migration.old_anchor(old)),migration.frame(row,'local_cframe_json'))
            self.assertTrue(migration.near([v/row['model_scale'] for v in relative[:3]]+relative[3:],d))
            world=migration.mul(migration.frame(row,'plot_cframe_json'),migration.frame(row,'local_cframe_json'))
            self.assertTrue(migration.near(world,migration.frame(row,'world_cframe_json')))
        manifest=json.loads((self.root/'assets/manifests/real-estate-placements.json').read_text())
        self.assertEqual(manifest,self.store.snapshot())
        self.assertEqual(migration.apply(self.root),0)
        self.assertEqual(after,self.read())

    def test_requires_fresh_reference(self):
        with self.assertRaisesRegex(ValueError,'needs a fresh Bind'):
            migration.apply(self.root)
        self.assertEqual(self.before,self.read())

    def test_rejects_sideways_reference(self):
        self.bind(1,migration.frame(self.before[SLUG,1],'local_cframe_json'),I)
        after=self.read()
        with self.assertRaisesRegex(ValueError,'about 90'):
            migration.apply(self.root)
        self.assertEqual(after,self.read())

    def test_no_overwrite_after_concurrent_edit(self):
        self.calibrate();self.bind(2,shifted(4,5,6),I,scale=2.)
        after=self.read()
        with self.assertRaisesRegex(ValueError,'Binding changed'):
            migration.apply(self.root)
        self.assertEqual(after,self.read())

    def test_publication_change_refused(self):
        self.calibrate();self.house['revision']+=1
        self.manifest.write_text(json.dumps({'items':[self.house]}),encoding='utf-8')
        after=self.read()
        with self.assertRaisesRegex(ValueError,'publication changed'):
            migration.apply(self.root)
        self.assertEqual(after,self.read())

    def test_backup_cannot_be_overwritten(self):
        with self.assertRaisesRegex(ValueError,'already exists'):
            migration.prepare(self.root,1)
        self.assertEqual(self.before,self.read())
