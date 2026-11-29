"""M661 retires the M449 radius contract, rather than migrating guessed geometry."""
import json,sys,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'system/control-center'))
from options_store import OptionsStore
class RetiredRanges(unittest.TestCase):
    def test_old_radius_fields_are_removed_and_updates_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            store=OptionsStore(Path(tmp)); old=store.snapshot();old['socketRanges']={'house':{'chest_01_socket':{'useRadius':9}}}
            store.manifest_path.write_text(json.dumps(old),encoding='utf-8')
            store=OptionsStore(Path(tmp));self.assertNotIn('socketRanges',store.snapshot());self.assertNotIn('socketRanges',store.registry_path.read_text())
            with self.assertRaises(ValueError):store.update({'socketRanges':old['socketRanges']})
