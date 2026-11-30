"""Regression for healthy Rojo sessions with unverified launch arguments."""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]


class RojoListenerIdentity(unittest.TestCase):
    def test_readiness_and_restart_are_separate(self):
        source = (ROOT / 'sync.ps1').read_text(encoding='utf-8').lower()
        ready = source.split('function test-rojo-ready', 1)[1].split('function show-rojo', 1)[0]
        self.assertIn("$info.projectname -eq $name", ready)
        self.assertIn('$info.sessionid', ready)
        self.assertIn("-ne 'foreign'", ready)
        self.assertNotIn('test-rojo-owned', ready)
        self.assertIn('source directory not verified', source)
        self.assertLess(source.index('if ($healthy -and -not $restart)'), source.index('stop-process'))
        self.assertIn('if ($healthy -and $restart -and -not (test-rojo-owned $process))', source)
        self.assertIn('test-rojo-owned $current', source)
        self.assertIn('$current.creationdate -ne $process.creationdate', source)
        self.assertIn('if (test-rojo-ready $process $info)', source)

    def test_ownership_classifier_contract(self):
        source = (ROOT / 'system/tools/rojo-identity.ps1').read_text(encoding='utf-8').lower()
        self.assertIn("$process.name -ne 'rojo.exe'", source)
        self.assertIn('[io.path]::getfullpath', source)
        self.assertIn('$candidate -eq $expected -or $candidate -eq $directory', source)
        self.assertIn("return 'unverified'", source)
        self.assertIn("return 'foreign'", source)
        self.assertNotIn('stop-process', source)

    @unittest.skipUnless(__import__('os').name == 'nt' and (shutil.which('powershell') or shutil.which('pwsh')), 'native Windows PowerShell required')
    def test_native_ownership_cases(self):
        shell = shutil.which('powershell') or shutil.which('pwsh')
        result = subprocess.run([shell, '-noprofile', '-noninteractive', '-executionpolicy', 'bypass', '-file', str(ROOT / 'system/verify/rojo_identity_m682a.ps1')], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
