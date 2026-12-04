import base64
import io
from pathlib import Path
import struct
import tempfile
import unittest
import wave

from test_m747_sound_catalog import Animations, wav
from services.sound_catalog import SoundCatalog, inspect_wav
from services.sound_wav import normalize_wav
from api import sounds


def riff(codec=3,bits=32,channels=2,rate=44100,payload=b'',extensible=False):
    align=channels*bits//8
    fmt=struct.pack('<HHIIHH',0xfffe if extensible else codec,channels,rate,rate*align,align,bits)
    if extensible:
        fmt+=struct.pack('<HHII',22,bits,0,codec)+bytes.fromhex('00001000800000aa00389b71')
    def chunk(key,data):return key+struct.pack('<I',len(data))+data+(b'\0' if len(data)%2 else b'')
    body=b'WAVE'+chunk(b'fmt ',fmt)+chunk(b'data',payload)
    return b'RIFF'+struct.pack('<I',len(body))+body


class SoundImport(unittest.TestCase):
    def test_old_pcm_unchanged(self):
        self.assertEqual(normalize_wav(wav()),(wav(),''))
    def test_formats(self):
        for raw in (riff(payload=struct.pack('<ff',.75,.25)),riff(payload=struct.pack('<ff',.75,.25),extensible=True),
                    riff(codec=1,bits=24,channels=1,payload=(4194304).to_bytes(3,'little',signed=True)),
                    riff(codec=1,bits=8,channels=1,payload=bytes([192])),riff(codec=1,bits=32,channels=1,payload=struct.pack('<i',1073741824))):
            canonical,description=normalize_wav(raw)
            self.assertTrue(description)
            self.assertEqual(inspect_wav(canonical),(44100,1/44100))
            with wave.open(io.BytesIO(canonical),'rb') as w:self.assertEqual(w.readframes(1),struct.pack('<h',16384))
    def test_invalid_is_actionable(self):
        for raw,message in ((b'not wav','RIFF/WAVE'),(wav()[:-1],'Truncated'),(riff(codec=6,bits=8,payload=b'00'),'Unsupported'),(riff(rate=96000,payload=b'12345678'),'96000'),(riff(payload=struct.pack('<ff',float('nan'),0)),'non-finite')):
            with self.assertRaisesRegex(ValueError,message):normalize_wav(raw)
    def test_registration_without_cloud_and_dedup(self):
        with tempfile.TemporaryDirectory() as tmp:
            store=SoundCatalog(tmp,Animations())
            raw=riff(payload=struct.pack('<ff',.75,.25))
            data=dict(name='heavy',event='fall',wav=base64.b64encode(raw).decode(),variant=1)
            deps={'sounds':store,'publication_config':lambda:{'configured':False}}
            status,a=sounds.write('/api/sounds/register',lambda:data,deps)
            self.assertEqual(status,200);self.assertTrue(a['conversion']);self.assertEqual(a['filename'],'heavy_fall_01.wav')
            status,b=sounds.write('/api/sounds/register',lambda:data,deps)
            self.assertEqual(status,200);self.assertTrue(b['existing']);self.assertEqual(len(list(store.content.glob('*.wav'))),1)
            self.assertEqual(store.snapshot({'configured':False})['items'][0]['state'],'registered')
            self.assertEqual(inspect_wav(base64.b64decode(store.preview(a['id'])['wav']))[0],44100)
