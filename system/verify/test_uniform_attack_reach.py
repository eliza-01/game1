"""Uniform basic-attack reach: authoring migration operates on each store once."""
from pathlib import Path
import sys
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import game_balance, actor_range_migration
from sqlite_connection import connect as connect_sqlite

class Store:
    def __init__(self,path): self.path=path; self.exports=0
    def connect(self): return connect_sqlite(self.path)
    def export(self): self.exports+=1

class UniformAttackReach(unittest.TestCase):
    def test_asset_store_migration_is_once_only(self):
        with tempfile.TemporaryDirectory() as temp:
            main=Store(Path(temp)/'main.db'); weapons=Store(main.path); npc=Store(Path(temp)/'npc.db')
            for store in (main,npc):
                with store.connect() as c:
                    c.execute('CREATE TABLE monster_behavior (attack_radius_studs REAL)')
                    c.executemany('INSERT INTO monster_behavior VALUES (?)',[(3,),(10,)])
            with main.connect() as c:
                c.execute('CREATE TABLE weapons (weapon_type TEXT, attack_radius_studs REAL)')
                c.executemany('INSERT INTO weapons VALUES (?,?)',[('sword',7),('bow',40),('fishing_rod',7)])
            actor_range_migration.apply_attack_reach(weapons,main,npc)
            with main.connect() as c:
                self.assertEqual(c.execute('SELECT * FROM weapons').fetchall()[0][1],10)
                self.assertEqual(c.execute('SELECT attack_radius_studs FROM weapons ORDER BY rowid').fetchall()[1][0],43)
                self.assertEqual(c.execute("SELECT attack_radius_studs FROM weapons WHERE weapon_type='fishing_rod'").fetchone()[0],7)
                self.assertEqual([r[0] for r in c.execute('SELECT * FROM monster_behavior')],[6,13])
                c.execute('UPDATE monster_behavior SET attack_radius_studs=20 WHERE rowid=1')
            actor_range_migration.apply_attack_reach(weapons,main,npc)
            with main.connect() as c:
                self.assertEqual([r[0] for r in c.execute('SELECT * FROM monster_behavior')],[20,13])
                self.assertEqual([r[0] for r in c.execute('SELECT attack_radius_studs FROM weapons ORDER BY rowid')],[10,43,7])
            with npc.connect() as c:
                self.assertEqual([r[0] for r in c.execute('SELECT * FROM monster_behavior')],[6,13])
            self.assertEqual((weapons.exports,main.exports,npc.exports),(1,1,1))

    def test_project_uses_authored_radius_no_wolf_override(self):
        game_balance.load(ROOT)
        self.assertFalse((ROOT/'src/server/monster/MonsterAttackOrigin.luau').exists())
        self.assertNotIn('MonsterAttackOrigin',(ROOT/'src/server/monster/MonsterSpawnerService.luau').read_text(encoding='utf-8'))
        self.assertIn('Range = 10,',(ROOT/'src/shared/combat/AttackConfig.luau').read_text(encoding='utf-8'))
