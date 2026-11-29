"""M675 API, authoring contracts and numeric geometry; native Studio is separate."""
import itertools
import json
import math
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from test_location_place_registry_m240 import FakeAssets, row
from services.place_registry.catalog import build_catalog, validate_report
from services.place_registry.coordinator import LocationPlaceRegistry
from services.place_registry.revisions import PlaceRevisionStore
from services.studio_place_registry_bridge import run_place_registry_bridge

ROOT = Path(__file__).resolve().parents[2]
MODULES = ROOT / 'system/studio-plugin/modules'


def dot(a,b): return sum(x*y for x,y in zip(a,b))
def mul(a,s): return tuple(x*s for x in a)
def sub(a,b): return tuple(x-y for x,y in zip(a,b))
def add(a,b): return tuple(x+y for x,y in zip(a,b))
def mag(a): return math.sqrt(dot(a,a))
def unit(a): return mul(a,1/mag(a))
def cross(a,b): return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])
def scale(a,r): return tuple(x*y for x,y in zip(a,r))


def normalize_axes(axes, dims):
    r=unit(axes[0]); u=unit(sub(axes[1],mul(r,dot(r,axes[1])))); b=cross(r,u)
    target=[mul(v,mag(a)) for a,v in zip(axes,(r,u,b))]
    bound=sum(mag(sub(a,v))*d for a,v,d in zip(axes,target,dims))/2
    return target,bound


def transformed_row():
    return dict(row(), placementId='placement', hasModel=True, canSync=True,
                needsMesh=False, needsStructure=False, needsCollision=True,
                needsTransform=True, transformRatios=[2,1,1], issues=[])


class TransformSyncM675(unittest.TestCase):
    def test_schema_refuses_unverified_transform_and_external_keys(self):
        catalog=build_catalog(FakeAssets())
        report={'schemaVersion':1,'placeId':0,'placements':[transformed_row()]}
        self.assertEqual(validate_report(report,catalog)[0]['transformRatios'],[2,1,1])
        for bad in ({'needsMesh':True},{'needsCollision':False},{'ambiguous':True},
                    {'duplicateId':True},{'canSync':False},{'transformRatios':[0,1,1]},
                    {'transformRatios':[1,1,float('nan')]},{'needsTransform':'true'}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                validate_report(dict(report,placements=[dict(transformed_row(),**bad)]),catalog)
        with self.assertRaisesRegex(ValueError,'explicit scanned placement'):
            run_place_registry_bridge(catalog=catalog,phase='transform-sync',scan_token='a'*32,keys=['x1'])

    def test_scan_to_explicit_action_journal_and_undo(self):
        calls=[]
        def studio(**kwargs):
            calls.append(kwargs['phase'])
            if kwargs['phase']=='scan':
                return {'catalogDigest':kwargs['catalog']['digest'],'scanToken':'a'*32,'inventory':[],
                    'scan':{'schemaVersion':1,'placeId':47,'placements':[transformed_row()], 'warnings':[]}}
            if kwargs['phase']=='undo':
                self.assertEqual(kwargs['undo_operation_id'],'b'*32)
                return {'result':{'undone':True,'changed':0}}
            self.assertEqual(kwargs['keys'],['p1'])
            return {'operationId':'b'*32,'result':{'changed':1,'undo':True}}
        with TemporaryDirectory() as tmp:
            app=LocationPlaceRegistry(FakeAssets(),PlaceRevisionStore(tmp),studio)
            token=app.operate('scan')['scanToken']
            with self.assertRaises(ValueError):
                app.operate('transform-sync',scan_token=token,keys=['p2'])
            result=app.operate('transform-sync',scan_token=token,keys=['p1'])
            self.assertEqual(app.action_journal()[0]['action'],'transform-sync')
            with self.assertRaises(ValueError):
                app.operate('transform-sync',scan_token=token,keys=['p1'])
            self.assertTrue(app.operate('undo',action_id=result['journalId'])['undone'])
            self.assertEqual(calls,['scan','transform-sync','undo'])

    def test_real_ladder_wedge_small_error_and_large_shear_rejection(self):
        items=json.loads((ROOT/'assets/manifests/location-assets.json').read_text('utf8'))['items']
        bp=next(r['collisionBlueprint'] for r in items if r['slug']=='stone_ladder_02')
        anchor=bp['anchor']['localCFrame'][3:]; recipe=bp['parts'][0]
        mat=recipe['localCFrame'][3:]; dims=recipe['size']
        # R_anchor^T * R_recipe; each vector is expressed in the mesh basis.
        cols=[tuple(mat[k*3+j] for k in range(3)) for j in range(3)]
        abasis=[tuple(anchor[k*3+j] for k in range(3)) for j in range(3)]
        relative=[tuple(dot(c,v) for c in abasis) for v in cols]
        axes=[scale(v,(2,1,1)) for v in relative]
        target,bound=normalize_axes(axes,dims)
        self.assertGreater(bound,0)
        self.assertLessEqual(bound,.02)
        for signs in itertools.product((-1,1),repeat=3):
            delta=(0,0,0)
            for a,b,d,sign in zip(axes,target,dims,signs):
                delta=add(delta,mul(sub(a,b),d*sign/2))
            self.assertLessEqual(mag(delta),bound+1e-9)
        t=math.pi/4
        shear=[scale(v,(2,1,1)) for v in ((math.cos(t),0,-math.sin(t)),(0,1,0),(math.sin(t),0,math.cos(t)))]
        self.assertGreater(normalize_axes(shear,dims)[1],.02)

    def test_pivot_and_collision_use_existing_edited_visual_without_second_scale(self):
        adopt=(MODULES/'StudioPlaceRegistryTransform.luau').read_text()
        sync=(MODULES/'StudioPlaceRegistrySync.luau').read_text()
        transform=(MODULES/'StudioLocationCollisionTransform.luau').read_text()
        self.assertNotIn(':ScaleTo(',adopt)
        self.assertNotIn(':PivotTo(',adopt)
        self.assertNotIn('mesh.Size =',adopt)
        self.assertNotIn('mesh.CFrame =',adopt)
        self.assertIn('root.WorldPivot = plan.desired',adopt)
        self.assertIn('mesh.PivotOffset = mesh.CFrame:ToObjectSpace(plan.desired)',adopt)
        self.assertIn('plan.mesh.Size ~= plan.size or plan.mesh.CFrame ~= plan.frame',adopt)
        self.assertIn('TransformSync.Prepare(ref)',sync)
        self.assertLess(sync.index('TransformSync.Commit(item.transform)'),sync.index('Collision.Commit(item.collision)'))
        self.assertIn('TransformSync.Rollback(item.transform)',sync)
        self.assertIn('TransformSync.AssertCurrent(item.transform)',sync)
        self.assertIn('Collision.Current(root,ref.entry.collisionBlueprint',sync)
        self.assertIn('errorBound <= 0.02',transform)
        self.assertIn('anchor.mesh.CFrame:VectorToWorldSpace(scaledBack.Unit)',transform)
        bundle=json.loads((ROOT/'system/studio-plugin/plugin.project.json').read_text())
        self.assertEqual(bundle['tree']['modules']['StudioPlaceRegistryTransform']['$path'], 'modules/StudioPlaceRegistryTransform.luau')
