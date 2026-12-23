"""Authoritative clip lengths are derived from keyframes and pinned to published SHA."""
import hashlib,json,tempfile,sys,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from animation_core.fishing_timing import duration_ms,published_durations

class FishingTiming(unittest.TestCase):
    def test_exact_keyframe_length_and_draft_never_overrides_published(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp); source=root/'clip.rbxmx'
            xml=lambda time:f'<roblox><Item class="KeyframeSequence"><Item class="Keyframe"><Properties><float name="Time">0</float></Properties></Item><Item class="Keyframe"><Properties><float name="Time">{time}</float></Properties></Item></Item></roblox>'
            source.write_text(xml(2.0833333),encoding='utf-8')
            sha=hashlib.sha256(source.read_bytes()).hexdigest()
            self.assertEqual(duration_ms(source),2084)
            clip=dict(id='test',asset_id='123',sha256=sha,published_sha256=sha,prepared_path='clip.rbxmx')
            binding=dict(clip_id='test',scope='fishing')
            self.assertEqual(published_durations(root,[clip],[binding]),{'test':2084})
            manifest=root/'assets/manifests/character-animations.json';manifest.parent.mkdir(parents=True)
            manifest.write_text(json.dumps({'clips':[dict(id='test',assetId='123',publishedSha256=sha,durationMs=2084)]}),encoding='utf-8')
            source.write_text(xml(8),encoding='utf-8');new_sha=hashlib.sha256(source.read_bytes()).hexdigest()
            clip['sha256']=new_sha
            self.assertEqual(published_durations(root,[clip],[binding]),{'test':2084})
            clip['published_sha256']=new_sha
            self.assertEqual(published_durations(root,[clip],[binding]),{'test':8000})
            clip['published_sha256']='bad'
            self.assertEqual(published_durations(root,[clip],[binding]),{})

    def test_live_fishing_manifest_matches_exact_published_sources(self):
        doc=json.loads((ROOT/'assets/manifests/character-animations.json').read_text(encoding='utf-8'))
        ids={b['clipId'] for b in doc['bindings'] if b['scope']=='fishing'}
        clips=[c for c in doc['clips'] if c['id'] in ids and c['status']=='PUBLISHED' and c['sha256']==c['publishedSha256']]
        self.assertTrue(clips)
        for clip in clips:
            with self.subTest(clip=clip['id']):
                self.assertEqual(clip['durationMs'],duration_ms(ROOT/clip['preparedPath']))

if __name__=='__main__':unittest.main()
