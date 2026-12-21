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
        self.assertIn('sweet-home-golden-sigil', {row['id'] for row in choices['vfx']})
        self.assertEqual(skill_presentation.validate_shape({'vfx': 'sweet-home-golden-sigil'}),
                         {'vfx': 'sweet-home-golden-sigil'})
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

    def test_optional_circle_and_grip_validation(self):
        from services import skill_presentation
        preset = 'sweet-home-golden-sigil'
        anim = dict(scope='social', slot='clap', variant=1)
        raw = dict(vfx=preset, animation=anim, animatedWeaponGrip=True,
                   vfxTuning=dict(forwardStuds=-10, rightStuds=3.25, glowColor='#ac12f0'))
        clean = skill_presentation.validate_shape(raw)
        self.assertEqual(clean['vfxTuning'], dict(forwardStuds=-10, rightStuds=3.25, glowColor='#AC12F0'))
        self.assertTrue(clean['animatedWeaponGrip'])
        self.assertEqual(raw['vfxTuning']['glowColor'], '#ac12f0')
        self.assertEqual(skill_presentation.validate_shape(dict(vfx=preset, vfxTuning={},
                                                                 animatedWeaponGrip=False)), dict(vfx=preset))
        self.assertEqual(skill_presentation.validate_shape(dict(vfx=preset, vfxTuning={'rightStuds': 10})),
                         dict(vfx=preset, vfxTuning={'rightStuds': 10}))
        self.assertIn('["animatedWeaponGrip"]=true', _luau(clean))
        self.assertIn('["rightStuds"]=3.25', _luau(clean))
        self.assertIn('["glowColor"]="#AC12F0"', _luau(clean))
        for value in (dict(vfxTuning={'forwardStuds': 1}), dict(vfx='cast-aura', vfxTuning={}),
                      dict(animatedWeaponGrip=True), dict(animation=anim, animatedWeaponGrip=1)):
            with self.subTest(value=value), self.assertRaises(ValueError):
                skill_presentation.validate_shape(value)
        for tuning in (None, [], {'unused': 2}, {'rightStuds': 10.1}, {'forwardStuds': -11},
                       {'rightStuds': True}, {'forwardStuds': '2'}, {'forwardStuds': float('nan')},
                       {'rightStuds': float('inf')}, {'glowColor': '#123'}, {'glowColor': 'AABBCC'},
                       {'glowColor': '#AABBCC00'}, {'glowColor': '#G0B1C2'}):
            with self.subTest(tuning=tuning), self.assertRaises(ValueError):
                skill_presentation.validate_shape(dict(vfx=preset, vfxTuning=tuning))

    def test_column_transparency_validation_and_projection(self):
        from services import skill_presentation
        preset = 'sweet-home-golden-sigil'
        key = 'columnTransparencyPct'
        for value in (0, 0.0, 12.5, 100):
            with self.subTest(value=value):
                clean = skill_presentation.validate_shape(dict(vfx=preset, vfxTuning={key: value}))
                self.assertEqual(clean['vfxTuning'][key], value)
                self.assertIn(f'["{key}"]={value:g}', _luau(clean))
        for value in (-0.01, 100.01, True, None, '50', float('nan'), float('inf')):
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, 'Column transparency'):
                skill_presentation.validate_shape(dict(vfx=preset, vfxTuning={key: value}))
        self.assertEqual(skill_presentation.validate_shape(dict(vfx=preset, vfxTuning={key: 81})),dict(vfx=preset))
        self.assertEqual(skill_presentation.validate_shape(dict(vfx=preset, vfxTuning={key: 81, 'rightStuds': 2})),
                         dict(vfx=preset,vfxTuning={'rightStuds': 2}))
        with self.assertRaises(ValueError):
            skill_presentation.validate_shape(dict(vfx='cast-aura', vfxTuning={key: 100}))

    def test_cast_prop_arrival_and_reference(self):
        from services import skill_presentation
        animation = dict(scope='social', slot='clap', variant=1)
        prop = dict(weaponSlug='newbie_sword_01', rotationXDeg=180, rotationYDeg=-15.5, rotationZDeg=-180)
        arrival = dict(reverseAnimation=True, propLingerMs=5000)
        presentation = dict(animation=animation, castProp=prop, arrival=arrival)
        shape = skill_presentation.validate_shape(presentation)
        self.assertEqual(shape, presentation)
        self.assertIn('["rotationXDeg"]=180', _luau(shape))
        self.assertIn('["propLingerMs"]=5000', _luau(shape))
        self.assertIn('["reverseAnimation"]=true', _luau(shape))
        choices = skill_presentation.options(ROOT)
        self.assertIn('newbie_sword_01', {option['id'] for option in choices['castProp']})
        skill_presentation.validate_references(shape, choices)
        with self.assertRaisesRegex(ValueError, 'not approved and published'):
            skill_presentation.validate_references(dict(shape, castProp={'weaponSlug':'unregistered'}), choices)
        for value in (None, {}, {'weaponSlug': 'rbxassetid://1'}, dict(prop, rotationXDeg=181),
                      dict(prop, rotationYDeg=True), dict(prop, rotationZDeg=float('nan')), dict(prop, assetId='1')):
            with self.subTest(value=value), self.assertRaises(ValueError):
                skill_presentation.validate_shape(dict(castProp=value))
        for value in (None, [], {'reverseAnimation': 1}, {'propLingerMs': -1}, {'propLingerMs': 5001},
                      {'propLingerMs': True}, {'propLingerMs': 1.5}, {'sound': 'unused'}):
            with self.subTest(value=value), self.assertRaises(ValueError):
                skill_presentation.validate_shape(dict(animation=animation, castProp=prop, arrival=value))
        with self.assertRaisesRegex(ValueError, 'requires a cast animation'):
            skill_presentation.validate_shape(dict(arrival={'reverseAnimation':True}))
        with self.assertRaisesRegex(ValueError, 'requires a cast prop'):
            skill_presentation.validate_shape(dict(arrival={'propLingerMs':500}))
        self.assertEqual(skill_presentation.validate_shape(dict(animation=animation, arrival={'reverseAnimation': True})),
                         dict(animation=animation, arrival={'reverseAnimation': True}))
        self.assertEqual(skill_presentation.validate_shape(dict(castProp={'weaponSlug':'newbie_sword_01', 'rotationZDeg':0},
                                                                arrival={'reverseAnimation': False, 'propLingerMs':0})),
                         {'castProp':{'weaponSlug':'newbie_sword_01'}})
        row = dict(id='house_teleport', kind='spell', rank=1, castMs=3000, cooldownMs=30000,
                   iconKey='DoorOpen', name={'en-us':'Sweet Home'}, description={'en-us':'Return'},
                   effect={'type':'teleport', 'destination':'plot'}, presentation=presentation)
        self.assertEqual(validate(row)['presentation'], presentation)
        self.assertEqual(validate(dict(row, id='town_teleport', effect={'type':'teleport','destination':'square'}))['presentation'], presentation)
        for override in (dict(id='town_teleport'), dict(id='sweet_home'), dict(effect={'type':'teleport','destinations':['plot','square']})):
            with self.assertRaisesRegex(ValueError, 'Unsupported skill effect'):
                validate(dict(row, **override))

    def test_cast_grip_angles(self):
        from services import skill_presentation
        animation = dict(scope='social', slot='clap', variant=1)
        grip = dict(animation=animation, animatedWeaponGrip=True)
        keys = ('animatedWeaponGripPitchDeg', 'animatedWeaponGripYawDeg', 'animatedWeaponGripRollDeg')
        for key in keys:
            for angle in (-180, -0.5, 90, 180):
                with self.subTest(key=key, angle=angle):
                    cleaned = skill_presentation.validate_shape(dict(grip, **{key: angle}))
                    self.assertEqual(cleaned[key], angle)
                    self.assertIn(f'["{key}"]={angle}', _luau(cleaned))
            for zero in (0, 0.0, -0.0):
                self.assertEqual(skill_presentation.validate_shape(dict(grip, **{key: zero})), grip)
            for invalid in (-180.01, 180.01, True, None, '90', float('nan'), float('inf')):
                with self.subTest(key=key, value=invalid), self.assertRaises(ValueError):
                    skill_presentation.validate_shape(dict(grip, **{key: invalid}))
            for parent in ({}, {'animation': animation}, {'animation': animation, 'animatedWeaponGrip': False},
                           {'animatedWeaponGrip': True}):
                with self.subTest(key=key, parent=parent), self.assertRaises(ValueError):
                    skill_presentation.validate_shape(dict(parent, **{key: 90}))
        settings = dict(grip, **dict(zip(keys, (90, -15.25, 30))))
        self.assertEqual(skill_presentation.validate_shape(settings), settings)
        legacy_pitch = dict(grip, animatedWeaponGripPitchDeg=90)
        self.assertEqual(skill_presentation.validate_shape(legacy_pitch), legacy_pitch)

    def test_unicode_and_invalid_duration(self):
        row = dict(id='house_teleport', kind='spell', rank=1, castMs=3000, cooldownMs=30000,
                   iconKey='DoorOpen', name={'en-us':'Sweet Home', 'ru-ru':'Домой'},
                   description={'en-us':'Return'}, effect={'type':'teleport', 'destination':'plot'})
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
            # Upgrade a customized 011 catalog, not just factory defaults.
            import shutil
            migrations = catalog.database.migrations
            earlier = Path(tmp) / 'pre_split_migrations'
            earlier.mkdir()
            for migration in migrations.glob('*.sql'):
                if migration.name < '012': shutil.copy2(migration, earlier / migration.name)
            catalog.database.migrations = earlier
            catalog.database.migrate()
            with connect() as db:
                db.execute("UPDATE skill_definitions SET definition=definition || %s::jsonb WHERE skill_id='sweet_home'",
                           ('{"rank":7,"castMs":4311,"cooldownMs":597,"presentation":{"vfx":"cast-aura"}}',))
                db.execute("UPDATE skill_catalog_state SET revision=41 WHERE singleton")
            catalog.database.migrations = migrations
            catalog.database.migrate()
            catalog.database.migrate()
            initial = catalog.export()
            self.assertEqual(initial['revision'],42)
            self.assertEqual([(r['id'],r['effect']['destination'],r['iconKey']) for r in initial['skills']],
                             [('house_teleport','plot','skill.house_teleport'),('town_teleport','square','skill.town_teleport')])
            for r in initial['skills']:
                self.assertEqual((r['rank'],r['castMs'],r['cooldownMs'],r['presentation']), (7,4311,597,{'vfx':'cast-aura'}))
            untouched = initial['skills'][1].copy()
            initial['skills'][0]['castMs'] = 4500
            updated = catalog.save({'revision': initial['revision'], 'skill': initial['skills'][0]})
            self.assertEqual(updated['skills'][0]['castMs'], 4500)
            self.assertEqual(updated['skills'][1],untouched)
            with self.assertRaises(ValueError): catalog.save({'revision': initial['revision'], 'skill': initial['skills'][0]})
            path = Path(tmp) / 'src/shared/skills/SkillCatalog.luau'
            path.write_text('stale', encoding='utf-8')
            with self.assertRaises(RuntimeError): catalog.verify()
            catalog.export()
            self.assertEqual(catalog.verify(), updated)
            # Use canonical asset outputs, copied in isolation; assign nothing in the working catalog.
            for relative in ('assets/manifests/character-animations.json','src/shared/audio/SoundEnvironmentData.luau',
                             'assets/manifests/weapons.json'):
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
                'vfx': 'sweet-home-golden-sigil', 'animation': {k:animation[k] for k in ('scope','slot','variant')}, 'sound': sound,
                'vfxTuning': {'forwardStuds': -2.5, 'rightStuds': 3, 'glowColor': '#2afd80', 'columnTransparencyPct': 12.5},
                'animatedWeaponGrip': True, 'animatedWeaponGripPitchDeg': 90,
                'animatedWeaponGripYawDeg': -15.25, 'animatedWeaponGripRollDeg': 30,
                'castProp': {'weaponSlug': 'newbie_sword_01', 'rotationXDeg': 180, 'rotationYDeg': -30.5},
                'arrival': {'propLingerMs':500, 'reverseAnimation':True}})
            status, saved = write('/api/skills',lambda:{'revision':updated['revision'],'skill':row},deps)
            self.assertEqual(status,200)
            expected = dict(row['presentation'], vfxTuning=dict(row['presentation']['vfxTuning'], glowColor='#2AFD80'))
            self.assertEqual(saved['skills'][0]['presentation'],expected)
            self.assertEqual(read(urlparse('/api/skills'),deps)[1],saved)
            self.assertEqual(catalog.verify()['skills'][0]['presentation'],expected)
            self.assertIn('["animatedWeaponGrip"]=true', path.read_text(encoding='utf-8'))
            self.assertIn('["animatedWeaponGripPitchDeg"]=90', path.read_text(encoding='utf-8'))
            self.assertIn('["animatedWeaponGripYawDeg"]=-15.25', path.read_text(encoding='utf-8'))
            self.assertIn('["animatedWeaponGripRollDeg"]=30', path.read_text(encoding='utf-8'))
            self.assertIn('["forwardStuds"]=-2.5', path.read_text(encoding='utf-8'))
            projection=path.read_text(encoding='utf-8')
            self.assertIn('["columnTransparencyPct"]=12.5', projection)
            self.assertIn('["weaponSlug"]="newbie_sword_01"', projection)
            self.assertIn('["rotationXDeg"]=180', projection)
            self.assertIn('["propLingerMs"]=500', projection)
            self.assertIn('["reverseAnimation"]=true', projection)
            rejected = dict(row, presentation=dict(row['presentation'], castProp={'weaponSlug':'unknown_prop'}))
            status, _ = write('/api/skills',lambda:{'revision':saved['revision'],'skill':rejected},deps)
            self.assertEqual(status,400)
            self.assertEqual(catalog.verify()['revision'],saved['revision'])
            rejected = dict(row, presentation=dict(row['presentation'],
                vfxTuning=dict(row['presentation']['vfxTuning'], columnTransparencyPct=101)))
            status, _ = write('/api/skills',lambda:{'revision':saved['revision'],'skill':rejected},deps)
            self.assertEqual(status,400)
            self.assertEqual(catalog.verify()['revision'],saved['revision'])
            rejected = dict(row, presentation=dict(row['presentation'],sound='cast|:missing:cast'))
            status, _ = write('/api/skills',lambda:{'revision':saved['revision'],'skill':rejected},deps)
            self.assertEqual(status,400)
            self.assertEqual(catalog.verify()['revision'],saved['revision'])
            rejected = dict(row, presentation=dict(row['presentation'], animatedWeaponGrip=False))
            status, _ = write('/api/skills',lambda:{'revision':saved['revision'],'skill':rejected},deps)
            self.assertEqual(status,400)
            self.assertEqual(catalog.verify()['revision'],saved['revision'])
            row['presentation'].update(animatedWeaponGripYawDeg=0, animatedWeaponGripRollDeg=0)
            status, reset = write('/api/skills',lambda:{'revision':saved['revision'],'skill':row},deps)
            self.assertEqual(status,200)
            self.assertNotIn('animatedWeaponGripYawDeg',reset['skills'][0]['presentation'])
            self.assertNotIn('animatedWeaponGripRollDeg',reset['skills'][0]['presentation'])
            self.assertEqual(reset['skills'][0]['presentation']['animatedWeaponGripPitchDeg'],90)
            self.assertTrue(reset['skills'][0]['presentation']['animatedWeaponGrip'])
            self.assertEqual(catalog.verify()['skills'][0]['presentation']['vfxTuning'],expected['vfxTuning'])
            row['presentation']['vfxTuning']['columnTransparencyPct'] = 81
            status, column_reset = write('/api/skills',lambda:{'revision':reset['revision'],'skill':row},deps)
            self.assertEqual(status,200)
            tuning = dict(expected['vfxTuning'])
            del tuning['columnTransparencyPct']
            self.assertEqual(column_reset['skills'][0]['presentation']['vfxTuning'],tuning)
            self.assertEqual(catalog.verify()['skills'][0]['presentation']['vfxTuning'],tuning)
            self.assertNotIn('columnTransparencyPct', path.read_text(encoding='utf-8'))
            row['presentation'] = {}
            status, detached = write('/api/skills',lambda:{'revision':column_reset['revision'],'skill':row},deps)
            self.assertEqual(status,200)
            self.assertNotIn('presentation',detached['skills'][0])
            self.assertNotIn('presentation',catalog.verify()['skills'][0])
            self.assertEqual(catalog.verify()['skills'][1],untouched)
