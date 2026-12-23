"""Four-digit profiles and referential integrity; old snapshots migrate only at storage ingress."""
from copy import deepcopy
import json
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from services import game_balance, monster_identity, quest_definitions
from services.quest_drafts import QuestDrafts
from services.quest_dialog_catalog import QuestDialogCatalog

class MonsterIds(unittest.TestCase):
    def test_explicit_migration_preserves_all_values(self):
        current=game_balance.load(ROOT)
        self.assertEqual([r['id'] for r in current['monsters']],[f'monster_{i:04d}' for i in range(1,len(current['monsters'])+1)])
        new=deepcopy(current);new['monsters']=new['monsters'][:70]
        ids={r['id'] for r in new['monsters']}
        for k in ('monsterModels','monsterLoot','monsterDebuffs'):new[k]={i:v for i,v in new[k].items() if i in ids}
        old=deepcopy(new);old['schemaVersion']=12
        for row in old['monsters']: row['id']='monster_'+row['id'].split('_')[1][1:]
        for k in ('monsterModels','monsterLoot','monsterDebuffs'):
            old[k]={'monster_'+i.split('_')[1][1:]:v for i,v in old[k].items()}
        before=deepcopy(old)
        self.assertEqual(game_balance.migrate_saved_rarities(old),new)
        self.assertEqual(old,before)
        self.assertEqual(game_balance.migrate_saved_rarities(new),new)
        self.assertEqual([r['id'] for r in new['monsters']],[f'monster_{i:04d}' for i in range(1,71)])
        with self.assertRaises(ValueError):game_balance.validate(old)
        old['monsters'][0]['id']='monster_002'
        with self.assertRaises(ValueError):game_balance.migrate_saved_rarities(old)

    def test_spawns_and_quests_only_change_target_fields(self):
        old={'monster_036':'monster_0036'}
        source={'records':{'spawn':{'balanceId':'monster_036','position':{'x':1},'updatedAtUtc':'old'}}}
        result=monster_identity.migrate_spawns(source,old,'now')
        self.assertEqual(result['records']['spawn'],{'balanceId':'monster_0036','position':{'x':1},'updatedAtUtc':'now'})
        self.assertEqual(source['records']['spawn']['balanceId'],'monster_036')
        catalog={'revision':40,'questDefinitions':{'q':{'version':1,'dialogs':{'offer':'monster_036'},'objectives':[{'type':'kill','targetId':'monster_036','count':3}]}}}
        got,n=monster_identity.migrate_quest_targets(catalog,old)
        self.assertEqual(n,1);self.assertEqual(got['revision'],41)
        row=got['questDefinitions']['q']
        self.assertEqual(row['version'],1);self.assertEqual(row['dialogs']['offer'],'monster_036')
        self.assertEqual(row['objectives'][0]['targetId'],'monster_0036')
        self.assertEqual(monster_identity.migrate_quest_targets(got,old),(got,0))

    def test_actual_live_content_graph(self):
        data=game_balance.load(ROOT);ids={r['id'] for r in data['monsters']}
        spawns=json.loads((ROOT/'assets/manifests/monster-spawns.json').read_text(encoding='utf8'))
        for row in spawns['records'].values():
            if row.get('balanceId'):self.assertIn(row['balanceId'],ids)
        refs={m['id'] for m in quest_definitions.world_references(ROOT)['monsters']}
        draft=QuestDrafts(ROOT).read()
        active=QuestDialogCatalog(ROOT).read()
        def visit(value):
            if isinstance(value,dict):
                if value.get('type')=='kill':self.assertIn(value['targetId'],refs)
                for child in value.values():visit(child)
            elif isinstance(value,list):
                for child in value:visit(child)
        visit(draft);visit(active)
        for key in ('monsterModels','monsterLoot','monsterDebuffs'): self.assertFalse(set(data[key])-ids)

if __name__=='__main__':unittest.main()
