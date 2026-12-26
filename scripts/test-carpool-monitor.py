#!/usr/bin/env python3
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import importlib.util
import sys

spec = importlib.util.spec_from_file_location("monitor", Path(__file__).with_name("carpool-monitor.py"))
monitor = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = monitor
spec.loader.exec_module(monitor)


class MonitorTests(unittest.TestCase):
    def test_breaches_only_report_configured_signals(self):
        config = monitor.Config(ram_limit=0.75, cpu_limit=0.70, disk_limit=0.85, db_limit=0.70)
        metrics = {"ram_percent": 80, "cpu_percent": 10, "disk_percent": 20, "ready": True, "ready_detail": "HTTP 200"}
        self.assertEqual(monitor.breaches(metrics, config), ["ram: RAM 80.0% >= 75%"])

    def test_alert_is_sent_once_after_grace(self):
        with tempfile.TemporaryDirectory() as directory:
            config = monitor.Config(state_file=Path(directory) / "state.json", grace_seconds=10, cooldown_seconds=100, webhook_url="https://example.test", webhook_secret="secret", interval_seconds=1)
            metrics = {"ram_percent": 80, "cpu_percent": 10, "disk_percent": 20, "ready": True, "ready_detail": "HTTP 200"}
            calls = []
            with patch.object(monitor, "collect", return_value=metrics), patch.object(monitor, "send_webhook", side_effect=lambda *args: calls.append(args)):
                monitor.check_once(config, now=100)
                monitor.check_once(config, now=109)
                monitor.check_once(config, now=110)
                monitor.check_once(config, now=200)
            self.assertEqual([call[1] for call in calls], ["alert"])
            self.assertTrue(json.loads((Path(directory) / "state.json").read_text())["active"])

    def test_recovery_is_sent_after_alert(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "state.json"
            path.write_text(json.dumps({"started_at": 1, "last_alert_at": 10, "active": True}))
            config = monitor.Config(state_file=path, webhook_url="https://example.test", webhook_secret="secret")
            metrics = {"ram_percent": 20, "cpu_percent": 10, "disk_percent": 20, "ready": True, "ready_detail": "HTTP 200"}
            calls = []
            with patch.object(monitor, "collect", return_value=metrics), patch.object(monitor, "send_webhook", side_effect=lambda *args: calls.append(args)):
                monitor.check_once(config, now=100)
            self.assertEqual([call[1] for call in calls], ["recovery"])

    def test_webhook_signature_is_sha256(self):
        with tempfile.TemporaryDirectory() as directory:
            config = monitor.Config(state_file=Path(directory) / "state.json", webhook_url="https://example.test", webhook_secret="secret")
            captured = {}
            class Response:
                status = 202
                def __enter__(self): return self
                def __exit__(self, *args): return False
            def open_request(request, timeout):
                captured["body"] = request.data
                captured["signature"] = next(value for key, value in request.headers.items() if key.lower() == "x-carpool-signature")
                return Response()
            with patch.object(monitor.urllib.request, "urlopen", side_effect=open_request):
                monitor.send_webhook(config, "alert", {"ram_percent": 80}, ["RAM high"])
            expected = monitor.hmac.new(b"secret", captured["body"], monitor.hashlib.sha256).hexdigest()
            self.assertEqual(captured["signature"], f"sha256={expected}")
            self.assertEqual(json.loads(captured["body"])["thread"]["action"], "open")

    def test_number_file_reads_a_metric(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "metric"
            path.write_text("42.5\n")
            self.assertEqual(monitor.number_file(str(path)), 42.5)

    def test_number_file_returns_none_for_missing_or_invalid_file(self):
        with tempfile.TemporaryDirectory() as directory:
            missing = Path(directory) / "missing"
            invalid = Path(directory) / "invalid"
            invalid.write_text("not a number\n")
            self.assertIsNone(monitor.number_file(str(missing)))
            self.assertIsNone(monitor.number_file(str(invalid)))


if __name__ == "__main__":
    unittest.main()
