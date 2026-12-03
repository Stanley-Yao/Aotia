#!/usr/bin/env python3
"""Fail closed before publishing a notarized, signed-update-capable Aotia bundle."""
import base64
import json
from pathlib import Path
import plistlib
import subprocess
import sys

app = Path(sys.argv[1]).resolve()
version, build = sys.argv[2:4]
info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
expected = plistlib.loads((Path(__file__).resolve().parent.parent / 'OfflineTranslatorPOC/ReleaseInfo.plist').read_bytes())
def require(condition, message):
    if not condition:
        raise SystemExit('UPDATE_GATE: ' + message)

require(info.get('CFBundleIdentifier') == 'com.stanley.OfflineTranslatorPOC', 'unexpected bundle identity')
require(info.get('CFBundleShortVersionString') == version and info.get('CFBundleVersion') == build, 'unexpected release version/build')
require(info.get('LSMinimumSystemVersion') == '26.0', 'unexpected minimum macOS version')
require(info.get('SUFeedURL') == expected['SUFeedURL'] == 'https://aotia.app/updates/appcast.xml', 'unexpected update feed')
require(info.get('SUPublicEDKey') == expected['SUPublicEDKey'], 'unexpected update signing public key')
require(len(base64.b64decode(info['SUPublicEDKey'], validate=True)) == 32, 'invalid update signing public key')
for key in ['SURequireSignedFeed', 'SUVerifyUpdateBeforeExtraction']:
    require(info.get(key) is True, f'{key} must enforce signed updates')
require(info.get('SUSendProfileInfo') is False, 'update checks must not send system profiles')
subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True)
signature = subprocess.run(['codesign', '-dv', '--verbose=4', str(app)], capture_output=True, text=True, check=True).stderr
require('TeamIdentifier=W96Z4A6A35' in signature and 'Authority=Developer ID Application:' in signature, 'unexpected Developer ID signing identity')
subprocess.run(['xcrun', 'stapler', 'validate', str(app)], check=True)
subprocess.run(['spctl', '--assess', '--type', 'execute', '--verbose=2', str(app)], check=True)
print(json.dumps({'version': version, 'build': build, 'feed': info['SUFeedURL'], 'notarized': True, 'signedFeed': True, 'verifyBeforeExtraction': True, 'systemProfiles': False}))
