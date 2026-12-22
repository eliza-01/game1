import json,tempfile,unittest,shutil
from services.texture_atlas_registry import AtlasRegistry
from services.gameplay_icon_runtime import export
from pathlib import Path
from unittest.mock import patch
from services import gameplay_icon_library as lib

class StatusIconRegistry(unittest.TestCase):
 def test_registered_removed_and_unknown(self):
  with tempfile.TemporaryDirectory() as t:
   root=Path(t); config=root/'config/balance/gameplay.json';config.parent.mkdir(parents=True)
   config.write_text(json.dumps({'skills':[{'id':'skill_might_d'}]}),encoding='utf-8')
   ref={'atlas':'fixture','sprite':'leaf'}
   with patch.object(lib,'read_map',return_value={'sprites':{'leaf':{}}}):
    self.assertEqual(lib.validate(root,{'status.skill_might_d':ref}),{'status.skill_might_d':ref})
    with self.assertRaises(ValueError):lib.validate(root,{'status.skill_unknown':ref})
    store=lib.folder(root)/lib.CONFIG;store.parent.mkdir(parents=True)
    store.write_text(json.dumps({'status.skill_old':ref}),encoding='utf-8')
    self.assertEqual(lib.assignments(root),{'status.skill_old':ref})
    self.assertEqual(lib.effective({'status.skill_old':ref})['status.skill_old'],ref)
 def test_real_save_export_revision(self):
  source=Path(__file__).resolve().parents[2]
  with tempfile.TemporaryDirectory() as t:
   root=Path(t);folder=lib.folder(root)
   shutil.copytree(lib.folder(source),folder)
   config=root/'config/balance/gameplay.json';config.parent.mkdir(parents=True)
   config.write_text(json.dumps({'skills':[{'id':'skill_might_d'}]}),encoding='utf-8')
   (root/'.control-center').mkdir();registry=AtlasRegistry(root)
   old=lib.assignments(root)
   for i,name in enumerate(set([lib.GAMEPLAY_ATLAS]+[v['atlas'] for v in old.values()])):
    variant=registry.register_file(str(folder/(name+'.png')))
    with registry.connect() as db:
     db.execute('UPDATE texture_atlas_variants SET published_id=?,published_sha256=?,moderation_state=? WHERE id=?',(str(10000+i),variant['source_sha256'],'Approved',variant['id']))
   export(registry)
   before=lib.overview(registry);new=dict(old);new['status.skill_might_d']=next(iter(old.values()))
   after=lib.save(registry,{'revision':before['revision'],'assignments':new})
   self.assertEqual(after['assignments']['status.skill_might_d'],new['status.skill_might_d'])
   self.assertIn('["status.skill_might_d"]', (root/'src/client/HudIconArt.luau').read_text(encoding='utf-8'))
   with self.assertRaisesRegex(ValueError,'changed'):lib.save(registry,{'revision':before['revision'],'assignments':new})
   self.assertEqual(lib.assignments(root),after['assignments'])

if __name__=='__main__':unittest.main()

