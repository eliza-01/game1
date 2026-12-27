"""A saved Real Estate streaming profile immediately updates the settlement projection."""
from pathlib import Path
import tempfile
import unittest
from real_estate.store import RealEstateStore
from services.house_runtime_profile import settlement_modes_source
from test_m387_house_runtime_authoring import house, SLUG


class SettlementModeProjection(unittest.TestCase):
    def test_api_persistence_and_independent_geometry(self):
        from api.real_estate import write
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            store = RealEstateStore(root)
            house(store)
            store.export()
            projection = root/'src/server/world/SettlementHouseModes.luau'
            self.assertIn(f'["{SLUG}"] = "off"', projection.read_text())
            geometry = root/'src/server/world/SettlementBindings.luau'
            geometry.parent.mkdir(parents=True, exist_ok=True)
            geometry.write_text('canonical geometry binding')
            # Use the same write route as the House Streaming selector.
            route = '/api/real-estate/'+SLUG+'/runtime-profile'
            code, result = write(route, lambda:{'profile':{'mode':'full'},'expectedRevision':0}, {'real_estate':store})
            self.assertEqual(code,200,result)
            self.assertIn(f'["{SLUG}"] = "full"', projection.read_text())
            code, result = write(route, lambda:{'profile':{'mode':'off'},'expectedRevision':1}, {'real_estate':store})
            self.assertEqual(code,200,result)
            self.assertIn(f'["{SLUG}"] = "off"', projection.read_text())
            self.assertEqual(geometry.read_text(),'canonical geometry binding')
            self.assertEqual(store.get(SLUG)['runtimeProfile']['mode'],'off')
            self.assertIn(f'["{SLUG}"] = "off"', RealEstateStore(root).root.joinpath('src/server/world/SettlementHouseModes.luau').read_text())
    def test_modes_are_validated_and_default_off(self):
        self.assertIn('"off"',settlement_modes_source([{'slug':SLUG}]))
        with self.assertRaises(ValueError):
            settlement_modes_source([{'slug':SLUG,'runtimeProfile':{'mode':'unknown'}}])
