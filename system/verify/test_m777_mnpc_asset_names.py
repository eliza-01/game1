"""M777: canonical file names, immutable identities and offline migration."""
from pathlib import Path
import hashlib
import sqlite3
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from mnpc_asset_naming import model_slug
from monster_animation_store import MonsterAnimationStore, classify, filename_rules
from monster_store import MonsterStore
from migrate_mnpc_asset_names_m777 import apply, plan, preflight, _safe_file
from sqlite_connection import connect as connect_sqlite
from npc_animation_taxonomy import filename as npc_filename


def digest(data):
    return hashlib.sha256(data).hexdigest()


class NamingM777(unittest.TestCase):
    def test_roundtrip_exact_variant(self):
        for slug, canonical in [('mandragora', 'mandragora_01'), ('wooden_guardian', 'wooden_guardian_01'), ('guard_02', 'guard_02')]:
            self.assertEqual(model_slug(slug), canonical)
            for npc in (False, True):
                for row in filename_rules(slug, npc):
                    name = row['canonicalFilename']
                    self.assertTrue(name.startswith(canonical + '_'), name)
                    parsed = classify(Path(name), slug, npc)
                    self.assertEqual(parsed['slot'], row['slot'])
                    self.assertEqual(parsed['variant'], int(row['variants']))
        for state in ('combat_idle', 'death', 'idle', 'run', 'walk'):
            self.assertEqual(classify(Path(f'mandragora_01_{state}.rbxm'), 'mandragora')['slot'], state)
        self.assertIsNone(classify(Path('mandragora_02_idle.rbxm'), 'mandragora'))
        self.assertIsNone(classify(Path('guard_01_base_idle.rbxm'), 'guard_02', True))
        self.assertIsNone(classify(Path('warsmith_02_base_idle.rbxm'), 'warsmith', True))
        self.assertEqual(classify(Path('mandragora_attack_02.rbxm'), 'mandragora')['variant'], 2)
        self.assertEqual(classify(Path('idle.rbxm'), 'mandragora')['slot'], 'idle')
        self.assertEqual(npc_filename('guard_02', 'base', 'idle', 0), 'guard_02_base_idle.rbxm')

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.stores = {}
        self.anims = {}
        for kind, slug in [('monster', 'gremlin'), ('npc', 'guard_01')]:
            store = self.stores[kind] = MonsterStore(self.root, kind)
            old = f'assets/source/{kind}s/{slug}/model/{slug}.fbx'
            p = self.root / old
            p.parent.mkdir(parents=True)
            p.write_bytes(b'original mesh bytes')
            with store.connect() as db:
                db.execute('''INSERT INTO monsters(slug,name_en,name_ru,model_source_path,model_prepared_path,
                    model_sha256,model_published_sha256,model_asset_id,created_at,updated_at,skeleton_signature)
                    VALUES(?,?,?,?,?,?,?,?,?,?,?)''', (slug, 'Guard 01' if kind == 'npc' else 'Gremlin', '', old, old,
                    digest(p.read_bytes()), digest(p.read_bytes()), '123', 1, 2, 'sig'))
            anim = self.anims[kind] = MonsterAnimationStore(self.root, kind)
            inbox = self.root / (kind + '_inbox')
            inbox.mkdir()
            external = inbox / (f'{slug}_base_idle.rbxm' if kind == 'npc' else f'{slug}_idle.rbxm')
            external.write_bytes(b'original animation bytes')
            clip_id = anim.scan_folder(slug, str(inbox))['items'][0]['clipId']
            # Reconstruct a real legacy managed basename, not just legacy external input.
            with anim.connect() as db:
                row = db.execute('SELECT * FROM monster_animation_clips WHERE id=?', (clip_id,)).fetchone()
                new = self.root / row['source_path']
                old = new.with_name('base_idle.rbxm' if kind == 'npc' else 'idle.rbxm')
                new.replace(old)
                path = old.relative_to(self.root).as_posix()
                db.execute('''UPDATE monster_animation_clips SET name=?,source_path=?,prepared_path=?,asset_id='987',
                    published_sha256=sha256,revision=3,published_at=9 WHERE id=?''', (old.stem,path,path,clip_id))
            anim.export()
            store.export()

    def state(self):
        result = {}
        for kind, store in self.stores.items():
            with store.connect() as db:
                for table in ('monsters', 'monster_animation_clips', 'monster_animation_bindings',
                              'monster_animation_publications', 'monster_stats', 'monster_behavior', 'monster_publications'):
                    result[kind, table] = [dict(r) for r in db.execute(f'SELECT * FROM {table}')]
        return result

    def test_migration_preserves_ids_and_runtime_registry(self):
        before = self.state()
        runtime = {p: p.read_bytes() for p in (self.root/'src/shared').rglob('*.luau')}
        changes = plan(self.root)
        self.assertEqual(len(changes), 3)  # numbered guard FBX already canonical
        self.assertFalse(preflight(self.root, changes))
        result = apply(self.root)
        self.assertEqual(result['changes'], 3)
        self.assertTrue((Path(result['backup']) / 'game1.db').is_file())
        self.assertTrue((Path(result['backup']) / 'game1_npcs.db').is_file())
        after = self.state()
        for key, rows in before.items():
            for old, new in zip(rows, after[key]):
                excluded = {'model_source_path','model_prepared_path'} if key[1]=='monsters' else (
                    {'name','source_path','prepared_path'} if key[1]=='monster_animation_clips' else set())
                self.assertEqual({k:v for k,v in old.items() if k not in excluded},
                                 {k:v for k,v in new.items() if k not in excluded})
        for c in changes:
            self.assertFalse((self.root/c.old).exists())
            self.assertEqual(digest((self.root/c.new).read_bytes()), c.digest)
            self.assertEqual(digest((Path(result['backup'])/c.old).read_bytes()), c.digest)
        for kind, store in self.stores.items():
            store.export()
            self.anims[kind].export()
        for p, content in runtime.items():
            self.assertEqual(p.read_bytes(),content,p)
        self.assertEqual(apply(self.root)['changes'], 0)
        for kind, slug in [('monster','gremlin'),('npc','guard_01')]:
            inbox = self.root / (kind + '_inbox')
            file = next(inbox.iterdir())
            renamed = inbox / (f'{slug}_base_idle.rbxm' if kind=='npc' else 'gremlin_01_idle.rbxm')
            file.rename(renamed)
            report = self.anims[kind].scan_folder(slug, str(inbox))
            self.assertEqual(report['unchanged'],1)
            row = self.anims[kind].snapshot(slug)['items'][0]
            self.assertEqual(row['asset_id'],'987')
            self.assertEqual(row['status'],'PUBLISHED')
            self.assertEqual(row['revision'],3)

    def test_preflight_canonical_root_alias_and_managed_boundary(self):
        changes = plan(self.root)
        # Reproduce mismatched lexical vs resolved paths on every OS, even
        # where Windows 8.3 aliases are not available.
        alias = self.root / '..' / self.root.name
        self.assertFalse(preflight(alias, changes))
        self.assertEqual(_safe_file(alias, changes[0].old),
                         self.root.resolve() / changes[0].old)
        with self.assertRaisesRegex(ValueError, 'path escapes managed assets'):
            _safe_file(alias, 'assets/source/../../outside.fbx')

    def test_conflict_blocks_everything(self):
        before = self.state()
        changes = plan(self.root)
        dest = self.root / changes[-1].new
        dest.write_bytes(b'conflicting content')
        with self.assertRaisesRegex(ValueError,'migration blocked'):
            apply(self.root)
        self.assertEqual(before,self.state())
        for c in changes:
            self.assertTrue((self.root/c.old).is_file())
        self.assertEqual(dest.read_bytes(),b'conflicting content')

    def test_failure_after_first_move_rolls_back_both_databases_and_files(self):
        before = self.state()
        changes = plan(self.root)
        original = Path.replace
        counter = 0
        def fail_second(p, target):
            nonlocal counter
            if 'backups' in Path(target).parts:
                counter += 1
                if counter == 2:
                    raise OSError('injected move failure')
            return original(p,target)
        with patch.object(Path,'replace',fail_second), self.assertRaisesRegex(OSError,'injected'):
            apply(self.root)
        self.assertEqual(before,self.state())
        for c in changes:
            self.assertEqual(digest((self.root/c.old).read_bytes()),c.digest)
            self.assertFalse((self.root/c.new).exists())

    def test_duplicate_scan_is_not_overwrite(self):
        inbox=self.root/'monster_inbox'
        (inbox/'gremlin_01_idle.rbxm').write_bytes(b'another animation')
        result=self.anims['monster'].scan_folder('gremlin',str(inbox))
        self.assertEqual(result['recognized'],0)
        self.assertEqual(len(result['unassigned']),2)


