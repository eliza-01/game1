"""Skill validation and isolated PostgreSQL catalog round-trip."""
import os
from pathlib import Path
import sys
import tempfile
import unittest
import uuid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.skills_catalog import SkillsCatalog, validate, _luau


class SkillValidation(unittest.TestCase):
    def test_presentation_options_and_typed_references(self):
        from services import skill_presentation
        choices = skill_presentation.options(ROOT)
        self.assertIn('cast-aura', {row['id'] for row in choices['vfx']})
        self.assertTrue(any(row['scope'] == 'social' for row in choices['animation']))
        self.assertTrue(any(row['id'].startswith('equip|') for row in choices['sound']))
        self.assertFalse(any(row['slot'] in ('atk', 'attack') for row in choices['animation']))
        for value in (dict(vfx='rbxassetid://1'), dict(sound='123'), dict(animation={
                       'scope':'weapon','slot':'attack','variant':1}), dict(animation={
                       'scope':'base','slot':'cast','variant':True})):
            with self.assertRaises(ValueError):
                skill_presentation.validate_shape(value)
        with self.assertRaisesRegex(ValueError, 'no longer available'):
            skill_presentation.validate_references({'sound':'cast|:missing:cast'}, choices)

    def test_unicode_and_invalid_duration(self):
        row = dict(id='sweet_home', kind='spell', rank=1, castMs=3000, cooldownMs=30000,
                   iconKey='DoorOpen', name={'en-us':'Sweet Home', 'ru-ru':'Домой'},
                   description={'en-us':'Return'}, effect={'type':'teleport', 'destinations':['square', 'plot']})
        self.assertIn('Домой', _luau(validate(row)))
        row['castMs'] = True
        with self.assertRaises(ValueError): validate(row)


@unittest.skipUnless(os.environ.get('GAME1_TEST_ECONOMY_DSN'), 'isolated PostgreSQL DSN not configured')
class SkillPostgres(unittest.TestCase):
    def test_migrations_roundtrip_and_stale_export(self):
        import psycopg
        from psycopg import sql
        from psycopg.rows import dict_row
        schema = sql.Identifier('skills_test_' + uuid.uuid4().hex)
        def raw():
            return psycopg.connect(os.environ['GAME1_TEST_ECONOMY_DSN'], row_factory=dict_row)
        with raw() as db: db.execute(sql.SQL('CREATE SCHEMA {}').format(schema))
        def cleanup():
            with raw() as db: db.execute(sql.SQL('DROP SCHEMA {} CASCADE').format(schema))
        self.addCleanup(cleanup)
        def connect():
            db = raw()
            db.execute(sql.SQL('SET search_path TO {}').format(schema))
            db.commit()
            return db
        with tempfile.TemporaryDirectory() as tmp:
            catalog = SkillsCatalog(tmp)
            catalog.database.connect = connect
            catalog.database.migrations = ROOT / 'system/control-center/migrations/economy_postgres'
            catalog.database.migrate()
            catalog.database.migrate()
            initial = catalog.export()
            self.assertEqual(initial['skills'][0]['id'], 'sweet_home')
            initial['skills'][0]['castMs'] = 4500
            updated = catalog.save({'revision': initial['revision'], 'skill': initial['skills'][0]})
            self.assertEqual(updated['skills'][0]['castMs'], 4500)
            with self.assertRaises(ValueError): catalog.save({'revision': initial['revision'], 'skill': initial['skills'][0]})
            path = Path(tmp) / 'src/shared/skills/SkillCatalog.luau'
            path.write_text('stale', encoding='utf-8')
            with self.assertRaises(RuntimeError): catalog.verify()
            catalog.export()
            self.assertEqual(catalog.verify(), updated)
            # Use canonical asset outputs, copied in isolation; assign nothing in the working catalog.
            for relative in ('assets/manifests/character-animations.json','src/shared/audio/SoundEnvironmentData.luau'):
                dest = Path(tmp) / relative
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes((ROOT / relative).read_bytes())
            from api.skills import read, write
            from urllib.parse import urlparse
            deps = {'skills': catalog}
            status, state = read(urlparse('/api/skills'),deps)
            self.assertEqual(status,200)
            choices = state['presentationOptions']
            animation = next(row for row in choices['animation'] if row['slot']=='clap')
            sound = choices['sound'][0]['id']
            row = dict(updated['skills'][0], presentation={
                'vfx': 'cast-aura', 'animation': {k:animation[k] for k in ('scope','slot','variant')}, 'sound': sound})
            status, saved = write('/api/skills',lambda:{'revision':updated['revision'],'skill':row},deps)
            self.assertEqual(status,200)
            self.assertEqual(saved['skills'][0]['presentation'],row['presentation'])
            self.assertEqual(read(urlparse('/api/skills'),deps)[1],saved)
            self.assertEqual(catalog.verify()['skills'][0]['presentation'],row['presentation'])
            rejected = dict(row, presentation=dict(row['presentation'],sound='cast|:missing:cast'))
            status, _ = write('/api/skills',lambda:{'revision':saved['revision'],'skill':rejected},deps)
            self.assertEqual(status,400)
            self.assertEqual(catalog.verify()['revision'],saved['revision'])
            row['presentation'] = {}
            status, detached = write('/api/skills',lambda:{'revision':saved['revision'],'skill':row},deps)
            self.assertEqual(status,200)
            self.assertNotIn('presentation',detached['skills'][0])
            self.assertNotIn('presentation',catalog.verify()['skills'][0])
