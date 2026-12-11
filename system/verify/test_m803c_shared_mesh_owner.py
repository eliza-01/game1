"""Shared Mesh ID provenance and read-only unresolved scan / Runtime contract."""
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest import TestCase, mock
import ctypes
import ctypes.util
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.place_registry.catalog import validate_report
from services.place_registry.revisions import PlaceRevisionStore
from services.location_lod_manager import LocationLodManager
from services.location_streaming_config import DEFAULT_SETTINGS

SLUGS = ['christmas_tree_01', 'christmas_tree_03']
CATALOG = {'digest':'test', 'items':[{'slug':s} for s in SLUGS]}

def unresolved():
    return dict(key='p1', slug='', candidateSlugs=SLUGS.copy(), name='tree', path='Workspace.tree',
                placementId='', meshId='76374875430563', textureId='', status='ambiguous',
                needsMesh=False, needsTexture=False, needsStructure=True, duplicateId=False,
                ambiguous=True, hasModel=False, canSync=False, canRepair=False,
                issues=['Shared Mesh ID'], transform={})

class SharedMeshOwner(TestCase):
    def test_real_policy_with_lua_doubles(self):
        fixture = ROOT / 'system/verify/shared_mesh_owner_m803c.lua'
        lua = shutil.which('lua') or shutil.which('texlua')
        if lua:
            subprocess.run([lua, str(fixture)], cwd=ROOT, check=True, timeout=15)
            return
        library = ctypes.util.find_library('lua5.4')
        if not library:
            self.skipTest('Lua executable/library unavailable; native Studio QA required')
        lib = ctypes.CDLL(library)
        ptr = ctypes.c_void_p
        lib.luaL_newstate.restype = ptr
        lib.luaL_openlibs.argtypes = [ptr]
        lib.luaL_loadfilex.argtypes = [ptr, ctypes.c_char_p, ctypes.c_char_p]
        lib.luaL_loadfilex.restype = ctypes.c_int
        lib.lua_pcallk.argtypes = [ptr, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_longlong, ptr]
        lib.lua_pcallk.restype = ctypes.c_int
        lib.lua_tolstring.argtypes = [ptr, ctypes.c_int, ptr]
        lib.lua_tolstring.restype = ctypes.c_char_p
        lib.lua_close.argtypes = [ptr]
        import os
        previous = Path.cwd()
        state = lib.luaL_newstate()
        try:
            os.chdir(ROOT)
            lib.luaL_openlibs(state)
            code = lib.luaL_loadfilex(state, str(fixture).encode(), None)
            if code == 0:
                code = lib.lua_pcallk(state, 0, 0, 0, 0, None)
            self.assertEqual(code, 0, lib.lua_tolstring(state, -1, None))
        finally:
            lib.lua_close(state)
            os.chdir(previous)

    def test_unresolved_scan_cannot_authorize_mutations(self):
        row = unresolved()
        def validate(r):
            return validate_report({'schemaVersion':1, 'placements':[r]}, CATALOG)
        self.assertEqual(validate(row), [row])
        for fields in ({'slug':SLUGS[0]}, {'candidateSlugs':[SLUGS[0]]},
                       {'candidateSlugs':[SLUGS[0],SLUGS[0]]}, {'candidateSlugs':['unknown',SLUGS[0]]},
                       {'canSync':True}, {'canRepair':True}, {'needsTransform':True}, {'ambiguous':False}):
            with self.subTest(fields=fields), self.assertRaises(ValueError):
                validate(dict(row, **fields))
        # Ordinary resolved rows remain schema-compatible.
        resolved = dict(row, slug=SLUGS[1], ambiguous=False)
        del resolved['candidateSlugs']
        self.assertEqual(validate(resolved), [resolved])

    def test_lod_candidates_are_not_placements_and_block_active_runtime(self):
        with TemporaryDirectory() as tmp:
            store = PlaceRevisionStore(tmp)
            report = dict(schemaVersion=1, placeId=0, placements=[unresolved()])
            rev = store.add(report, 'test')['revisionId']
            assets = SimpleNamespace(snapshot=lambda: {'items': [dict(slug=s, status='PUBLISHED', model_asset_id=str(i+100)) for i,s in enumerate(SLUGS)]})
            registry = SimpleNamespace(revisions=store, studio_mutation_counter=0)
            manager = LocationLodManager(assets, registry)
            manager._verified = (rev, 1, 0)
            with mock.patch('services.location_lod_manager.build_catalog', return_value=CATALOG):
                view = manager.overview()
            self.assertEqual(view['summary']['placements'], 1)
            self.assertEqual(view['summary']['typesWithPlacements'], 0)
            self.assertEqual(view['summary']['ambiguous'], 1)
            self.assertEqual(len(view['items']),2)
            for item in view['items']:
                self.assertEqual(item['count'], 0)
                self.assertEqual(item['unresolvedCount'], 1)
                self.assertFalse(item['streamingEligible'])
            with self.assertRaisesRegex(ValueError, 'unresolved shared Mesh ID'):
                manager.location_rows(view, view['settings'])
            disabled = deepcopy(DEFAULT_SETTINGS)
            disabled['modes'].update({s:'off' for s in SLUGS})
            self.assertEqual(manager.location_rows(view, disabled), [])

    def test_scan_revalidates_ownership_before_write_and_ui_never_groups_by_first_slug(self):
        plugin = ROOT / 'system/studio-plugin/modules/StudioPlaceRegistryInventory.luau'
        src = plugin.read_text('utf8')
        self.assertIn('Published.ResolveSharedOwner(owned,candidate.owners)==owner', src)
        self.assertIn('Ownership.HasNestedPlacements(owned)', src)
        self.assertIn('slug=if eligible then entry.slug else ""', src)
        self.assertIn('Published.ResolveSharedOwner(ref.root,ref.sharedOwners)~=ref.entry', src)
        self.assertIn('~=ref.sharedPublication', src)
        self.assertIn('~=ref.sharedClaim', src)
        js = (ROOT / 'system/control-center/static/place-registry.js').read_text('utf8')
        self.assertIn("row.candidateSlugs?.length ? 'Unresolved · shared Mesh ID'", js)
        self.assertIn('row.canSync && !row.ambiguous', js)