class SpeciesM777(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory(); self.addCleanup(temp.cleanup)
        self.root=Path(temp.name)
        self.monsters=MonsterStore(self.root)
        self.npcs=MonsterStore(self.root, 'npc')
        with self.npcs.connect() as db:
            for slug, hp, name in [('guard_01',3000,'Guard 01'),('guard_02',100,'Guard 02'),('warsmith_01',200,'Warsmith')]:
                db.execute('INSERT INTO monsters(slug,name_en,created_at,updated_at,model_asset_id) VALUES(?,?,1,1,?)',(slug,name,str(hp)))
                db.execute('INSERT INTO monster_stats VALUES(?,?,?)',(slug,'MaxHP',hp))
                db.execute('INSERT INTO monster_behavior(monster_slug,retaliate_when_attacked) VALUES(?,1)',(slug,))
        for kind in ('monster','npc'):
            MonsterAnimationStore(self.root,kind)

    def test_conflict_preserved_and_explicit_reconciliation(self):
        result=apply(self.root)
        self.assertEqual(result['npcSpecies'],{'guard':'conflict','warsmith':'shared'})
        self.assertEqual(self.npcs.get('guard_01')['stats']['MaxHP'],3000)
        self.assertEqual(self.npcs.get('guard_02')['stats']['MaxHP'],100)
        self.assertEqual(self.npcs.get('warsmith_01')['stats']['MaxHP'],200)
        self.assertEqual(self.npcs.get('guard_01')['name_en'],'Guard')
        self.assertEqual(self.npcs.get('guard_02')['speciesSlug'],'guard')
        self.assertTrue(next(g for g in self.npcs.snapshot()['species'] if g['speciesSlug']=='guard')['statsConflict'])
        with self.assertRaisesRegex(ValueError,'resolve'):
            self.npcs.register({'slug':'guard_03','nameEn':'Guard','createOnly':True})
        # Ordinary model edit must not erase the old active/retired behavior.
        self.npcs.register({'slug':'guard_02','nameEn':'Guard'})
        with self.assertRaisesRegex(ValueError,'conflicting stats'):
            self.npcs.register({'slug':'guard_02','nameEn':'Guard','stats':{'MaxHP':12}})
        resolved=apply(self.root, ('guard','guard_01'))
        self.assertTrue((Path(resolved['backup'])/'game1_npcs.db').is_file())
        with connect_sqlite(Path(resolved['backup'])/'game1_npcs.db') as old:
            self.assertEqual(old.execute("SELECT value FROM monster_stats WHERE monster_slug='guard_02' AND stat_key='MaxHP'").fetchone()[0],100)
        with self.assertRaises(sqlite3.ProgrammingError):
            old.execute('SELECT 1')
        self.assertEqual(self.npcs.get('guard_02')['stats']['MaxHP'],3000)
        self.assertEqual(self.npcs.get('guard_02')['model_asset_id'],'100')
        with self.npcs.connect() as db:
            self.assertEqual([tuple(r) for r in db.execute("SELECT monster_slug,value FROM monster_stats WHERE monster_slug LIKE 'guard%' AND stat_key='MaxHP'")],[('guard',3000)])
        # A new variant inherits the shared profile, even if form defaults differ.
        model=self.root/'guard_03.fbx';model.write_bytes(b'fbx fixture')
        with patch('monster_store.analyze_character_fbx',return_value={}):
            row=self.npcs.register({'slug':'guard_03','nameEn':'Guard','createOnly':True,'modelSourcePath':str(model),'stats':{'MaxHP':42}})
        self.assertEqual(row['stats']['MaxHP'],3000)
        self.assertEqual(row['modelSlug'],'guard_03')
        self.npcs.register({'slug':'guard_03','nameEn':'Guard','stats':{'MaxHP':1234}})
        self.assertEqual(self.npcs.get('guard_01')['stats']['MaxHP'],1234)
        self.npcs.delete('guard_01')
        self.assertEqual(self.npcs.get('guard_02')['stats']['MaxHP'],1234)
        self.assertEqual(apply(self.root)['changes'],0)

    def test_new_variant_cannot_overwrite_and_default_is_first(self):
        from services.monster_models import ModelIndex
        with self.monsters.connect() as db:
            db.execute("INSERT INTO monsters(slug,name_en,created_at,updated_at) VALUES('mandragora','Mandragora',1,1)")
        with self.assertRaisesRegex(ValueError,'already belongs'):
            self.monsters.register({'slug':'mandragora_01','nameEn':'Mandragora','createOnly':True})
        model=self.root/'mandragora_02.fbx';model.write_bytes(b'fbx fixture')
        with patch('monster_store.analyze_character_fbx',return_value={}):
            row=self.monsters.register({'slug':'mandragora_02','nameEn':'Mandragora','createOnly':True,'modelSourcePath':str(model)})
        self.assertEqual(row['speciesSlug'],'mandragora')
        self.assertEqual(row['modelVariant'],2)
        self.assertTrue(row['model_source_path'].endswith('/mandragora_02.fbx'))
        index=ModelIndex(self.monsters.list());balance={'id':'m1','nameEn':'Mandragora'}
        self.assertEqual(index.direct({'monsterModels':{}},balance)['slug'],'mandragora')
        self.assertEqual(index.direct({'monsterModels':{'m1':'mandragora_02'}},balance)['slug'],'mandragora_02')
        self.assertIsNone(ModelIndex([*self.monsters.list(),{'slug':'other','name_en':'Mandragora'}]).direct({'monsterModels':{}},balance))


if __name__ == '__main__':
    unittest.main()
