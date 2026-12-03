import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';

const code = transformSync(readFileSync(new URL('../../website/components/WebsiteAnalytics.tsx', import.meta.url), 'utf8'), { loader: 'tsx', format: 'cjs' }).code;
function mount(preferences = {}) {
  const requests = [], listeners = new Map();
  class Element { constructor(name) { this.name = name; } closest() { return { getAttribute: () => this.name }; } }
  const document = { addEventListener: (name, cb) => listeners.set(name, cb), removeEventListener: name => listeners.delete(name) };
  for (const key of ['cookie', 'referrer', 'URL']) Object.defineProperty(document, key, { get() { throw new Error('Analytics must never read ' + key); } });
  const sandbox = { module: { exports: {} }, exports: {}, require: () => ({ useEffect: fn => fn() }), navigator: preferences, document, Element, fetch: (...args) => { requests.push(args); return Promise.resolve(); } };
  Object.defineProperty(sandbox, 'location', { get() { throw new Error('Must not read visitor URL or query'); } });
  vm.runInNewContext(code, sandbox);
  sandbox.module.exports.default({ locale: 'en' });
  return { requests, click: name => listeners.get('click')?.({ target: new Element(name) }) };
}

test('page views and active CTA clicks send only a fixed event and locale, never browser identity data', () => {
  const app = mount(); app.click('download_click'); app.click('checkout_click'); app.click('unknown');
  assert.equal(app.requests.length, 3);
  assert.deepEqual(app.requests.map(([, options]) => JSON.parse(options.body)), [
    { event: 'page_view', locale: 'en' }, { event: 'download_click', locale: 'en' }, { event: 'checkout_click', locale: 'en' },
  ]);
  for (const [url, options] of app.requests) {
    assert.equal(url, '/_events'); assert.equal(options.credentials, 'omit'); assert.equal(options.referrerPolicy, 'no-referrer');
  }
});

test('a visitor asking not to be tracked sends no page or click statistics', () => {
  for (const preference of [{ doNotTrack: '1' }, { globalPrivacyControl: true }]) {
    const app = mount(preference); app.click('download_click');
    assert.equal(app.requests.length, 0);
  }
});
