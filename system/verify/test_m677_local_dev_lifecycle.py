"""Offline contracts; native PowerShell, Docker Desktop and Studio acceptance separate."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding='utf-8')


class LocalDevLifecycle(unittest.TestCase):
    def test_shared_debug_offset(self):
        dock = read('src/client/dev/StudioDebugDock.luau')
        self.assertIn('local BUTTON_SIZE = 44', dock)
        self.assertIn('local TOP = 8 + BUTTON_SIZE', dock)
        self.assertIn('local WINDOW_TOP = TOP + BUTTON_SIZE + BUTTON_GAP', dock)
        self.assertIn('master.Position=UDim2.fromOffset(LEFT,TOP)', dock)
        self.assertIn('TOP + math.floor(slot / count) * STEP', dock)
        self.assertIn('screen.AbsoluteSize.Y - position.Y.Offset', dock)

    def test_rojo_ensure_does_not_kill_healthy_listener(self):
        source = read('sync.ps1').lower()
        self.assertIn('/api/rojo', source)
        self.assertIn('$info.projectname -eq $name', source)
        self.assertIn('$info.sessionid', source)
        self.assertIn('if ($healthy -and -not $restart)', source)
        self.assertLess(source.index('if ($healthy -and -not $restart)'), source.index('stop-process'))
        self.assertLess(source.index('verification failed; rojo was not stopped'), source.index('stop-process'))
        self.assertIn('test-rojo-owned $current', source)
        self.assertIn('if ($status)', source)
        self.assertIn('rojo-error.log', source)
        self.assertNotIn('get-process -name rojo', source)

    def test_static_changes_require_no_rebuild(self):
        compose = read('system/control-center/compose.yaml')
        self.assertIn('./static:/app/static:ro', compose)
        self.assertEqual(compose.count('./static:/app/static:ro'), 1)
        self.assertIn('game1-asset-audit-data:/var/lib/mysql', compose)
        self.assertIn('"Cache-Control", "no-store"', read('system/control-center/web_server.py'))

    def test_control_center_reconciles_services_only(self):
        source = read('control-center.ps1').lower()
        self.assertIn('if ($restartagent -and $agent)', source)
        self.assertIn('if (-not $agent)', source)
        self.assertIn('if ($buildweb) { docker compose build control-center', source)
        self.assertIn('docker compose up -d', source)
        self.assertNotIn('docker compose down', source)
        self.assertNotIn('up -d --build', source)
        self.assertIn('/api/agent/info', source)
        self.assertIn('$info.projectroot -eq $root', source)
        self.assertIn('get-game1-agent $pidfile $agentpath', source)
        self.assertIn('docker compose down', read('control-center-stop.ps1').lower())

    def test_pid_reuse_protection(self):
        source = read('system/tools/local-services.ps1').lower()
        self.assertIn('get-nettcpconnection -localport $port -state listen', source)
        self.assertIn('[regex]::escape($path)', source)
        self.assertIn('test-game1-process-path $process $scriptpath', source)
        self.assertIn('get-ciminstance win32_process', source)
        self.assertNotIn('stop-process', source)


if __name__ == '__main__':
    unittest.main()
