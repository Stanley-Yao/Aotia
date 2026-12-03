import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent


class UpdateReleaseGateTests(unittest.TestCase):
    def rejects_even_with_python_optimization(self, changes, message):
        info = plistlib.loads((ROOT / 'OfflineTranslatorPOC/ReleaseInfo.plist').read_bytes())
        info.update(CFBundleIdentifier='com.stanley.OfflineTranslatorPOC', CFBundleShortVersionString='0.2.1', CFBundleVersion='6', LSMinimumSystemVersion='26.0')
        info.update(changes)
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / 'Aotia.app'
            (app / 'Contents').mkdir(parents=True)
            (app / 'Contents/Info.plist').write_bytes(plistlib.dumps(info))
            result = subprocess.run([sys.executable, str(ROOT / 'scripts/verify-update-release.py'), str(app), '0.2.1', '6'], env={**os.environ, 'PYTHONOPTIMIZE': '1'}, capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(message, result.stderr, 'Reject unsafe metadata before invoking signing tools, even when Python assertions are disabled')

    def test_modified_feed_cannot_redirect_updates(self):
        self.rejects_even_with_python_optimization({'SUFeedURL': 'https://other.invalid/appcast.xml'}, 'UPDATE_GATE: unexpected update feed')

    def test_unsigned_feed_policy_cannot_silently_ship(self):
        self.rejects_even_with_python_optimization({'SURequireSignedFeed': False}, 'UPDATE_GATE: SURequireSignedFeed must enforce signed updates')

    def test_pre_extraction_validation_cannot_be_disabled(self):
        self.rejects_even_with_python_optimization({'SUVerifyUpdateBeforeExtraction': False}, 'UPDATE_GATE: SUVerifyUpdateBeforeExtraction must enforce signed updates')

    def test_update_checks_must_not_send_system_profiles(self):
        self.rejects_even_with_python_optimization({'SUSendProfileInfo': True}, 'UPDATE_GATE: update checks must not send system profiles')


if __name__ == '__main__':
    unittest.main()
