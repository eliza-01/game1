"""M757: hierarchy migration and Location taxonomy. Studio smoke still required."""
from pathlib import Path
import sys, unittest, shutil, subprocess, json, tempfile
from xml.etree import ElementTree as ET
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services.workspace_system_folders import NAMES, system_folder
from services.location_runtime_build import _authoring_marker_root, _strip_authoring_markers
from services.location_asset_taxonomy import options
from location_asset_store import LocationAssetStore


def item(parent,kind,name,ref):
    obj=ET.SubElement(parent,'Item',{'class':kind,'referent':ref})
    ET.SubElement(ET.SubElement(obj,'Properties'),'string',name='Name').text=name
    return obj


class WorkspaceSystemM757(unittest.TestCase):
    def test_actual_lua_folder_migration(self):
        lua=shutil.which('texlua') or shutil.which('lua')
        if not lua: self.skipTest('Standalone Lua unavailable; Studio smoke required')
        subprocess.run([lua,'system/verify/workspace_system_m757.lua'],cwd=ROOT,check=True,timeout=15)

    def test_xml_canonical_strip_preserves_four_roots_and_refs(self):
        root=ET.Element('roblox'); ws=item(root,'Workspace','Workspace','WS'); system=item(ws,'Folder','system','SYS')
        for name in NAMES:
            folder=item(system,'Folder',name,name)
            item(folder,'Part','Child',name+'_child')
        tree=ET.ElementTree(root)
        self.assertEqual(_authoring_marker_root(tree)[2],{'Game1Authoring','Game1Authoring_child'})
        self.assertEqual(_strip_authoring_markers(tree),{'Game1Authoring','Game1Authoring_child'})
        self.assertEqual([x.get('referent') for x in system.findall('Item')],list(NAMES[1:]))
        self.assertIs(system_folder(ws),system)

    def test_legacy_and_conflict_rejected_without_writing(self):
        root=ET.Element('roblox'); ws=item(root,'Workspace','Workspace','WS'); tree=ET.ElementTree(root)
        old=item(ws,'Folder','Game1DecoAssets','OLD'); before=ET.tostring(root)
        with self.assertRaisesRegex(ValueError,'Migrate system'): _authoring_marker_root(tree)
        self.assertEqual(ET.tostring(root),before)
        system=item(ws,'Folder','system','SYS'); item(system,'Folder','Game1DecoAssets','NEW')
        with self.assertRaisesRegex(ValueError,'Duplicate'): _authoring_marker_root(tree)
        ws.remove(old); self.assertIs(system_folder(ws),system)

    def test_categories_reach_store_and_deco_placement(self):
        groups={g['id']:{c['id'] for c in g['categories']} for g in options()['categoryGroups']}
        self.assertTrue({'water','grass'} <= groups['flora']); self.assertIn('defence',groups['structure'])
        with tempfile.TemporaryDirectory() as tmp:
            store=LocationAssetStore(Path(tmp))
            self.assertTrue({'water','grass','defence'} <= set(store.options_category_ids()))
            for i,category in enumerate(('water','grass','defence')):
                with store.connect() as db:
                    db.execute('INSERT INTO location_assets(slug,name_en,category,created_at,updated_at) VALUES(?,?,?,?,?)',(f'asset_{i}',category,category,1,1))
                self.assertEqual(store.get(f'asset_{i}')['category'],category)
        for plugin in ('studio-plugin','landscape-plugin'):
            manifest=json.loads((ROOT/'system'/plugin/'plugin.project.json').read_text('utf-8'))
            path=manifest['tree']['modules']['WorkspaceSystemFolders']['$path']
            self.assertEqual((ROOT/'system'/plugin/path).resolve(),ROOT/'src/shared/world/WorkspaceSystemFolders.luau')
        bridge=(ROOT/'system/studio-plugin/Game1Bridge.server.luau').read_text('utf-8')
        self.assertNotIn('Game1MigrateSystem',bridge)
        self.assertNotIn('StudioPluginRecovery',bridge)
        deco=(ROOT/'system/studio-plugin/modules/DecoPlacement.luau').read_text('utf-8')
        for category in ('water','grass','defence'): self.assertIn(category+' = ',deco)
