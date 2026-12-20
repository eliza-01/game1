import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system' / 'control-center'))
from services.quest_drafts import QuestDrafts
from api import quest_dialogs


class DraftEndpointStub:
    def __init__(self, drafts):
        self.drafts = drafts

    def authoring_drafts(self):
        return self.drafts.read()


class QuestDraftTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        target = self.root / 'assets' / 'manifests'
        target.mkdir(parents=True)
        for name in ('npc-spawns.json', 'monster-spawns.json', 'monsters.json', 'npcs.json', 'items.json'):
            shutil.copyfile(ROOT / 'assets' / 'manifests' / name, target / name)
        balance = self.root / 'config/balance/gameplay.json'
        balance.parent.mkdir(parents=True)
        shutil.copyfile(ROOT / 'config/balance/gameplay.json', balance)
        self.store = QuestDrafts(self.root)
        refs = self.store.references()
        self.npc = refs['npcs'][0]['id']
        self.item = refs['items'][0]['id']
        self.draft = {'id': 'first', 'title': 'First', 'giverNpcId': self.npc,
                      'objectives': [{'id': 'step_1', 'type': 'possess', 'itemId': self.item, 'count': 2}]}

    def tearDown(self):
        self.tmp.cleanup()

    def save(self, revision=0, original=None):
        return self.store.save({'revision': revision, 'originalId': original, 'draft': self.draft})

    def test_create_edit_and_persist(self):
        self.assertEqual(self.save()['revision'], 1)
        persisted = self.store.read()['drafts'][0]
        self.assertEqual(persisted['turnInNpcId'], self.npc)
        self.assertEqual(persisted['rewards'], {'gold': 0, 'xp': 0, 'items': []})
        self.draft['title'] = 'Updated'
        self.assertEqual(self.save(1, 'first')['revision'], 2)
        self.assertEqual(QuestDrafts(self.root).read()['drafts'][0]['title'], 'Updated')

    def test_dialogs_rewards_and_npc_round_trip(self):
        self.draft.update({'description': 'Find wood', 'turnInNpcId': self.npc,
                           'dialogs': {'offer': 'Hello', 'active': 'Still waiting', 'ready': 'Well done', 'completed': 'Thanks'},
                           'rewards': {'gold': 5, 'xp': 7, 'items': [{'itemId': self.item, 'count': 3}]}})
        self.save()
        saved = self.store.read()['drafts'][0]
        self.assertEqual(saved['dialogs']['ready'], 'Well done')
        self.assertEqual(saved['rewards'], self.draft['rewards'])
        self.assertEqual(saved['description'], 'Find wood')

    def test_invalid_rewards_and_npc_rejected(self):
        self.draft['turnInNpcId'] = 'absent'
        with self.assertRaises(ValueError): self.save()
        self.draft['turnInNpcId'] = self.npc
        self.draft['rewards'] = {'gold': 0, 'xp': 0, 'items': [{'itemId': self.item, 'count': 1}, {'itemId': self.item, 'count': 2}]}
        with self.assertRaises(ValueError): self.save()
        self.assertFalse(self.store.path.exists())

    def test_api_round_trip_preserves_ordered_kill_and_possession(self):
        monster = self.store.references()['monsters'][0]['id']
        objectives = [{'id': 'hunt', 'type': 'kill', 'targetId': monster, 'count': 3},
                      {'id': 'gather', 'type': 'possess', 'itemId': self.item, 'count': 2}]
        self.draft['objectives'] = objectives
        context = {'quest_dialogs': DraftEndpointStub(self.store)}
        payload = {'revision': 0, 'originalId': None, 'draft': self.draft}
        code, result = quest_dialogs.write('/api/quest-dialogs/draft/save', lambda: payload, context)
        self.assertEqual((code, result['revision']), (200, 1))
        payload = {'revision': 1, 'originalId': 'first',
                   'draft': {**self.draft, 'objectives': list(reversed(objectives))}}
        code, result = quest_dialogs.write('/api/quest-dialogs/draft/save', lambda: payload, context)
        self.assertEqual((code, result['revision']), (200, 2))
        context['quest_dialogs'].drafts = QuestDrafts(self.root)
        code, reloaded = quest_dialogs.read('/api/quest-dialogs/drafts', context)
        self.assertEqual((code, reloaded['drafts'][0]['objectives']), (200, payload['draft']['objectives']))
        self.assertFalse((self.root / 'assets/manifests/quest-dialogs.model.json').exists())

    def test_api_round_trip_preserves_middle_dialog_and_start_finish(self):
        refs = self.store.references()
        monster = refs['monsters'][0]['id']
        npc = refs['npcs'][-1]['id']
        middle_text = 'Кузнец: Вот что нужно сделать.\nВернись после охоты.'
        objectives = [{'id': 'hunt', 'type': 'kill', 'targetId': monster, 'count': 3},
                      {'id': 'speak', 'type': 'talk', 'targetId': npc, 'count': 1, 'dialogText': middle_text,
                       'itemActions': {'require': [{'itemId': self.item, 'count': 2}],
                                       'take': [{'itemId': self.item, 'count': 1}],
                                       'give': [{'itemId': refs['items'][1]['id'], 'count': 1}]}},
                      {'id': 'gather', 'type': 'possess', 'itemId': self.item, 'count': 2}]
        self.draft.update(objectives=objectives, turnInNpcId=npc, description='',
                          dialogs={'offer': 'Начало', 'active': 'В процессе',
                                   'ready': 'Готово?', 'completed': 'Завершение'},
                          rewards={'gold': 2, 'xp': 5, 'items': [{'itemId': self.item, 'count': 1}]})
        context = {'quest_dialogs': DraftEndpointStub(self.store)}
        code, result = quest_dialogs.write('/api/quest-dialogs/draft/save',
                                          lambda: {'revision': 0, 'originalId': None, 'draft': self.draft}, context)
        self.assertEqual((code, result['revision']), (200, 1))
        context['quest_dialogs'].drafts = QuestDrafts(self.root)
        code, reloaded = quest_dialogs.read('/api/quest-dialogs/drafts', context)
        self.assertEqual(reloaded['authoringCapabilities'], {'middleDialogText': True, 'middleItemActions': True, 'emptyObjectives': True,
                          'obtainObjective': True, 'questActivation': True, 'instantRewardDialogue': True, 'multipleObtainItems': True, 'startItems': True, 'instantReplicaTitle': True, 'instantAuthorTitle': True, 'runtimeInstantTitle': True, 'questItemExchanges': True, 'terminalTalk': True, 'questCatalogArchive': True, 'questVersionApply': True})
        self.assertEqual((code, reloaded['drafts']), (200, [self.draft]))
        self.assertFalse((self.root / 'assets/manifests/quest-dialogs.model.json').exists())

    def test_no_intermediate_objectives_and_legacy_talk_are_supported(self):
        self.draft['objectives'] = []
        self.assertEqual(self.save()['revision'], 1)
        self.assertEqual(self.store.read()['drafts'][0]['objectives'], [])
        step = {'id': 'talk_step', 'type': 'talk', 'targetId': self.npc, 'count': 1}
        self.draft['objectives'] = [step]
        self.assertEqual(self.save(1, 'first')['revision'], 2)
        self.assertEqual(self.store.read()['drafts'][0]['objectives'], [step])
        for bad in (None, {}, 'x' * 4001):
            with self.subTest(bad_type=type(bad)):
                self.draft['objectives'] = [{**step, 'dialogText': bad}]
                with self.assertRaises(ValueError):
                    self.save(2, 'first')
        self.draft['objectives'] = [{'id': 'get', 'type': 'possess', 'itemId': self.item,
                                     'count': 2, 'dialogText': 'Не диалог'}]
        with self.assertRaises(ValueError):
            self.save(2, 'first')
        self.assertEqual(self.store.read()['drafts'][0]['objectives'], [step])

    def test_middle_item_actions_are_bounded_and_validated_against_registry(self):
        step = {'id': 'talk_step', 'type': 'talk', 'targetId': self.npc, 'count': 1}
        for actions in ({'bogus': []}, {'take': [{'itemId': self.item, 'count': 0}]},
                        {'give': [{'itemId': self.item, 'count': True}]},
                        {'take': [{'itemId': self.item, 'count': 1}] * 2},
                        {'require': [{'itemId': 2**31 - 1, 'count': 1}]}):
            with self.subTest(actions=actions):
                self.draft['objectives'] = [{**step, 'itemActions': actions}]
                with self.assertRaises(ValueError):
                    self.save()
        self.assertFalse(self.store.path.exists())

    def test_delete_uses_revision_and_preserves_on_conflict(self):
        self.save()
        with self.assertRaises(ValueError): self.store.delete({'revision': 0, 'id': 'first'})
        self.assertEqual(len(self.store.read()['drafts']), 1)
        code, result = quest_dialogs.write('/api/quest-dialogs/draft/delete',
            lambda: {'revision': 1, 'id': 'first'}, {'quest_dialogs': DraftEndpointStub(self.store)})
        self.assertEqual((code, result['revision'], result['drafts']), (200, 2, []))

    def test_concurrent_revision_and_duplicate_do_not_overwrite(self):
        self.save()
        self.draft['title'] = 'Not saved'
        with self.assertRaises(ValueError): self.save(0, 'first')
        with self.assertRaises(ValueError): self.save(1, None)
        self.assertEqual(self.store.read()['drafts'][0]['title'], 'First')

    def test_invalid_reference_and_bad_counts_rejected(self):
        self.draft['giverNpcId'] = 'unknown_npc'
        with self.assertRaises(ValueError): self.save()
        self.draft['giverNpcId'] = self.npc
        self.draft['objectives'][0]['count'] = True
        with self.assertRaises(ValueError): self.save()
        self.assertFalse(self.store.path.exists())

    def test_corrupt_storage_is_not_replaced(self):
        self.store.path.parent.mkdir(parents=True)
        self.store.path.write_text('{broken', encoding='utf-8')
        with self.assertRaises(ValueError): self.save()
        self.assertEqual(self.store.path.read_text(encoding='utf-8'), '{broken')

    def test_api_round_trip_and_conflict(self):
        catalog = DraftEndpointStub(self.store)
        sources = {'quest_dialogs': catalog}
        code, initial = quest_dialogs.read('/api/quest-dialogs/drafts', sources)
        self.assertEqual(code, 200)
        self.assertEqual(initial['revision'], 0)
        body = {'revision': 0, 'originalId': None, 'draft': self.draft}
        code, saved = quest_dialogs.write('/api/quest-dialogs/draft/save', lambda: body, sources)
        self.assertEqual((code, saved['revision']), (200, 1))
        code, failure = quest_dialogs.write('/api/quest-dialogs/draft/save', lambda: body, sources)
        self.assertEqual(code, 400)
        self.assertTrue(failure['error'])


if __name__ == '__main__':
    unittest.main()
