"""Isolated import -> mock publication -> Skill references -> real Luau resolver."""
from contextlib import nullcontext
from pathlib import Path
import shutil
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from test_m470_versioned_common_animation_pipeline import ROOT, setup
from animation_core.common import classify_animation
from animation_core.shared import compatible_rigs
from services import skill_presentation, skills_catalog


class SkillAnimationImport(unittest.TestCase):
    def register(self, store, root, filename):
        inbox = root / 'inbox'
        inbox.mkdir(exist_ok=True)
        source = inbox / filename
        source.write_bytes(filename.encode())
        preview = store.preview_folder('human_male', str(inbox))
        item = next(row for row in preview['items'] if row['filename'] == filename)
        store.register_selected('human_male', str(inbox), [item])
        source.unlink()
        with store.connect() as db:
            return dict(db.execute('SELECT c.* FROM animation_clips c JOIN animation_bindings b ON b.clip_id=c.id '
                                   'WHERE b.character_id=? AND b.scope=? AND b.slot=? AND b.variant=?',
                                   (item['ownerCharacterId'], 'skill', item['slot'], item['variant'])).fetchone())

    def publish(self, store, clip, asset_id, moderation='Approved'):
        with (patch('animation_core.publication.animation_upload_file', side_effect=nullcontext),
              patch('animation_core.publication.create_animation_asset', return_value='mock'),
              patch('animation_core.publication.wait_for_operation', return_value=SimpleNamespace(
                  asset_id=asset_id, moderation_state=moderation, operation_path='mock', revision_id='1'))):
            store.publish_clip(clip['id'], dict(creatorType='user', creatorId='1', apiKey='offline-mock'))

    def test_strict_skill_names_and_full_identifier_length(self):
        skill_id = 's__' + 'a' * 61
        row = classify_animation(Path(f'human_female_skill_{skill_id}_cast_999.rbxmx'), 'human_female')
        self.assertEqual((row['scope'], row['slot'], row['variant'], row['looped']),
                         ('skill', skill_id + '_cast', 999, False))
        for filename in ('human_female_skill_sweet_home_cast.rbxm',
                         'human_female_skill_sweet_home_cast_001.rbxm',
                         'human_female_skill_sweet_home_cast_00.rbxm',
                         'human_female_skill_sweet_home_cast_1000.rbxm',
                         'human_female_skill_sweet_home_release_01.rbxm',
                         'human_female_skill_sweet_home_cast_01.animation.json',
                         f'human_female_skill_{skill_id}a_cast_01.rbxm'):
            self.assertIsNone(classify_animation(Path(filename), 'human_female'), filename)
        self.assertIsNone(classify_animation(Path('human_common_skill_sweet_home_cast_01.rbxm'), 'human_male'))
        self.assertEqual(skill_presentation.animation_key(
            dict(scope='skill', slot=row['slot'], variant=999)), ('skill', row['slot'], 999))

    def test_common_cast_requires_full_bind(self):
        matrix = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
        first = [{'name':'face_mouth', 'parent':'head', 'matrix':matrix}]
        second = [dict(first[0], matrix=matrix[:12] + [0.002] + matrix[13:])]
        self.assertEqual(compatible_rigs(first, first, scope='skill', slot='sweet_home_cast'), 'full-bind')
        self.assertEqual(compatible_rigs(first, second, scope='social', slot='clap'), 'body-core')
        with self.assertRaisesRegex(ValueError, 'incompatible bind pose for face_mouth'):
            compatible_rigs(first, second, scope='skill', slot='sweet_home_cast')

    def test_scanner_publish_selector_and_runtime(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            store = setup(root)
            common = self.register(store, root, 'human_common_skill_sweet_home_cast_01.rbxm')
            self.assertIn('/animations/skill/skill_sweet_home_cast_01.rbxm', common['source_path'])
            self.assertEqual(skill_presentation.animation_options(root), [])
            self.publish(store, common, '777001')
            self.assertEqual([(x['scope'], x['slot'], x['variant']) for x in skill_presentation.animation_options(root)],
                             [('skill', 'sweet_home_cast', 1)])
            male = self.register(store, root, 'human_male_skill_sweet_home_cast_02.rbxm')
            self.publish(store, male, '777002')
            self.assertEqual([x['variant'] for x in skill_presentation.animation_options(root)], [1])
            female = self.register(store, root, 'human_female_skill_sweet_home_cast_02.rbxm')
            self.publish(store, female, '777003')
            self.assertEqual([x['variant'] for x in skill_presentation.animation_options(root)], [1, 2])
            pending = self.register(store, root, 'human_common_skill_sweet_home_cast_03.rbxm')
            self.publish(store, pending, '777004', moderation='Pending')
            own_pending = self.register(store, root, 'human_male_skill_sweet_home_cast_03.rbxm')
            self.publish(store, own_pending, '777005', moderation='Pending')
            own_stale = self.register(store, root, 'human_male_skill_sweet_home_cast_01.rbxm')
            self.publish(store, own_stale, '777006')
            with store.connect() as db:
                db.execute("UPDATE animation_clips SET published_sha256='different' WHERE id=?", (own_stale['id'],))
            store.export()
            choices = skill_presentation.options(root)
            self.assertEqual([x['variant'] for x in choices['animation']], [1, 2])
            row = dict(id='sweet_home', kind='spell', rank=1, castMs=3000, cooldownMs=30000,
                       iconKey='DoorOpen', name={'en-us':'Sweet Home'}, description={'en-us':'Return'},
                       effect={'type':'teleport', 'destinations':['square', 'plot']},
                       presentation={'animation': {'scope':'skill', 'slot':'sweet_home_cast', 'variant':1}})
            skill_presentation.validate_references(skills_catalog.validate(row)['presentation'], choices)
            with self.assertRaisesRegex(ValueError, 'match this skill ID'):
                skills_catalog.validate(dict(row, id='other'))
            target = root / 'src/shared/character/CharacterAnimationRegistry.luau'
            lua = target.read_text('utf8')
            for invalid in ('777004', '777005', '777006'):
                self.assertNotIn('rbxassetid://' + invalid, lua)
            if shutil.which('node') and (ROOT / 'node_modules/luau-web').is_dir():
                subprocess.run(['node', str(ROOT/'system/verify/skill_presentation.mjs'), str(target)],
                               cwd=ROOT, check=True)


if __name__ == '__main__':
    unittest.main()
