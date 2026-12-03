import importlib.util
import json
from pathlib import Path
from types import SimpleNamespace
import tempfile
import unittest
from unittest.mock import Mock, patch

SCRIPT = Path(__file__).resolve().parent.parent / "scripts/hymt-runtime.py"
spec = importlib.util.spec_from_file_location("hymt_runtime", SCRIPT)
runtime = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runtime)


class RuntimeTests(unittest.TestCase):
    def test_unknown_profile_cannot_stop_running_service(self):
        with patch.object(runtime.sys, "argv", [str(SCRIPT), "switch", "unknown"]), patch.object(runtime.subprocess, "run") as operation:
            with self.assertRaisesRegex(RuntimeError, "Unsupported model profile"):
                runtime.main()
            operation.assert_not_called()

    def test_invalid_switch_weights_preserve_current_service(self):
        with patch.object(runtime.sys, "argv", [str(SCRIPT), "switch", "q4"]), patch.object(Path, "is_file", return_value=True), patch.object(Path, "stat", return_value=SimpleNamespace(st_size=runtime.PROFILES["q4"]["bytes"])), patch.object(runtime, "digest", return_value="wrong-weights"), patch.object(runtime.subprocess, "run") as operation:
            with self.assertRaisesRegex(RuntimeError, "current service was not stopped"):
                runtime.main()
            operation.assert_not_called()

    def test_digest_checks_bytes_rather_than_filename(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "Hy-MT2-1.8B-1.25Bit-STQ43.gguf"
            path.write_bytes(b"abc")
            self.assertEqual(runtime.digest(path), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

    def test_relabelled_weights_are_rejected_before_launch(self):
        model = Mock()
        model.is_file.return_value = True
        model.stat.return_value = SimpleNamespace(st_size=runtime.MODEL_BYTES)
        with patch.object(Path, "is_file", return_value=True), patch.object(runtime, "MODEL", model), patch.object(runtime, "digest", return_value="different-weights"), patch.object(runtime.subprocess, "Popen") as launch, patch.object(runtime.sys, "argv", [str(SCRIPT), "start"]):
            with self.assertRaisesRegex(RuntimeError, "checksum mismatch"):
                runtime.main()
            launch.assert_not_called()

    def test_healthy_alias_without_owned_process_is_not_reused(self):
        model = Mock()
        model.is_file.return_value = True
        model.stat.return_value = SimpleNamespace(st_size=runtime.MODEL_BYTES)
        manifest = '{"binarySHA256":"verified-runtime", "GGML_METAL":"OFF", "sourceRevision":"1e411d8f5a1e23525fa3265dfb4bd76265465397", "sourceArchiveSHA256":"e7b9788ae7d41bf388ce4f89d38d372ed17aab2c2da1169f7620acb8419c8e51"}'
        network = lambda route: {"status": "ok"} if route == "/health" else {"data": [{"id": runtime.ALIAS}]}
        with patch.object(Path, "is_file", return_value=True), patch.object(runtime, "MODEL", model), patch.object(runtime, "digest", side_effect=[runtime.MODEL_SHA, "verified-runtime"]), patch.object(Path, "read_text", return_value=manifest), patch.object(runtime, "get_json", side_effect=network), patch.object(runtime, "owned_pid", return_value=None), patch.object(runtime.sys, "argv", [str(SCRIPT), "status"]):
            with self.assertRaisesRegex(RuntimeError, "Unowned service"):
                runtime.main()

    def test_manifest_cannot_relabel_an_unpinned_runtime_as_stq(self):
        model = Mock()
        model.is_file.return_value = True
        model.stat.return_value = SimpleNamespace(st_size=runtime.MODEL_BYTES)
        manifest = json.dumps({"sourceRevision": "unverified-revision", "sourceArchiveSHA256": runtime.SOURCE_ARCHIVE_SHA})
        with patch.object(Path, "is_file", return_value=True), patch.object(runtime, "MODEL", model), patch.object(runtime, "digest", return_value=runtime.MODEL_SHA), patch.object(Path, "read_text", return_value=manifest), patch.object(runtime.sys, "argv", [str(SCRIPT), "status"]):
            with self.assertRaisesRegex(RuntimeError, "source revision"):
                runtime.main()

    def test_reuse_must_match_artifacts_loaded_at_process_start(self):
        model = Mock()
        model.is_file.return_value = True
        model.stat.return_value = SimpleNamespace(st_size=runtime.MODEL_BYTES)
        manifest = json.dumps({"binarySHA256": "verified-runtime", "GGML_METAL": "OFF", "sourceRevision": runtime.SOURCE_REVISION, "sourceArchiveSHA256": runtime.SOURCE_ARCHIVE_SHA})
        stale_record = json.dumps({"pid": 123, "processStartIdentity": "fixture-start", "provenance": {"loadedModelSHA256": "old-weights"}})
        network = lambda route: {"status": "ok"} if route == "/health" else {"data": [{"id": runtime.ALIAS}]}
        with patch.object(Path, "is_file", return_value=True), patch.object(runtime, "MODEL", model), patch.object(runtime, "digest", side_effect=[runtime.MODEL_SHA, "verified-runtime"]), patch.object(Path, "read_text", side_effect=[manifest, stale_record]), patch.object(runtime, "get_json", side_effect=network), patch.object(runtime, "owned_pid", return_value=123), patch.object(runtime, "process_identity", return_value="fixture-start"), patch.object(runtime.sys, "argv", [str(SCRIPT), "status"]):
            with self.assertRaisesRegex(RuntimeError, "startup artifacts"):
                runtime.main()

    def test_client_resync_replaces_stale_credentials_privately(self):
        with tempfile.TemporaryDirectory() as folder:
            directory = Path(folder)
            (directory / "hymt-runtime.key").write_text("stale-key")
            with patch.object(runtime, "CLIENT_DIRECTORY", directory):
                runtime.sync_client("new-key", {"loadedModelSHA256": "verified-weights"})
            self.assertEqual((directory / "hymt-runtime.key").read_text(), "new-key")
            self.assertEqual((directory / "hymt-runtime.key").stat().st_mode & 0o777, 0o600)
            self.assertEqual(json.loads((directory / "hymt-runtime.json").read_text())["loadedModelSHA256"], "verified-weights")
            self.assertEqual(list(directory.glob("*.tmp")), [])

    def test_malformed_pid_does_not_authorize_killing_a_process(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "hymt.pid"
            path.write_text("invalid-pid")
            with patch.object(runtime, "PID_FILE", path):
                self.assertIsNone(runtime.owned_pid())

    def test_stop_does_not_signal_unowned_or_recycled_pid(self):
        with patch.object(runtime, "owned_pid", return_value=None), patch.object(runtime.sys, "argv", [str(SCRIPT), "stop"]), patch("os.kill") as kill:
            runtime.main()
            kill.assert_not_called()


if __name__ == "__main__":
    unittest.main()
