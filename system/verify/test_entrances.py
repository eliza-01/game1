"""Entrances authoring contract, concurrency and API."""
import sys
import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import urlparse
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from mechanics import entrances
from api import mechanics

class Entrances(unittest.TestCase):
    def test_project_and_catalog(self):
        entrances.verify(ROOT)
        values=entrances.load(ROOT)
        self.assertIn('zone_d_1',values)
        self.assertEqual(values['zone_d_1']['label'],'Zone D-1')
        status,result=mechanics.route(urlparse('/api/mechanics/entrances-settings'))
        self.assertEqual(status,200)
        self.assertEqual(result['settings'],values)
        catalog=mechanics.route(urlparse('/api/mechanics'))[1]
        domain=next(d for d in catalog['domains'] if d['id']=='entrances')
        self.assertEqual(domain['label'],'Entrances')
        for source in domain['items'][0]['sources']:
            self.assertTrue((ROOT/source['path']).is_file())
            self.assertEqual(mechanics.route(urlparse('/api/mechanics/source?item=zone-entrances&source='+source['id']))[0],200)

    def test_validation(self):
        v=entrances.load(ROOT)
        for key,bad in [('minimumLevel',0),('minimumLevel',True),('minimumLevel',1.5),
                        ('openingSpeed',0),('openingSpeed',float('inf')),('openingSpeed',True),
                        ('label','bad\\nlabel')]:
            data={'zone_d_1':dict(v['zone_d_1'],**{key:bad})}
            with self.assertRaises(ValueError): entrances.validate(data)

    def test_save_and_concurrency(self):
        with TemporaryDirectory() as tmp:
            root=Path(tmp); original=entrances.load(ROOT)
            for relative,text in [(entrances.SOURCE,json.dumps(original)),(entrances.OUTPUT,entrances.compiled(original))]:
                path=root/relative;path.parent.mkdir(parents=True,exist_ok=True);path.write_text(text,'utf-8')
            new={'zone_d_1':dict(original['zone_d_1'],minimumLevel=12,openingSpeed=7.5)}
            self.assertEqual(entrances.save(new,original,root),new);entrances.verify(root)
            with self.assertRaisesRegex(ValueError,'changed elsewhere'): entrances.save(original,original,root)
            with self.assertRaises(ValueError): entrances.save({'some_other':new['zone_d_1']},new,root)
            with self.assertRaises(ValueError): entrances.save({'zone_d_1':dict(new['zone_d_1'],label='Wrong label')},new,root)
            with patch.object(mechanics.entrances,'save',return_value=new) as save:
                status,result=mechanics.write('/api/mechanics/entrances-settings',lambda:{'settings':new,'expected':original},{})
                self.assertEqual(status,200);self.assertTrue(result['studioSyncRequired']);save.assert_called_once_with(new,original)
        self.assertEqual(mechanics.write('/api/mechanics/entrances-settings',lambda:None,{})[0],400)

if __name__=='__main__':unittest.main()
