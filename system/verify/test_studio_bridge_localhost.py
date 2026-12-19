"""Exercise the actual one-shot Timeline bridge over the Studio plugin's localhost origin."""
import json
from pathlib import Path
import sys
import threading
import unittest
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import build_opener, ProxyHandler, Request

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "system/control-center"))
import studio_bridge


class StudioBridgeLocalhostTest(unittest.TestCase):
    def test_timeline_claim_and_result_stay_authenticated_and_loopback_only(self):
        session = {"sessionId": "localhost-test", "events": {"HitFirst": 0.3, "HitEnd": 0.7}}
        catalog = [{"key": "HitFirst"}, {"key": "HitEnd"}]
        test_token = "test-only-studio-bridge-token"
        started = threading.Event()
        actual_server = studio_bridge.http.server.ThreadingHTTPServer
        state = {}

        def ephemeral_server(address, handler):
            self.assertEqual(address, ("127.0.0.1", studio_bridge.PORT))
            server = actual_server((address[0], 0), handler)
            state["port"] = server.server_port
            started.set()
            return server

        def serve():
            try:
                state["result"] = studio_bridge.run_timeline_editor_bridge(session, catalog, 8.0)
            except Exception as error:
                state["error"] = error
                started.set()

        with patch.object(studio_bridge, "TOKEN", test_token), patch.object(
            studio_bridge.http.server, "ThreadingHTTPServer", ephemeral_server
        ):
            thread = threading.Thread(target=serve, daemon=True)
            thread.start()
            self.assertTrue(started.wait(1.0))
            if "error" in state:
                raise state["error"]
            opener = build_opener(ProxyHandler({}))

            def call(path, *, authenticated=True, result=None):
                headers = {"X-Game1-Token": test_token} if authenticated else {}
                data = None if result is None else json.dumps(result).encode("utf-8")
                req = Request(f"http://localhost:{state['port']}{path}", data=data, headers=headers)
                try:
                    with opener.open(req, timeout=0.75) as response:
                        return response.status, json.load(response)
                except HTTPError as response:
                    with response:
                        return response.code, json.load(response)

            try:
                self.assertEqual(call("/command", authenticated=False)[0], 403)
                self.assertEqual(call("/unsupported")[0], 404)
                status, command = call("/command")
                self.assertEqual(status, 200)
                self.assertEqual(command["events"], session["events"])
                self.assertEqual(command["eventCatalog"], catalog)
                self.assertEqual(call("/command")[0], 409)
                result = {"command": command["command"], "project": command["project"], "sessionId": command["sessionId"]}
                self.assertEqual(call("/timeline-editor-result", authenticated=False, result=result)[0], 403)
                wrong_session = dict(result, sessionId="another-session")
                self.assertEqual(call("/timeline-editor-result", result=wrong_session)[0], 400)
                self.assertEqual(call("/timeline-editor-result", result=result), (200, {"ok": True}))
            finally:
                thread.join(2.0)
            self.assertFalse(thread.is_alive())
            self.assertNotIn("error", state)
            self.assertEqual(state["result"], result)


if __name__ == "__main__":
    unittest.main()
