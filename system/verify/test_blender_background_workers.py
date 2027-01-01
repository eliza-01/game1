"""Regressions for detached Blender workers launched by the Host Agent."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'system/control-center'))
from services.fbx_blender_report import run_report
from model_publication_service import staged_model


class BlenderBackgroundWorkersTests(unittest.TestCase):
    def assert_isolated(self, kwargs):
        self.assertEqual(kwargs['stdin'], subprocess.DEVNULL)
        self.assertEqual(kwargs['creationflags'], getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        resource = Path(kwargs['env']['BLENDER_USER_RESOURCES'])
        self.assertEqual(resource.name, 'blender_resources')
        self.assertTrue(resource.parent.is_dir())
        self.assertEqual(kwargs['env'].get('PATH'), os.environ.get('PATH'))
        return resource

    def test_analysis_isolates_each_worker_and_cleans_up(self):
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp)
            report = base / 'analysis.json'
            observed = []
            def run(args, **kwargs):
                observed.append(self.assert_isolated(kwargs))
                report.write_text(json.dumps({'ok': True}), encoding='utf-8')
                return SimpleNamespace(returncode=0, stdout='', stderr='')
            for i in range(2):
                self.assertEqual(run_report(base, 'analyze_model_fbx.py', (base/'model.fbx', report),
                    report_path=report, label='Location FBX', runner=run, executable=lambda: 'blender'), {'ok': True})
            self.assertNotEqual(*observed)
            self.assertTrue(all(not p.parent.exists() for p in observed))

    def test_publication_staging_uses_same_isolation(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root / 'model.fbx'
            source.write_bytes(b'original')
            def run(args, **kwargs):
                self.assert_isolated(kwargs)
                Path(args[-2]).write_bytes(b'staged')
                Path(args[-1]).write_text(json.dumps({'schemaVersion': 1, 'restTransformsChanged': False}), encoding='utf-8')
                return SimpleNamespace(returncode=0)
            with patch('model_publication_service.blender_executable', return_value=Path('blender')), patch('model_publication_service.subprocess.run', side_effect=run):
                with staged_model(root, source) as staged:
                    self.assertEqual(staged.read_bytes(), b'staged')
            self.assertEqual(source.read_bytes(), b'original')

if __name__ == '__main__':
    unittest.main()
