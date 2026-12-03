"""Verify public HTTP behavior without collecting user data or using a browser."""
import json
import time
from pathlib import Path
from urllib.request import Request, build_opener, HTTPRedirectHandler
from urllib.error import HTTPError

ROOT = Path(__file__).resolve().parent.parent
outputs = json.loads((ROOT / 'infra/deployment-outputs.json').read_text())['AITranslatorWebsite']
base = outputs['WebsiteUrl']
class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args): return None
opener = build_opener(NoRedirect)
results = []
def check(path, expected, payload=None, content_type='application/json'):
    data = json.dumps(payload).encode() if payload is not None else None
    request = Request(base + path, data=data, headers={'Content-Type': content_type} if data is not None else {})
    try:
        response = opener.open(request, timeout=30)
    except HTTPError as error:
        response = error
    with response:
        body = response.read()
        headers = {key.lower(): value for key, value in response.headers.items()}
        assert response.code == expected, f'{path}: expected {expected}, got {response.code}'
        assert 'set-cookie' not in headers, 'Website and analytics must not set tracking cookies'
        results.append({'path': path, 'status': response.code})
        return body, headers

_, headers = check('/', 308)
assert headers.get('location') == '/en/'
for locale, html_lang in [('en', 'en'), ('zh', 'zh-Hans')]:
    body, headers = check('/' + locale + '/', 200)
    assert f'lang="{html_lang}"'.encode() in body
    assert 'content-security-policy' in headers
    check('/' + locale, 200)
check('/app-icon.png', 200)
check('/screenshots/language-controls.png', 200)
check('/en/index.txt', 200)
check('/robots.txt', 200)
check('/page-that-does-not-exist', 404)
# One synthetic page_view is intentionally counted for metric delivery verification.
check('/_events', 204, {'event': 'page_view', 'locale': 'en'})
for path, payload, expected, content_type in [
    ('/_events', {'event': 'page_view', 'locale': 'en', 'unexpected': 'rejected'}, 400, 'application/json'),
    ('/_events?unexpected=1', {'event': 'page_view', 'locale': 'en'}, 400, 'application/json'),
    ('/_events', {'event': 'page_view', 'locale': 'unknown'}, 400, 'application/json'),
    ('/_events', {'event': 'x' * 300, 'locale': 'en'}, 413, 'application/json'),
    ('/_events', {'event': 'page_view', 'locale': 'en'}, 415, 'text/plain'),
]:
    time.sleep(0.65)
    check(path, expected, payload, content_type)
(ROOT / 'work/aws-http-verification.json').write_text(json.dumps({'url': base, 'checks': results, 'synthetic_page_views': 1}, indent=2) + '\n')
print(f'PASS: {len(results)} live HTTPS/page/asset/404/analytics checks; one synthetic page view recorded')
print(base)
