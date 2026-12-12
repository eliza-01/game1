"""M809: one-time removal of redundant reach without resetting authored tuning."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json, sys, unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from mechanics import gathering


class GatheringRangeTests(unittest.TestCase):
    def test_migration_preserves_custom_tuning_and_is_idempotent(self):
        settings = {'ResourceHP': 37, 'RewardQuantity': 17, 'RespawnSeconds': 123,
                    'ImpactDegrees': 180, 'ImpactDurationMs': 900, 'ImpactSpreadDegrees': 360}
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            source, output = root / gathering.SOURCE, root / gathering.OUTPUT
            source.parent.mkdir(parents=True)
            output.parent.mkdir(parents=True)
            source.write_text(json.dumps({**settings, 'ReachStuds': 12}), encoding='utf-8')
            output.write_text('previous projection', encoding='utf-8')
            self.assertEqual(gathering.migrate_remove_reach(root), settings)
            self.assertEqual(gathering.load(root), settings)
            gathering.verify(root)
            self.assertNotIn('ReachStuds', source.read_text(encoding='utf-8'))
            self.assertNotIn('ReachStuds', output.read_text(encoding='utf-8'))
            before = (source.stat().st_mtime_ns, output.stat().st_mtime_ns)
            gathering.migrate_remove_reach(root)
            self.assertEqual(before, (source.stat().st_mtime_ns, output.stat().st_mtime_ns))
            # Never silently replace unrelated invalid authored fields with defaults.
            source.write_text(json.dumps({**settings, 'ReachStuds': 12, 'ResourceHP': 0}), encoding='utf-8')
            before_bytes = source.read_bytes(), output.read_bytes()
            with self.assertRaises(ValueError):
                gathering.migrate_remove_reach(root)
            self.assertEqual(before_bytes, (source.read_bytes(), output.read_bytes()))

    def test_single_weapon_range_and_shared_geometry(self):
        service = (ROOT / 'src/server/gathering/GatheringService.luau').read_text(encoding='utf-8')
        attack = (ROOT / 'src/server/combat/AttackService.luau').read_text(encoding='utf-8')
        self.assertIn('frame=mesh.CFrame, size=mesh.Size', service)
        self.assertIn('Arc.Contact(candidate.frame, candidate.size, origin, facing, reach, arcAngle, minY, maxY)', service)
        self.assertIn('MeleeTargetQuery.Height(root, padding)', service)
        self.assertIn('MeleeTargetQuery.IsUnobstructed', service)
        self.assertIn('GatheringService.TryHit(player, character, root, reach, arcAngle, padding, facing)', attack)
        self.assertNotIn('ReachStuds', service)
        self.assertNotIn('Instance.new', service)
        self.assertNotIn('Geometry.RayEntry', service)
        gathering.verify()


if __name__ == '__main__':
    unittest.main()
