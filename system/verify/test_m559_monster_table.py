"""M559/M733: Monster table preferences now share the Database table owner."""
from pathlib import Path
import unittest
ROOT=Path(__file__).resolve().parents[2]
STATIC=ROOT/'system/control-center/static'

class MonsterTableM559(unittest.TestCase):
    def test_ui_wiring(self):
        html=(STATIC/'index.html').read_text(encoding='utf8')
        js=(STATIC/'game-balance.js').read_text(encoding='utf8')
        self.assertLess(html.index('database-table.js?v=733'),html.index('game-balance.js?v='))
        self.assertIn('tableView(body,tab,keys)',js)
        self.assertIn('balance:snapshot.balance,revision:snapshot.revision',js)
        self.assertFalse((STATIC/'monster-table.js').exists())
