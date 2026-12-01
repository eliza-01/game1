"""Database-only character startup: schema, save, visual export, and UI wiring."""
import copy
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from character_store import CharacterStore
from character_core.assemblies import CharacterAssemblies
from services import game_balance


class CharacterStartupM724(unittest.TestCase):
    def test_database_balance_save_and_projection(self):
        data = game_balance.load()
        self.assertIn('baseDefense', data['rules'])
        original = copy.deepcopy(data)
        with tempfile.TemporaryDirectory() as tmp:
            source, output = Path(tmp)/'gameplay.json', Path(tmp)/'BalanceRegistry.luau'
            data['weaponBindings'] = {}; data['monsterBindings'] = {}
            source.write_text(json.dumps(data), encoding='utf8')
            output.write_text(game_balance.render(data), encoding='utf8')
            with patch.object(game_balance, 'SOURCE', source), patch.object(game_balance, 'OUTPUT', output):
                draft = copy.deepcopy(data)
                draft['rules']['baseDefense'] = 7
                draft['levels'][0]['hp'] = 1
                game_balance.save(draft, game_balance.digest(data), [], [])
                self.assertEqual(game_balance.load(), draft)
                self.assertIn('["baseDefense"] = 7', output.read_text())
                for invalid in (-1, float('nan'), 0.1):
                    bad = copy.deepcopy(draft); bad['rules']['baseDefense'] = invalid
                    with self.assertRaises(ValueError): game_balance.validate(bad)
        self.assertEqual(game_balance.load(), original)

    def test_historical_stats_not_exported_and_profile_selection_independent(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp); store = CharacterStore(root)
            with store.connect() as db:
                for key, gender in [('human_male','male'), ('human_female','female')]:
                    db.execute('INSERT INTO characters(id,display_name,race,gender,status,created_at,updated_at) VALUES(?,?,?,?,?,?,?)', (key,key,'human',gender,'PUBLISHED',0,0))
                    db.execute('INSERT INTO character_stats(character_id,stat_key,value) VALUES(?,?,?)',(key,'MaxHP',999))
            self.assertNotIn('stats', store.get('human_male'))
            self.assertNotIn('defaultStats', store.options())
            store.export()
            rows = json.loads((root/'assets/manifests/character-archetypes.json').read_text())['archetypes']
            self.assertTrue(all('stats' not in row for row in rows))
            self.assertNotIn('stats =', (root/'src/shared/character/CharacterRegistry.luau').read_text())
            with store.connect() as db:
                self.assertEqual(db.execute('SELECT count(*) FROM character_stats').fetchone()[0],2)
            # Test the real selector over SQLite; readiness here is a fixture,
            # not evidence that these test models were published to Roblox.
            selector = CharacterAssemblies.__new__(CharacterAssemblies)
            selector.db = store.db; selector.characters = store
            def ready(key):
                if key not in ('human_male','human_female'): return None
                return {'id':key,'visual_mode':'assembly','assembly':{'schema_version':2},'assembly_resolved':{'ready':True,'missing':[]}}
            with patch.object(store,'get', side_effect=ready), patch.object(store,'export'), patch.object(selector,'snapshot',return_value={}):
                selector.select_profile('human_male','default'); selector.select_profile('human_female','admin')
                self.assertEqual(store.active_id(),'human_male'); self.assertEqual(store.admin_id(),'human_female')
                with self.assertRaises(ValueError):selector.select_profile('missing','default')
                self.assertEqual(store.active_id(),'human_male')
            with self.assertRaisesRegex(ValueError,'Database'):selector.save({'stats':{'MaxHP':5}})

    def test_runtime_contract_and_ui(self):
        def read(p): return (ROOT/p).read_text(encoding='utf8')
        stats=read('src/server/character/CharacterStatsService.luau')
        service=read('src/server/character/CharacterService.luau')
        self.assertIn('setBase(character, "Defense", Balance.Rules.baseDefense)',stats)
        self.assertIn('setBase(character, "MaxHP", level.hp)',stats)
        self.assertIn('CharacterStatsService.Initialize(character, Progression.LevelForPlayer(player))',service)
        self.assertNotIn('row.stats', service)
        ui=read('system/control-center/static/index.html')
        for token in ('id="save-character-stats"','id="activate-character"','class="ca-stats"'):self.assertNotIn(token,ui)
        self.assertIn('character-startup.js?v=724',ui)
        self.assertIn('window.game1RenderCharacterStartup',read('system/control-center/static/game-balance.js'))
        self.assertNotIn('stats:',read('system/control-center/static/character-assemblies.js'))
        self.assertNotIn('/assemblies/profile',read('system/control-center/static/character-assemblies.js'))
        self.assertIn('min-height:26px',read('system/control-center/static/database-history.css'))

    def test_ui_draft_and_profiles(self):
        node=shutil.which('node')
        if not node:self.skipTest('Node unavailable')
        subprocess.run([node,'system/verify/character_startup_m724.js'],cwd=ROOT,check=True,timeout=10)
