"""Rarity naming and migrations, exercising disposable SQLite stores only."""
from contextlib import contextmanager
import copy
import json
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services import game_balance, monster_evolution, monster_rarity_balance, rarity_contract
from monster_spawn_store import MonsterSpawnStore
from weapon_store import WeaponStore

EXPECTED = ('uncommon', 'rare', 'mystic', 'immortal', 'hero')
LEGACY_SQL = """CREATE TABLE monster_evolution_drafts(
    variant_id TEXT PRIMARY KEY, base_slug TEXT NOT NULL, tier TEXT NOT NULL
    CHECK(tier IN ('origin','hard','rare','mystic','immortal','hero')),
    revision INTEGER NOT NULL CHECK(revision > 0),
    appearance_json TEXT NOT NULL, source_signature TEXT NOT NULL, updated_at REAL NOT NULL,
    enabled INTEGER NOT NULL DEFAULT 1 CHECK(enabled IN (0,1)),
    preview_json TEXT NOT NULL DEFAULT '{}', UNIQUE(base_slug,tier))"""


class RarityContract(unittest.TestCase):
    def test_exact_vocabulary_and_stat_preserving_balance_export(self):
        self.assertEqual(rarity_contract.TIERS, EXPECTED)
        self.assertEqual(game_balance.RARITIES, ('common', *EXPECTED))
        self.assertEqual(monster_rarity_balance.PROFILES, ('origin', *EXPECTED))
        old = json.loads((ROOT / 'config/balance/gameplay.json').read_text(encoding='utf-8'))
        offsets = old['monsterRarityOffsets']
        if 'uncommon' in offsets:
            offsets['hard'] = offsets.pop('uncommon')
        old['weapons'][0]['rarity'] = 'mythical'
        old['weapons'][1]['rarity'] = 'legendary'
        old['weapons'][2]['rarity'] = 'immortal'
        untouched = copy.deepcopy(old)
        new = game_balance.migrate_saved_rarities(old)
        self.assertEqual(old, untouched)
        self.assertEqual([row['rarity'] for row in new['weapons'][:3]], ['mystic','hero','immortal'])
        self.assertEqual(new['monsterRarityOffsets']['uncommon'], old['monsterRarityOffsets']['hard'])
        self.assertEqual({k:v for k,v in new.items() if k not in ('monsterRarityOffsets','weapons')},
                         {k:v for k,v in old.items() if k not in ('monsterRarityOffsets','weapons')})
        self.assertEqual([{k:v for k,v in row.items() if k!='rarity'} for row in old['weapons']],
                         [{k:v for k,v in row.items() if k!='rarity'} for row in new['weapons']])
        exported = game_balance.render(new)
        self.assertIn('["rarityTiers"] = table.freeze({\n        "uncommon",\n        "rare",\n        "mystic",\n        "immortal",\n        "hero",', exported)
        self.assertNotIn('"hard"',exported)
        self.assertEqual(game_balance.migrate_saved_rarities(new), new)
        with self.assertRaises(ValueError):
            game_balance.validate(old)
        with self.assertRaisesRegex(ValueError, 'Duplicate monster rarity'):
            rarity_contract.migrate_offsets({'hard':9,'uncommon':9})

    def test_weapon_model_migration_preserves_publication_and_revisions(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            before = WeaponStore(path)
            vals = [('rare_asset','legendary'),('magic_asset','mythical'),('old_immortal','immortal')]
            with before.connect() as db:
                db.executemany("""INSERT INTO weapons
                    (slug,name_en,weapon_type,rarity,model_asset_id,revision,created_at,updated_at)
                    VALUES(?,'Test','sword',?,'321',17,12,13)""",vals)
                db.execute("""INSERT INTO weapon_publications
                    (weapon_slug,kind,weapon_revision,asset_id,operation_path,sha256,moderation_state,published_at)
                    VALUES('rare_asset','model',17,'321','operations/safe','hash','Approved',12)""")
            old = {r['slug']: r for r in before.list()}
            old_history = before.publications('rare_asset')
            after = WeaponStore(path)
            expected = {'rare_asset':'hero','magic_asset':'mystic','old_immortal':'immortal'}
            for slug, tier in expected.items():
                self.assertEqual(after.get(slug), {**old[slug],'rarity':tier})
            self.assertEqual(after.publications('rare_asset'), old_history)
            self.assertEqual([r['rarity'] for r in after.list()],['mystic','immortal','hero'])
            manifest = after.snapshot()
            self.assertEqual(manifest['options']['rarities'],['common',*EXPECTED])
            runtime = (path/'src/shared/weapon/WeaponRegistry.luau').read_text(encoding='utf-8')
            self.assertNotRegex(runtime,r'mythical|legendary')
            after._init()
            self.assertEqual(after.snapshot(),manifest)
            with self.assertRaises(ValueError):
                after._validate_identity(dict(nameEn='Old',weaponType='sword',rarity='legendary'))

    def test_tint_schema_migration_updates_only_tier_and_preserves_opaque_identity(self):
        db = sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        db.row_factory = sqlite3.Row
        appearance = '{"atlases":{"atlas":{}},"processorVersion":"tint-lab-v4-exact","schemaVersion":1}'
        db.execute(LEGACY_SQL)
        old = ('goblin_hard','goblin','hard',4,appearance,'same-file',37.1,1,'{"same":true}')
        db.execute('INSERT INTO monster_evolution_drafts VALUES(?,?,?,?,?,?,?,?,?)',old)
        db.execute('CREATE TABLE monsters(slug TEXT PRIMARY KEY)')
        db.commit()
        monster_evolution.init(db)
        monster_evolution.init(db)
        expected = (*old[:2],'uncommon',*old[3:])
        self.assertEqual(tuple(db.execute('SELECT * FROM monster_evolution_drafts').fetchone()), expected)
        with self.assertRaises(sqlite3.IntegrityError):
            db.execute('INSERT INTO monster_evolution_drafts VALUES(?,?,?,?,?,?,?,?,?)',('another_hard','another',*old[2:]))
        db.rollback()
        class Store:
            @contextmanager
            def connect(_):
                with db: yield db
        payload={'baseMonsterId':'goblin','tier':'uncommon','expectedRevision':4,'baseRevision':2,'appearance':{}}
        with patch.object(monster_evolution,'_base',return_value={'status':'PUBLISHED','revision':2}), \
             patch.object(monster_evolution,'_signature',return_value='same-file'), \
             patch.object(monster_evolution,'_sources',return_value={'atlas':{}}), \
             patch.object(monster_evolution,'_appearance',return_value=json.loads(appearance)), \
             patch.object(monster_evolution,'_view',side_effect=lambda store,conn,row:dict(row)):
            got = monster_evolution._save(Store(),payload)
            self.assertEqual((got['variant_id'],got['tier'],got['revision']),('goblin_hard','uncommon',4))
            with self.assertRaisesRegex(ValueError,'invalid base monster or tier'):
                monster_evolution._save(Store(),{**payload,'tier':'hard'})
        self.assertEqual(db.execute('select count(*) from monster_evolution_drafts').fetchone()[0],1)

    def test_mixed_legacy_tint_table_fails_without_losing_rows(self):
        db = sqlite3.connect(':memory:')
        self.addCleanup(db.close)
        schema = LEGACY_SQL.replace("'hard'","'hard','uncommon'")
        db.execute(schema)
        rows=[('toad_'+tier,'toad',tier,1,'{}','same',0,1,'{}') for tier in ('hard','uncommon')]
        db.executemany('INSERT INTO monster_evolution_drafts VALUES(?,?,?,?,?,?,?,?,?)',rows)
        db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            monster_evolution.init(db)
        self.assertEqual(db.execute('SELECT * FROM monster_evolution_drafts ORDER BY tier').fetchall(),rows)
        self.assertEqual(db.execute("SELECT sql FROM sqlite_master WHERE name='monster_evolution_drafts'").fetchone()[0],schema)

    def test_old_spawn_json_migrates_without_marker_edits(self):
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp)
            p=path/'assets/manifests/monster-spawns.json'
            p.parent.mkdir(parents=True)
            data={'schemaVersion':1,'project':'game1','records':{'one':{
                'spawnId':'one','monsterSlug':'goblin','rarity':'hard','homeRadiusStuds':150,
                'placeId':41,'position':{'x':10,'y':20,'z':30},'yawDegrees':45,'enabled':True,
            }}}
            raw=json.dumps(data,indent=2).encode()
            p.write_bytes(raw)
            store=MonsterSpawnStore(path,None,None,None)
            new=json.loads(p.read_bytes())
            self.assertEqual(new['records']['one'],{**data['records']['one'],'rarity':'uncommon'})
            self.assertEqual(p.with_suffix('.rarity.backup.json').read_bytes(),raw)
            self.assertEqual(store._fingerprint(data['records']['one']),store._fingerprint(new['records']['one']))
            before=p.read_bytes()
            store._ensure()
            self.assertEqual(p.read_bytes(),before)


if __name__ == '__main__':
    unittest.main()
