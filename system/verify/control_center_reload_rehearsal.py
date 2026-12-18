"""Disposable restart rehearsal for Items and shared atlas composition only."""
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory
from urllib.request import build_opener, ProxyHandler
from uuid import uuid4
from studio_economy_isolated import EconomyInventory, ROOT, seed_catalog, temporary_postgres
from services.economy_catalog import EconomyCatalog
from services.item_catalog import ItemCatalog
from services.texture_atlas_registry import AtlasRegistry
from weapon_store import WeaponStore
from arrow_store import ArrowStore
from monster_store import MonsterStore
from location_asset_store import LocationAssetStore


def main():
    with temporary_postgres() as database, TemporaryDirectory(prefix='game1-rehearsal-') as name, ThreadPoolExecutor(max_workers=1) as pool:
        scratch = Path(name)
        sqlite_dir = scratch / '.control-center'; sqlite_dir.mkdir()
        full = database.migrations
        old = scratch/'before-009'; old.mkdir()
        for migration in full.glob('00[1-8]_*.sql'): shutil.copyfile(migration,old/migration.name)
        database.migrations=old
        wood, axe = seed_catalog(scratch,database)
        inv=EconomyInventory(database,30)
        actor=str(uuid4()); assert inv.adjust(str(uuid4()),'fixture:wallet-rehearsal',actor,121,{}, {wood:4})['ok']
        saved=inv.snapshot(actor,121)
        shared=AtlasRegistry(scratch)
        with shared.connect() as db:
            db.execute('INSERT INTO texture_atlas_families(id,atlas_key,created_at) VALUES(1,?,1)', ('rehearsal',))
            db.execute("""INSERT INTO texture_atlas_variants(id,family_id,width,height,filename,original_filename,source_path,
              source_sha256,uses_alpha,published_id,published_sha256,moderation_state,created_at)
              VALUES(1,1,1024,1024,'r.png','r.png','assets/source/r.png','sha',0,'1234567','sha','APPROVED',1)""")
        weapon=WeaponStore(scratch,atlases=shared); arrow=ArrowStore(scratch,atlases=shared)
        fb=scratch/'rehearsal.fbx';fb.write_bytes(b'; Scratch placeholder for metadata only')
        weapon.register({'slug':'fixture_hammer','nameEn':'Fixture hammer','weaponType':'sword','rarity':'common','modelSourcePath':str(fb)})
        arrow.register({'name':'test','slug':'test','modelSourcePath':str(fb),'penetrationStuds':0.3})
        weapon.select_atlas('fixture_hammer',1,0); arrow.select_atlas('test',1,0)
        store=EconomyCatalog(scratch,weapon);store.database=database
        axe_row = next(x for x in ItemCatalog(scratch).load()['items'] if x['id']==axe)
        copy=dict(axe_row);copy.pop('id');copy.update(slug='fixture_pickaxe',modelSlug='fixture_hammer',balanceId='weapon_035')
        store.save(dict(revision=store.snapshot()['revision'],item=copy,id=None))
        watched=['assets/manifests/weapons.json','assets/manifests/arrows.json','src/shared/weapon/WeaponRegistry.luau',
                 'src/shared/weapon/ArrowRegistry.luau','assets/manifests/items.json','src/shared/items/ItemCatalog.luau']
        def hashes(): return {f:sha256((scratch/f).read_bytes()).hexdigest() for f in watched}
        before=hashes()
        original_manifest=ItemCatalog(scratch).load()
        # Reproduce the old intermediate overwrite on the scratch only.
        WeaponStore(scratch); ArrowStore(scratch)
        old_exports=hashes(); assert before['assets/manifests/weapons.json']!=old_exports['assets/manifests/weapons.json']
        assert before['assets/manifests/arrows.json']!=old_exports['assets/manifests/arrows.json']
        weapon.export();arrow.export();assert hashes()==before
        def pg_state():
            with database.connect() as db:
                sql = "SELECT xmin::text AS version, item_id, revision, balance_id FROM economy_weapon_balance_revisions ORDER BY balance_id"
                grades = "SELECT xmin::text AS version, item_id, revision, grade_code FROM economy_weapon_grade_revisions ORDER BY item_id"
                return db.execute(sql).fetchall(),db.execute(grades).fetchall()
        previous=pg_state()
        database.migrations=full
        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                assert self.path=='/api/items'
                value=json.dumps(self.server.catalog.snapshot()).encode('utf-8')
                self.send_response(200);self.send_header('Content-Type','application/json');self.end_headers();self.wfile.write(value)
            def log_message(self,*args): pass
        for restart in range(2):
            shared=AtlasRegistry(scratch)
            weapon=WeaponStore(scratch,atlases=shared);arrow=ArrowStore(scratch,atlases=shared)
            MonsterStore(scratch,kind='npc',atlases=shared);locations=LocationAssetStore(scratch,atlases=shared)
            assert locations.atlases is shared
            catalog=EconomyCatalog(scratch,weapon);catalog.database=database;catalog.initialize()
            current_hashes=hashes()
            changed=[key for key,digest in before.items() if current_hashes[key]!=digest]
            current_pg=pg_state()
            print('DIFFERENCES',restart+1,changed,'PG_WRITES',current_pg!=previous,flush=True)
            if restart==0:
                current_manifest=ItemCatalog(scratch).load()
                assert changed==['assets/manifests/items.json'] and current_manifest['items']==original_manifest['items'], changed
                print('ITEMS_REVISION_ONLY',original_manifest['revision'],current_manifest['revision'],flush=True)
                before=current_hashes
            else:
                assert not changed, changed
            assert current_pg==previous,(current_pg,previous)
            assert inv.snapshot(actor,121)==saved
            with database.connect() as db:
                versions={r['name'] for r in db.execute('SELECT name FROM economy_schema_versions')}
                assert len(versions)==9 and '009_npc_purchase_quests.sql' in versions
                assert db.execute('SELECT count(*) AS n FROM economy_purchase_quests').fetchone()['n']==0
            with ThreadingHTTPServer(('127.0.0.1',0),Handler) as server:
                server.catalog=catalog; running=pool.submit(server.serve_forever)
                try:
                    opener=build_opener(ProxyHandler({}))
                    result=json.load(opener.open(f'http://127.0.0.1:{server.server_port}/api/items',timeout=5))
                    assert result['options']['profileTypes']['weapon_035']=='axe'
                    assert result['options']['modelTypes']['fixture_hammer']=='sword'
                    assert next(x for x in result['items'] if x['slug']=='fixture_pickaxe')['balanceId']=='weapon_035'
                finally: server.shutdown();running.result(5)
            print('STARTUP_REHEARSAL',restart+1,'no item-content or atlas changes, balance/grade tuple versions unchanged, 009 empty, HTTP 200')


if __name__=='__main__':
    main()
