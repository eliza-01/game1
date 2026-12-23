"""Profile-owned rarity: real store and immutable spawn projection."""
import json
import unittest
from test_m560_studio_monster_spawns import StudioSpawnTests
from services import game_balance, rarity_contract

class RarityAuthoring(unittest.TestCase):
    setUp=StudioSpawnTests.setUp
    def test_six_tiers_inherit_from_only_database(self):
        saved=self.store.studio_apply(self.payload)['record']
        before=self.store.manifest_path.read_bytes()
        registry=self.store.registry_path.read_bytes()
        original=dict(self.toad)
        for tier in rarity_contract.MONSTER_PROFILES:
            self.toad['rarity']=tier
            self.source.write_text(json.dumps(self.data),encoding='utf8')
            (self.root/'src/shared/balance/BalanceRegistry.luau').write_text(game_balance.render(self.data),encoding='utf8')
            catalog=self.store.studio_catalog()
            self.assertEqual(catalog['records'][0]['rarity'],tier)
            self.assertEqual(catalog['monsterRarities'],list(rarity_contract.MONSTER_PROFILES))
            self.assertEqual(self.toad,{**original,'rarity':tier})
            self.assertEqual(self.store.manifest_path.read_bytes(),before)
            self.assertEqual(self.store.registry_path.read_bytes(),registry)
        with self.assertRaises(ValueError):
            self.store.studio_apply({**self.payload,'rarity':'hero','expectedUpdatedAtUtc':saved['updatedAtUtc']})
        with self.assertRaises(ValueError):
            self.store.database_update({'updates':[{'spawnId':saved['spawnId'],'expectedUpdatedAtUtc':saved['updatedAtUtc'],'changes':{'rarity':'hero'}}]})
        self.assertEqual(self.store.manifest_path.read_bytes(),before)
        self.assertNotIn('"rarity"',registry.decode())
    def test_validate_rejects_bad_rarity(self):
        for tier in ('origin','hard','random',None):
            self.toad['rarity']=tier
            with self.assertRaises(ValueError):game_balance.validate(self.data)

if __name__=='__main__':unittest.main()
