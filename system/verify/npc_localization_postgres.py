"""Optional real PostgreSQL integration test. Requires an empty disposable local database."""
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from localization.catalog import read_catalog, render_luau
from localization.postgres_catalog import LocalizationCatalog
from services.quest_dialog_catalog import QuestDialogCatalog
from api.read_world import route as read_world


def run():
    from psycopg.conninfo import conninfo_to_dict
    config = conninfo_to_dict(os.environ['GAME1_ECONOMY_DATABASE_URL'])
    if (config.get('host') != '127.0.0.1' or config.get('dbname') != 'game1_npc_locale_test'
            or config.get('port') in (None, '43824')):
        raise RuntimeError('Refusing to use anything except a separate loopback game1_npc_locale_test database')
    seed_path = ROOT / 'system/control-center/localization/npc-dialog-text-v1.json'
    seed = json.loads(seed_path.read_text(encoding='utf-8'))
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        for f in ('assets/manifests/game-localization.json', 'assets/manifests/quest-dialogs.model.json',
                  'assets/manifests/npc-spawns.json'):
            path = root / f
            path.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / f, path)
        # Reconstruct a pre-change workstation even when its own projections were updated already.
        data = read_catalog(root)
        for key in seed:
            data['groups']['quests'].pop(key, None)
        (root / 'assets/manifests/game-localization.json').write_text(json.dumps(data), encoding='utf-8')
        migrations = 'system/control-center/migrations/economy_postgres'
        shutil.copytree(ROOT / migrations, root / migrations)
        store = LocalizationCatalog(root)
        with store.database.connect() as db:
            if db.execute("SELECT to_regclass('public.game_localization_keys') AS tab").fetchone()['tab']:
                raise RuntimeError('The test database must be empty')
        # Fresh initialization installs and exports the same versioned translations.
        store.initialize()
        installed = store.snapshot()
        assert {k:installed['groups']['quests'][k] for k in seed} == seed
        assert store.add_npc_dialog_text() == ()
        # Simulate the upgrade on an initialized DB and an already customized translation.
        with store.database.connect() as db:
            db.execute("UPDATE game_localization_translations SET translation='Jimm (custom)' "
                       "WHERE text_key='quests.jimm' AND locale='en-us'")
            missing = tuple(k for k in seed if k != 'quests.jimm')
            db.execute("DELETE FROM game_localization_translations WHERE text_key=ANY(%s)", (list(missing),))
            db.execute("DELETE FROM game_localization_keys WHERE text_key=ANY(%s)", (list(missing),))
        before = store.snapshot()
        assert store.add_npc_dialog_text() == missing
        assert store.add_npc_dialog_text() == ()
        after = store.snapshot()
        combined = before['groups']['quests'] | {key:seed[key] for key in missing}
        assert after == (before | {'groups': before['groups'] | {'quests':combined}})
        assert after['groups']['quests']['quests.jimm']['translations']['en-us'] == 'Jimm (custom)'
        store.export()
        store.verify()
        assert (root / 'src/shared/localization/GameTextCatalog.luau').read_text(encoding='utf-8') == render_luau(after)
        status, api = read_world(urlparse('/api/options/languages'), {'localization':store}, lambda: {})
        assert status == 200 and api == after
        snap = QuestDialogCatalog(root, store.snapshot).snapshot()
        assert snap['texts']['quests.jimm']['translations']['ru-ru'] == 'Джимм'
        assert snap['texts']['actors.warsmith']['translations']['ru-ru'] == 'Кузнец'
        assert snap['texts']['quests.ron']['translations']['ru-ru'] == 'Рон'
        print('PASS: fresh PostgreSQL, idempotent additive update, customized text untouched, both APIs, generated JSON/Luau')


if __name__ == '__main__':
    run()
