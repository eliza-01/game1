"""M359: Windows-safe SQLite lifecycle for WeaponStore transactions."""
from __future__ import annotations

import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from weapon_store import WeaponStore, WEAPON_TYPES, MODEL_TYPES
from services.studio_asset_sync import StudioAssetSyncService


class WeaponSqliteLifecycleM359(unittest.TestCase):
    def test_commit_rollback_and_handles_are_closed(self):
        with tempfile.TemporaryDirectory(prefix='m359-weapon-db-') as tmp:
            root = Path(tmp)
            store = WeaponStore(root)
            with store.connect() as committed:
                committed.execute(
                    "INSERT INTO project_settings(key,value) VALUES(?,?)",
                    ('m359_committed', 'yes'),
                )
            # Connection must be closed immediately, not eventually by GC.
            with self.assertRaises(sqlite3.ProgrammingError):
                committed.execute('SELECT 1')

            with self.assertRaisesRegex(RuntimeError, 'intentional rollback'):
                with store.connect() as rolled_back:
                    rolled_back.execute(
                        "INSERT INTO project_settings(key,value) VALUES(?,?)",
                        ('m359_rolled_back', 'no'),
                    )
                    raise RuntimeError('intentional rollback')
            with self.assertRaises(sqlite3.ProgrammingError):
                rolled_back.execute('SELECT 1')

            with store.connect() as check:
                self.assertEqual(
                    check.execute("SELECT value FROM project_settings WHERE key='m359_committed'").fetchone()[0],
                    'yes',
                )
                self.assertIsNone(check.execute(
                    "SELECT value FROM project_settings WHERE key='m359_rolled_back'"
                ).fetchone())
            with self.assertRaises(sqlite3.ProgrammingError):
                check.execute('SELECT 1')
            # TemporaryDirectory cleanup exercises the file-unlock case on Windows.


    def test_fishing_rod_visual_is_not_a_combat_type(self):
        with tempfile.TemporaryDirectory(prefix='rod-model-') as tmp:
            root = Path(tmp)
            store = WeaponStore(root)
            source = root / 'rod.fbx'
            source.write_bytes(b'isolated FBX fixture')
            row = store.register(dict(slug='fixture_rod', nameEn='Fixture rod',
                                      weaponType='fishing_rod', modelSourcePath=str(source)))
            self.assertEqual(row['weapon_type'], 'fishing_rod')
            self.assertIn('fishing_rod', MODEL_TYPES)
            self.assertNotIn('fishing_rod', WEAPON_TYPES)
            self.assertEqual(row['model_source_path'], 'assets/source/weapons/fishing_rod/fixture_rod/model/fixture_rod.fbx')
            self.assertEqual(row['server_storage_path'], 'ServerStorage.weapons.fishing_rod.fixture_rod.model.fixture_rod')
            self.assertFalse(row['model_asset_id'])
            self.assertEqual(store.options()['modelTypes'], list(MODEL_TYPES))
            self.assertEqual([r['weaponType'] for r in store.attack_movement()], list(WEAPON_TYPES))
            with self.assertRaises(ValueError):
                store.update_attack_movement(dict(weaponType='fishing_rod'))
            with store.connect() as db:
                db.execute("UPDATE weapons SET model_asset_id=?, model_published_sha256=?, moderation_state='Approved' WHERE slug=?",
                           ('123456', row['model_sha256'], 'fixture_rod'))
            calls = []
            def load(asset, destination, **kwargs):
                calls.append((asset, destination, kwargs))
                return {'destination': '.'.join(destination)}
            sync = StudioAssetSyncService(None, store, None, None, load)
            sync.sync_weapon_to_studio('fixture_rod')
            self.assertEqual(calls[0][1], ['weapons', 'fishing_rod', 'fixture_rod', 'model'])
            self.assertEqual(calls[0][2]['metadata']['weaponType'], 'fishing_rod')
            store.export()
            self.assertIn('weaponType = "fishing_rod"', (root/'src/shared/weapon/WeaponRegistry.luau').read_text(encoding='utf-8'))

if __name__ == '__main__':
    unittest.main()
