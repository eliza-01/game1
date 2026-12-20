"""Activation uses the one authoritative model and leaves author-only drafts alone."""
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.quest_dialog_catalog import QuestDialogCatalog
from api import quest_dialogs


class QuestDefinitionTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        store = QuestDialogCatalog(self.root, lambda: {'groups': {'quests': {}, 'actors': {}}})
        store.path.parent.mkdir(parents=True)
        for name in ('quest-dialogs.model.json', 'npc-spawns.json', 'monster-spawns.json', 'monsters.json', 'npcs.json', 'items.json', 'options.json'):
            shutil.copyfile(ROOT / 'assets/manifests' / name, store.path.parent / name)
        balance = self.root / 'config/balance/gameplay.json'
        balance.parent.mkdir(parents=True)
        shutil.copyfile(ROOT / 'config/balance/gameplay.json', balance)
        self.store = store
        self.ctx = {'quest_dialogs': store}
        refs = store.drafts.references()
        self.npc = next(row['id'] for row in refs['npcs'] if row['placed'])
        self.monster = next(row['id'] for row in refs['monsters'] if row['placed'])
        self.assertTrue(self.monster.startswith('monster_'))
        self.gold = next(item['id'] for item in refs['items'] if item['id'] == 61)
        self.draft = {'id': 'hunt_sample', 'title': 'Охота', 'description': 'Вернитесь с победой',
                      'giverNpcId': self.npc, 'dialogs': {'offer': 'Поговорим', 'completed': 'Прими награду'},
                      'objectives': [{'id': 'hunt', 'type': 'kill', 'targetId': self.monster, 'count': 3}],
                      'rewards': {'gold': 0, 'xp': 0, 'items': [{'itemId': self.gold, 'count': 2}]}}

    def write(self, route, payload):
        return quest_dialogs.write('/api/quest-dialogs/draft/' + route, lambda: payload, self.ctx)

    def save(self, revision=0, originalId=None):
        code, result = self.write('save', {'revision': revision, 'originalId': originalId, 'draft': self.draft})
        self.assertEqual(code, 200, result)

    def activate(self, revision=1):
        return self.write('activate', {'revision': revision, 'id': self.draft['id']})

    def set_available(self, id, revision, available=False):
        action='restore' if available else 'remove'
        return quest_dialogs.write('/api/quest-dialogs/catalog/' + action,
                                   lambda: {'catalogRevision':revision,'id':id}, self.ctx)

    def apply_edit(self, draft_rev, catalog_rev, ident=None):
        return self.write('apply', {'id': ident or self.draft['id'], 'revision': draft_rev, 'catalogRevision': catalog_rev})

    def rollback_edit(self, ident, revision):
        return quest_dialogs.write('/api/quest-dialogs/catalog/rollback',
                                   lambda: {'id': ident, 'catalogRevision': revision}, self.ctx)

    def test_explicit_apply_stable_id_and_exact_repeat(self):
        self.save()
        self.assertEqual(self.activate()[0], 200)
        before = self.store.read()
        ident = self.draft['id']
        old = before['questDefinitions'][ident]
        self.assertEqual(self.apply_edit(1, before['revision'])[1]['changed'], False)
        self.draft['dialogs']['offer'] = 'New text for existing NPC.'
        self.draft['objectives'][0]['count'] = 5
        self.save(1, ident)
        raw_drafts = self.store.drafts.path.read_bytes()
        self.assertEqual(self.store.read(), before)
        self.assertEqual(self.store.authoring_drafts()['questApplyStatus'][ident], {'state':'different'})
        self.assertEqual(self.apply_edit(1, before['revision'])[0], 400)
        self.assertEqual(self.apply_edit(2, before['revision']-1)[0], 400)
        self.assertEqual(self.apply_edit(2, before['revision'], 'wrong_id')[0], 400)
        code, result = self.apply_edit(2, before['revision'])
        self.assertEqual(code, 200, result)
        self.assertTrue(result['changed'])
        self.assertEqual(result['definition']['id'],ident)
        self.assertEqual(result['definition']['version'],old['version'])
        self.assertEqual(result['definition']['objectives'][0]['count'],5)
        self.assertEqual(result['previous']['definition'],old)
        self.assertEqual(result['drafts']['questApplyStatus'][ident], {'state':'same'})
        after = self.store.read()
        self.assertEqual({k:v for k,v in after['questDefinitions'].items() if k != ident},
                         {k:v for k,v in before['questDefinitions'].items() if k != ident})
        for key in ('roles','assignments','shops','inactiveQuestDefinitions'):
            self.assertEqual(after.get(key),before.get(key))
        again = self.apply_edit(2, before['revision'])[1]
        self.assertFalse(again['changed'])
        self.assertEqual(again['revision'],after['revision'])
        self.assertEqual(self.store.read(),after)
        self.assertEqual(self.store.drafts.path.read_bytes(),raw_drafts)

    def test_swap_previous_keeps_saved_draft_and_archive_guard(self):
        self.save()
        self.assertEqual(self.activate()[0], 200)
        origin = self.store.read()
        ident = self.draft['id']
        self.draft['giverNpcId'] = next(row['id'] for row in self.store.drafts.references()['npcs']
                                      if row['placed'] and row['id'] != self.npc)
        self.draft['turnInNpcId'] = self.draft['giverNpcId']
        self.draft['dialogs']['offer'] = 'Different NPC, same ID.'
        self.save(1,ident)
        saved = self.store.drafts.path.read_bytes()
        actual = self.apply_edit(2,origin['revision'])[1]
        self.assertEqual(actual['definition']['giverNpcId'],self.draft['giverNpcId'])
        self.assertEqual(self.rollback_edit(ident,origin['revision'])[0],400)
        archived = self.set_available(ident,actual['revision'])[1]
        self.assertEqual(self.rollback_edit(ident,archived['revision'])[0],400)
        self.assertEqual(self.apply_edit(2,archived['revision'])[0],400)
        restored = self.set_available(ident,archived['revision'],True)[1]
        self.assertEqual(restored['questDefinitions'][ident],actual['definition'])
        code, result = self.rollback_edit(ident,restored['revision'])
        self.assertEqual(code,200,result)
        self.assertEqual(result['definition'],origin['questDefinitions'][ident])
        self.assertEqual(result['previous']['definition'],actual['definition'])
        self.assertEqual(result['drafts']['questApplyStatus'][ident],{'state':'different'})
        self.assertEqual(self.store.drafts.path.read_bytes(),saved)
        self.assertEqual(self.rollback_edit(ident,restored['revision'])[0],400)

    def test_apply_concurrent_post_is_replayed_without_second_write(self):
        from concurrent.futures import ThreadPoolExecutor
        self.save()
        self.assertEqual(self.activate()[0], 200)
        rev=self.store.read()['revision']
        self.draft['objectives'][0]['count']=12
        self.save(1,self.draft['id'])
        with ThreadPoolExecutor(max_workers=2) as pool:
            result=list(pool.map(lambda _:self.apply_edit(2,rev),range(2)))
        self.assertEqual([code for code,_ in result],[200,200])
        self.assertEqual(sorted(row['changed'] for _,row in result),[False,True])
        self.assertEqual(self.store.read()['revision'],rev+1)

    def test_recovery_rechecks_placed_dependencies(self):
        self.save()
        self.assertEqual(self.activate()[0], 200)
        origin = self.store.read()
        ident = self.draft['id']
        other = next(row['id'] for row in self.store.drafts.references()['npcs'] if row['placed'] and row['id']!=self.npc)
        self.draft['giverNpcId']=other
        self.draft['turnInNpcId']=other
        self.save(1,ident)
        _,result=self.apply_edit(2,origin['revision'])
        spawn=self.root/'assets/manifests/npc-spawns.json'
        fixture=json.loads(spawn.read_text(encoding='utf-8'))
        for row in fixture['records'].values():
            if row.get('npcDefinitionId')==self.npc:
                row['enabled']=False
        spawn.write_text(json.dumps(fixture),encoding='utf-8')
        before=self.store.path.read_bytes()
        self.assertEqual(self.rollback_edit(ident,result['revision'])[0],400)
        self.assertEqual(self.store.path.read_bytes(),before)

    def test_archive_atomically_moves_one_quest_and_reserves_id(self):
        self.save()
        self.assertEqual(self.activate()[0],200)
        before=self.store.read()
        raw=self.store.drafts.path.read_bytes()
        ident=self.draft['id']
        code,result=self.set_available(ident,before['revision'])
        self.assertEqual(code,200,result)
        self.assertEqual(result['questDefinitions'],{k:v for k,v in before['questDefinitions'].items() if k!=ident})
        self.assertEqual(result['inactiveQuestDefinitions'][ident],{'definition':before['questDefinitions'][ident]})
        expected={**before,'revision':before['revision']+1,'questDefinitions':result['questDefinitions'],
                  'inactiveQuestDefinitions':result['inactiveQuestDefinitions']}
        self.assertEqual(self.store.read(),expected)
        self.assertEqual(self.store.drafts.path.read_bytes(),raw)
        changed=self.store.path.read_bytes()
        self.assertEqual(self.set_available(ident,before['revision'])[0],400)
        self.assertEqual(self.set_available(ident,result['revision'])[0],400)
        self.assertEqual(self.activate()[0],400)
        self.assertEqual(self.store.path.read_bytes(),changed)
        self.draft['dialogs']['completed']='Черновик теперь другой'
        self.save(1,ident)
        self.assertEqual(self.activate(2)[0],400)
        edited_draft=self.store.drafts.path.read_bytes()
        code,restored=self.set_available(ident,result['revision'],True)
        self.assertEqual(code,200,restored)
        self.assertEqual(self.store.read(),{**before,'revision':before['revision']+2})
        self.assertEqual(self.store.drafts.path.read_bytes(),edited_draft)
        self.assertEqual(self.set_available(ident,result['revision'],True)[0],400)

    def test_archive_active_only_instant_keeps_explicit_presentation_and_legacy(self):
        raw=self.store.read()
        raw['quests']['legacy_test']={'route':{'points':[[0,0,0],[1,1,1]]}}
        self.store._persist(raw)
        self.draft={'id':'instant_archive','completionMode':'instant','giverNpcId':self.npc,
                    'objectives':[],'authorTitle':'Название награды','dialogs':{'offer':'Одна реплика'},
                    'rewards':{'items':[{'itemId':self.gold,'count':2}],'gold':0,'xp':0}}
        self.save()
        self.assertEqual(self.activate()[0],200)
        before=self.store.read()
        ident=self.draft['id']
        self.store.drafts.delete({'revision':1,'id':ident})
        drafts=self.store.drafts.path.read_bytes()
        self.assertEqual(self.set_available('legacy_test',before['revision'])[0],400)
        code,removed=self.set_available(ident,before['revision'])
        self.assertEqual(code,200,removed)
        self.assertNotIn(ident,removed['questPresentation'])
        self.assertEqual(removed['inactiveQuestDefinitions'][ident]['presentation'],{'title':'Название награды'})
        self.assertEqual(self.store.read()['quests'],before['quests'])
        code,result=self.set_available(ident,removed['revision'],True)
        self.assertEqual(code,200,result)
        self.assertEqual(self.store.read(),{**before,'revision':before['revision']+2})
        self.assertEqual(self.store.drafts.path.read_bytes(),drafts)

    def test_restore_fails_closed_when_current_npc_unplaced(self):
        self.save()
        self.assertEqual(self.activate()[0],200)
        ident=self.draft['id']
        code,result=self.set_available(ident,self.store.read()['revision'])
        self.assertEqual(code,200,result)
        path=self.store.path.parent/'npc-spawns.json'
        data=json.loads(path.read_text(encoding='utf-8'))
        for row in data['records'].values():
            if row.get('npcDefinitionId')==self.npc:
                row['enabled']=False
        path.write_text(json.dumps(data),encoding='utf-8')
        before=self.store.path.read_bytes()
        self.assertEqual(self.set_available(ident,result['revision'],True)[0],400)
        self.assertEqual(self.store.path.read_bytes(),before)

    def test_exact_authoritative_record_and_idempotent_activation(self):
        original = self.store.read()
        self.save()
        self.assertEqual(self.store.read(), original)
        status, response = self.activate()
        self.assertEqual(status, 200, response)
        data = self.store.read()
        row = data['questDefinitions'][self.draft['id']]
        self.assertEqual(response['definition'], row)
        self.assertEqual(row['version'], 1)
        self.assertEqual(row['turnInNpcId'], self.npc)
        self.assertEqual(row['objectives'], self.draft['objectives'])
        self.assertEqual(row['dialogs']['offer'], 'Поговорим')
        self.assertEqual(row['dialogs']['completed'], 'Прими награду')
        self.assertEqual(row['rewards'], {'items': [{'itemId': 61, 'count': 2}]})
        self.assertEqual({k:v for k,v in data.items() if k not in ('revision','questDefinitions')},
                         {k:v for k,v in original.items() if k not in ('revision','questDefinitions')})
        written = self.store.path.read_bytes()
        mt = self.store.path.stat().st_mtime_ns
        self.assertEqual(self.activate()[0], 200)
        self.assertEqual((self.store.path.read_bytes(), self.store.path.stat().st_mtime_ns), (written, mt))
        self.draft['objectives'][0]['count'] = 7
        self.save(1, self.draft['id'])
        self.assertEqual(self.activate(2)[0], 400)
        self.assertEqual(self.store.path.read_bytes(), written)
        self.assertEqual(self.write('delete', {'revision': 2, 'id': self.draft['id']})[0], 200)
        self.assertEqual(self.store.path.read_bytes(), written)

    def test_legacy_possession_and_require_remain_draft_only(self):
        original = self.store.path.read_bytes()
        for index, objective in enumerate((
            {'id': 'x', 'type': 'possess', 'itemId': self.gold, 'count': 2},
            {'id': 'x', 'type': 'talk', 'targetId': self.npc, 'count': 1,
             'dialogText': 'Держи', 'itemActions': {'require': [{'itemId': self.gold, 'count': 1}]}},
        ), 1):
            self.draft['objectives'] = [objective]
            self.save(index - 1, self.draft['id'] if index > 1 else None)
            self.assertEqual(self.activate(index)[0], 400)
            self.assertEqual(self.store.drafts.read()['drafts'][0]['objectives'], [objective])
            self.assertEqual(self.store.path.read_bytes(), original)

    def test_talk_exact_multiple_materials_two_tools_terminal_and_separate_finishes(self):
        rows = {'take': [{'itemId': ident, 'count': 2} for ident in (2, 3, 4, 61)],
                'give': [{'itemId': ident, 'count': 1} for ident in (39, 41)]}
        objective = {'id': 'trade', 'type': 'talk', 'targetId': self.npc, 'count': 1,
                     'dialogText': 'Одна финальная реплика.', 'itemActions': rows}
        self.draft['objectives'] = [objective]
        self.draft['startItems'] = rows['take']
        self.draft['rewards']['items'] = []
        self.save()
        code, result = self.activate()
        self.assertEqual(code, 200, result)
        self.assertEqual(result['definition']['objectives'], [objective])
        self.assertEqual(result['definition']['version'], 2)
        self.assertEqual(result['definition']['dialogs']['completed'], 'Прими награду')
        self.draft['id'] = 'terminal_sample'
        objective['endsQuest'] = True
        self.draft['rewards']['items'] = [{'itemId': 61, 'count': 1}]
        self.save(1)
        self.assertEqual(self.activate(2)[0], 400)
        self.draft['rewards']['items'] = []
        self.save(2, self.draft['id'])
        code, result = self.activate(3)
        self.assertEqual(code, 200, result)
        self.assertEqual(result['definition']['objectives'], [objective])
        self.assertEqual(result['definition']['turnInNpcId'], self.npc)
        self.assertEqual(result['definition']['dialogs']['completed'], '')
        self.assertEqual(self.store.drafts.read()['drafts'][-1]['dialogs']['completed'], 'Прими награду')
        self.draft['id'] = 'bad_terminal'
        self.draft['objectives'].append({'id': 'x', 'type': 'kill', 'targetId': self.monster, 'count': 1})
        self.assertEqual(self.write('save',{'revision':3,'originalId':None,'draft':self.draft})[0],400)

    def test_start_and_finish_exchange_without_middle(self):
        self.draft.update(objectives=[], startTakeItems=[{'itemId': 2, 'count': 1}],
                          startItems=[{'itemId': 39, 'count': 1}],
                          finishTakeItems=[{'itemId': 3, 'count': 1}])
        self.draft['rewards']['items']=[{'itemId': 41, 'count': 1}]
        self.save()
        code, result = self.activate()
        self.assertEqual(code,200,result)
        self.assertEqual(result['definition']['version'],2)
        for key in ('objectives','startTakeItems','startItems','finishTakeItems'):
            self.assertEqual(result['definition'][key], self.draft[key])

    def test_instant_take_only_cannot_leak_debit_into_old_runtime(self):
        self.draft={'id':'one_exchange','authorTitle':'Сдать руду','completionMode':'instant','giverNpcId':self.npc,
                    'objectives':[],'dialogs':{'offer':'Оставь две руды, пожалуйста.'},
                    'finishTakeItems':[{'itemId':3,'count':2}]}
        self.save()
        code,result=self.activate()
        self.assertEqual(code,200,result)
        self.assertEqual(result['definition']['version'],2)
        self.assertEqual(result['definition']['rewards'],{'items':[]})
        self.assertEqual(result['definition']['finishTakeItems'],self.draft['finishTakeItems'])

    def test_ordered_kill_obtain_talk_uses_same_npc_and_item_identity(self):
        self.draft['objectives'].extend([
            {'id': 'get', 'type': 'obtain', 'itemId': 3, 'count': 2},
            {'id': 'report', 'type': 'talk', 'targetId': self.npc, 'count': 1, 'dialogText': 'Вернулся?'},
        ])
        self.save()
        code, result = self.activate()
        self.assertEqual(code, 200, result)
        self.assertEqual(result['definition']['objectives'], self.draft['objectives'])
        self.assertEqual(result['definition']['turnInNpcId'], self.npc)

    def test_legacy_record_cannot_be_activated_in_persistent_mode(self):
        self.save()
        path = self.store.path.parent / 'options.json'
        data = json.loads(path.read_text(encoding='utf8'))
        data['characterCreation']['enabled'] = True
        path.write_text(json.dumps(data), encoding='utf8')
        code, result = self.activate()
        self.assertEqual(code, 400, result)
        self.assertIn('сохранённых персонажей', result['error'])

    def test_reject_stale_no_finish_numeric_rewards_and_unsupported_debit(self):
        self.draft['objectives'] = []
        self.draft['dialogs']['completed'] = ''
        self.draft['rewards']['items'] = []
        self.save()
        for revision in (0, 1):
            self.assertEqual(self.activate(revision)[0], 400)
        self.draft['objectives'] = [{'id': 'kill', 'type': 'kill', 'targetId': self.monster, 'count': 1}]
        self.draft['rewards']['xp'] = 4
        self.save(1, self.draft['id'])
        self.assertEqual(self.activate(2)[0], 400)
        self.draft['rewards']['xp'] = 0
        self.draft['finishTakeItems'] = [{'itemId': 39, 'count': 1}]
        self.save(2, self.draft['id'])
        self.assertEqual(self.activate(3)[0], 400)
        self.assertNotIn(self.draft['id'], self.store.read().get('questDefinitions', {}))

    def test_recheck_enabled_npc_and_monster_placements(self):
        self.save()
        for filename, key in (('npc-spawns.json', 'npcDefinitionId'), ('monster-spawns.json', 'balanceId')):
            with self.subTest(filename=filename):
                path = self.store.path.parent / filename
                original = path.read_bytes()
                data = json.loads(original)
                target = self.npc if key == 'npcDefinitionId' else self.monster
                for row in data['records'].values():
                    if row.get(key) == target:
                        row['enabled'] = False
                path.write_text(json.dumps(data), encoding='utf8')
                self.assertEqual(self.activate()[0], 400)
                self.assertNotIn(self.draft['id'], self.store.read().get('questDefinitions', {}))
                path.write_bytes(original)

    def test_unplaced_legacy_visual_model_is_not_a_balance_target(self):
        row = next(row for row in self.store.drafts.references()['monsters']
                   if row['id'] == 'gremlin')
        self.assertFalse(row['placed'])
        self.draft['objectives'][0]['targetId'] = 'gremlin'
        self.save()
        self.assertEqual(self.activate()[0], 400)
        self.assertNotIn(self.draft['id'], self.store.read().get('questDefinitions', {}))

    def test_instant_same_npc_single_replica_no_objectives(self):
        self.draft.update(completionMode='instant', objectives=[], description='',
                          dialogs={'offer': 'Подарок в дорогу.'})
        self.save()
        code, result = self.activate()
        self.assertEqual(code, 200, result)
        row = result['definition']
        self.assertEqual(row['completionMode'], 'instant')
        self.assertEqual(row['objectives'], [])
        self.assertEqual(row['giverNpcId'], row['turnInNpcId'])
        self.assertNotIn('startItems', row)
        self.assertEqual(row['rewards']['items'], [{'itemId': 61, 'count': 2}])
        self.assertEqual(self.activate()[0], 200)

    def test_instant_contradictions_cannot_be_silently_removed(self):
        self.draft.update(completionMode='instant', objectives=[], description='',
                          dialogs={'offer': 'Подарок в дорогу.'})
        for patch in (
            {'completionMode': 'automatic'},
            {'objectives': [{'id':'hunt','type':'kill','targetId':self.monster,'count':4}]},
            {'startItems': [{'itemId': 61, 'count': 2}]},
            {'turnInNpcId': 'other_npc'},
            {'dialogs': {'offer':'One line','completed':'Another line'}},
        ):
            with self.subTest(patch=patch):
                code, result = self.write('save', {'revision': 0, 'originalId':None, 'draft':{**self.draft, **patch}})
                self.assertEqual(code, 400, result)
        self.draft['rewards']['items'] = []
        self.save()
        self.assertEqual(self.activate()[0], 400)

    def test_start_items_and_grouped_obtain_are_preserved(self):
        self.draft['startItems']=[{'itemId': 1, 'count': 1}]
        self.draft['objectives']=[{'id': 'gather', 'type': 'obtain', 'items': [
            {'itemId': 1, 'count': 1}, {'itemId': 39, 'count': 2}]}]
        self.save()
        code,res=self.activate()
        self.assertEqual(code,200,res)
        row=res['definition']
        self.assertNotIn('completionMode',row)
        self.assertEqual(row['startItems'],self.draft['startItems'])
        self.assertEqual(row['objectives'],self.draft['objectives'])
        self.assertEqual(row['rewards'],{'items':[{'itemId':61,'count':2}]})

    def test_invalid_group_schema_and_bad_start_items_do_not_activate(self):
        for rows in ([], [{'itemId': 1, 'count': 1}]*2, [{'itemId': 1, 'count': 0}],
                     [{'itemId': 2147483600, 'count': 1}]):
            self.draft['objectives']=[{'id':'gather','type':'obtain','items':rows}]
            res=self.write('save',{'revision':0,'originalId':None,'draft':self.draft})
            self.assertEqual(res[0],400,res)
        self.draft['objectives']=[{'id':'gather','type':'obtain','items':[{'itemId':1,'count':1}],
                                  'itemId':1,'count':1}]
        self.assertEqual(self.write('save',{'revision':0,'originalId':None,'draft':self.draft})[0],400)
        self.draft['objectives']=[{'id':'gather','type':'obtain','itemId':1,'count':1}]
        self.draft['startItems']=[{'itemId':39,'count':31}]
        self.save()
        self.assertEqual(self.activate()[0],400)
        self.assertEqual(self.store.drafts.read()['drafts'][0]['objectives'],self.draft['objectives'])

    def test_instant_replica_is_exact_only_title_source_and_legacy_id_is_stable(self):
        line='  Первая строка.  Два пробела.\nВторая строка остаётся целой.  '
        self.draft.update(completionMode='instant', objectives=[], description='',
                          dialogs={'offer':line}, title='Устаревшее несвязанное название')
        self.save()
        stored=json.loads(self.store.drafts.path.read_text(encoding='utf8'))['drafts'][0]
        self.assertNotIn('title',stored)
        self.assertEqual(stored['dialogs']['offer'],line)
        code, result=self.activate()
        self.assertEqual(code,200,result)
        self.assertNotIn('title',result['definition'])
        self.assertEqual(result['definition']['dialogs']['offer'],line)
        prior=self.store.read()
        prior['questDefinitions'][self.draft['id']]['title']='Старый видимый ярлык'
        self.store._persist(prior)
        content=self.store.path.read_bytes()
        mt=self.store.path.stat().st_mtime_ns
        self.assertEqual(self.activate()[0],200)
        self.assertEqual((self.store.path.read_bytes(),self.store.path.stat().st_mtime_ns),(content,mt))
        self.draft.pop('title')
        self.draft['authorTitle']='Явное название'
        self.draft['dialogs']['offer']='Новая реплика только в редактируемом черновике'
        self.save(1,self.draft['id'])
        current=self.store.drafts.read()['drafts'][0]
        self.assertEqual(current['id'],self.draft['id'])
        self.assertEqual(current['dialogs']['offer'],self.draft['dialogs']['offer'])
        self.assertNotIn('title',current)
        self.assertEqual(self.activate(2)[0],400)
        self.assertEqual(self.store.path.read_bytes(),content)

    def test_read_legacy_instant_title_without_rewriting_draft(self):
        self.draft.update(completionMode='instant', objectives=[], description='',
                          dialogs={'offer':'В игре будет эта реплика.'}, title='Не та строка')
        self.store.drafts._write({'revision':1,'drafts':[self.draft]})
        content=self.store.drafts.path.read_bytes()
        code,result=quest_dialogs.read('/api/quest-dialogs/drafts',self.ctx)
        self.assertEqual(code,200)
        self.assertTrue(result['authoringCapabilities']['instantReplicaTitle'])
        self.assertNotIn('title',result['drafts'][0])
        self.assertEqual(result['drafts'][0]['authorTitle'],'Не та строка')
        self.assertEqual(self.store.drafts.path.read_bytes(),content)

    def test_ordinary_title_required_and_different_from_replica(self):
        self.draft.pop('title')
        code,_=self.write('save',{'revision':0,'originalId':None,'draft':self.draft})
        self.assertEqual(code,400)
        self.draft['title']='Название обычного квеста'
        self.save()
        code,result=self.activate()
        self.assertEqual(code,200,result)
        self.assertEqual(result['definition']['title'],self.draft['title'])
        self.assertNotEqual(result['definition']['title'],result['definition']['dialogs']['offer'])

    def test_explicit_instant_editor_title_is_not_immutable_runtime_data(self):
        offer='Разные поля. Эта реплика останется в игре.'
        self.draft.update(completionMode='instant', objectives=[], description='', dialogs={'offer':offer})
        self.draft.pop('title')
        missing=self.write('save',{'revision':0,'originalId':None,'draft':self.draft})
        self.assertEqual(missing[0],400,missing)
        self.draft['authorTitle']='Припасы'
        self.save()
        code,result=self.activate()
        self.assertEqual(code,200,result)
        self.assertNotIn('authorTitle',result['definition'])
        self.assertNotIn('title',result['definition'])
        old=self.store.path.read_bytes()
        mt=self.store.path.stat().st_mtime_ns
        self.draft['authorTitle']='Новый заголовок редактора'
        self.save(1,self.draft['id'])
        saved=self.store.drafts.read()['drafts'][0]
        self.assertEqual(saved['authorTitle'],'Новый заголовок редактора')
        self.assertEqual(saved['dialogs']['offer'],offer)
        self.assertEqual(self.activate(2)[0],200)
        self.assertEqual((self.store.path.read_bytes(),self.store.path.stat().st_mtime_ns),(old,mt))

    def test_already_active_auto_caption_is_not_treated_as_authored_title(self):
        line='Поход. ' * 20
        old_title=' '.join(line.split())[:80].strip()
        self.draft.update(completionMode='instant',objectives=[],description='',dialogs={'offer':line},title=old_title)
        self.store.drafts._write({'revision':1,'drafts':[self.draft]})
        assert 'authorTitle' not in self.store.drafts.read()['drafts'][0]
        code,res=self.activate()
        self.assertEqual(code,200,res)
        row=self.store.read()
        row['questDefinitions'][self.draft['id']]['title']=old_title
        self.store._persist(row)
        before=self.store.path.read_bytes(),self.store.drafts.path.read_bytes()
        self.assertNotIn(self.draft['id'],self.store.snapshot()['instantLegacyAuthorTitles'])
        self.assertEqual(before,(self.store.path.read_bytes(),self.store.drafts.path.read_bytes()))
        self.draft['authorTitle']=old_title
        self.save(1,self.draft['id'])
        self.assertEqual(self.store.drafts.read()['drafts'][0]['authorTitle'],old_title)

    def _instant(self):
        self.draft.update(completionMode='instant',objectives=[],description='',
                          dialogs={'offer':'В игре будет эта реплика.'},authorTitle='Название в игре')
        self.draft.pop('title',None)
        self.save()
        code,result=self.activate()
        self.assertEqual(code,200,result)
        return result

    def _rename(self,title,rev):
        return self.write('save',{'revision':1,'catalogRevision':rev,'originalId':self.draft['id'],
                                   'draft':{**self.draft,'authorTitle':title}})

    def test_presentation_on_activation_and_rename_commits_only_catalog(self):
        first=self._instant()
        data=self.store.read()
        row=data['questDefinitions'][self.draft['id']]
        self.assertNotIn('title',row)
        self.assertNotIn('authorTitle',row)
        self.assertEqual(first['presentation'],{'title':'Название в игре'})
        raw=self.store.drafts.path.read_bytes()
        code,result=self._rename('Провизия для дороги',data['revision'])
        self.assertEqual(code,200,result)
        self.assertEqual(result['updatedPresentation'],{'id':self.draft['id'],'title':'Провизия для дороги'})
        after=self.store.read()
        self.assertEqual(after['revision'],data['revision']+1)
        self.assertEqual({k:v for k,v in after.items() if k not in ('revision','questPresentation')},
                         {k:v for k,v in data.items() if k not in ('revision','questPresentation')})
        self.assertEqual(self.store.drafts.path.read_bytes(),raw)
        self.assertEqual(self.store.authoring_drafts()['drafts'][0]['authorTitle'],'Провизия для дороги')
        latest=self.store.path.read_bytes(),self.store.path.stat().st_mtime_ns
        self.assertEqual(self._rename('Провизия для дороги',data['revision'])[0],200)
        self.assertEqual((self.store.path.read_bytes(),self.store.path.stat().st_mtime_ns),latest)

    def test_concurrent_presentation_save_stale_writer_cannot_override(self):
        from concurrent.futures import ThreadPoolExecutor
        from threading import Barrier
        self._instant()
        rev=self.store.read()['revision']
        gate=Barrier(2)
        def change(title):
            gate.wait(timeout=3)
            return self._rename(title,rev)
        with ThreadPoolExecutor(2) as pool:
            result=list(pool.map(change,['Мука','Подарок']))
        self.assertEqual(sorted(row[0] for row in result),[200,400])
        accepted=next(body['updatedPresentation']['title'] for code,body in result if code==200)
        self.assertEqual(self.store.read()['questPresentation'][self.draft['id']]['title'],accepted)

    def test_mixed_save_rejected_without_writes_unchanged_title_allows_draft_edit(self):
        self._instant()
        rev=self.store.read()['revision']
        edited={**self.draft,'dialogs':{'offer':'Изменённая реплика только черновика.'}}
        body={'revision':1,'catalogRevision':rev,'originalId':self.draft['id'],'draft':edited}
        before=self.store.path.read_bytes(),self.store.drafts.path.read_bytes()
        edit_both={**body,'draft':{**edited,'authorTitle':'Новое название'}}
        self.assertEqual(self.write('save',edit_both)[0],400)
        self.assertEqual((self.store.path.read_bytes(),self.store.drafts.path.read_bytes()),before)
        self.assertEqual(self.write('save',body)[0],200)
        self.assertEqual(self.store.path.read_bytes(),before[0])
        self.assertEqual(self.store.authoring_drafts()['drafts'][0]['dialogs']['offer'],edited['dialogs']['offer'])

    def test_same_replica_cannot_be_used_as_runtime_title_and_legacy_has_no_implicit_title(self):
        first=self._instant()
        rev=first['revision']
        before=self.store.path.read_bytes()
        self.assertEqual(self._rename('  В игре будет  эта реплика.  ',rev)[0],400)
        self.assertEqual(self.store.path.read_bytes(),before)
        data=self.store.read()
        data.pop('questPresentation')
        data['questDefinitions'][self.draft['id']]['title']='Старый заголовок из реплики'
        self.store._persist(data)
        before=self.store.path.read_bytes()
        self.assertEqual(self.activate()[1]['presentation'],None)
        self.assertEqual(self.store.path.read_bytes(),before)


if __name__ == '__main__':
    unittest.main()
