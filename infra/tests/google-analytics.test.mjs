import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';
const code = transformSync(readFileSync(new URL('../../website/lib/google-analytics.ts', import.meta.url), 'utf8'), { loader: 'ts', format: 'cjs' }).code;
function browser(preferences = {}) {
  const scripts = [], cookies = [], storage = new Map(); let reloads = 0;
  const window = { location: { origin: 'https://aotia.app', hostname: 'aotia.app', reload: () => reloads++ } };
  const document = { referrer: 'https://www.google.com/search?q=private', createElement: () => ({}), head: { appendChild: script => scripts.push(script) } };
  Object.defineProperty(document, 'cookie', { get: () => '_ga=test; _ga_TEST=test; necessary=keep', set: value => cookies.push(value) });
  const sandbox = { module: { exports: {} }, navigator: preferences, window, document, URL, localStorage: { getItem: key => storage.get(key) ?? null, setItem: (key, value) => storage.set(key, value) } };
  vm.runInNewContext(code, sandbox);
  return { api: sandbox.module.exports, window, scripts, cookies, reloads: () => reloads, commands: () => (window.dataLayer ?? []).map(args => Array.from(args)) };
}
test('no Google script or event exists before initialization; invalid IDs and privacy signals remain silent', () => {
  const app = browser(); app.api.sendGoogleEvent('G-TEST', 'page_view', '/en/', 'en');
  assert.equal(app.scripts.length, 0); assert.equal(app.commands().length, 0);
  app.api.startGoogleAnalytics('bad'); assert.equal(app.scripts.length, 0);
  for (const signal of [{ doNotTrack: '1' }, { globalPrivacyControl: true }]) {
    const blocked = browser(signal); blocked.api.startGoogleAnalytics('G-TEST'); assert.equal(blocked.scripts.length, 0);
  }
});
test('accepted analytics loads once, disables automatic page views and ads, and rejects unknown paths/events', () => {
  const app = browser(); app.api.startGoogleAnalytics('G-TEST'); app.api.startGoogleAnalytics('G-TEST');
  assert.equal(app.scripts.length, 1);
  const config = app.commands().find(args => args[0] === 'config')[2];
  assert.equal(config.send_page_view, false); assert.equal(config.allow_google_signals, false);
  app.api.sendGoogleEvent('G-TEST', 'page_view', '/en/?activation=secret', 'en');
  app.api.sendGoogleEvent('G-TEST', 'purchase', '/en/', 'en');
  app.api.sendGoogleEvent('G-TEST', 'download_click', '/en/', 'en');
  const events = app.commands().filter(args => args[0] === 'event'); assert.equal(events.length, 1);
  assert.equal(events[0][2].page_location, 'https://aotia.app/en/'); assert.equal(events[0][2].page_referrer, 'https://www.google.com');
});
test('withdrawal disables measurement before reloading and removes only Google analytics cookies', () => {
  const app = browser(); app.api.saveConsent(false); assert.equal(app.api.readConsent(), 'rejected');
  app.api.stopGoogleAnalytics('G-TEST'); assert.equal(app.window['ga-disable-G-TEST'], true); assert.equal(app.reloads(), 1);
  assert.ok(app.cookies.some(cookie => cookie.startsWith('_ga='))); assert.ok(app.cookies.every(cookie => !cookie.startsWith('necessary=')));
});

const componentCode = transformSync(readFileSync(new URL('../../website/components/GoogleAnalytics.tsx', import.meta.url), 'utf8'), { loader: 'tsx', format: 'cjs', jsx: 'automatic' }).code;
function component() {
  const app = browser(), hooks = [], effects = [], listeners = new Map(), documentListeners = new Map();
  let index = 0, dirty = false, path = '/en', tree;
  const react = {
    useState(initial) { const n = index++; if (!(n in hooks)) hooks[n] = initial; return [hooks[n], value => { if (hooks[n] !== value) { hooks[n] = value; dirty = true; } }]; },
    useRef(initial) { const n = index++; return hooks[n] ??= { current: initial }; },
    useEffect(fn, deps) { const n = index++; if (!hooks[n] || deps.some((value, i) => value !== hooks[n].deps[i])) { hooks[n]?.cleanup?.(); hooks[n] = { deps }; effects.push(() => { hooks[n].cleanup = fn(); }); } },
  };
  class Element { closest() { return { getAttribute: () => 'download_click' }; } }
  app.window.addEventListener = (name, fn) => listeners.set(name, fn);
  app.window.removeEventListener = name => listeners.delete(name);
  const document = { addEventListener: (name, fn) => documentListeners.set(name, fn), removeEventListener: name => documentListeners.delete(name) };
  const sandbox = { module: { exports: {} }, Element, window: app.window, document, require: name => name === 'react' ? react : name === 'next/navigation' ? { usePathname: () => path } : name === 'react/jsx-runtime' ? { jsx: (type, props) => ({ type, props }), jsxs: (type, props) => ({ type, props }) } : app.api };
  vm.runInNewContext(componentCode, sandbox);
  function render() { do { dirty = false; index = 0; tree = sandbox.module.exports.default({ id: 'G-TEST', locale: 'en' }); while (effects.length) effects.shift()(); } while (dirty); }
  function button(label, node = tree) {
    if (!node) return;
    if (Array.isArray(node)) { for (const child of node) { const found = button(label, child); if (found) return found; } }
    else if (typeof node === 'object') { if (node.type === 'button' && node.props.children === label) return node; return button(label, node.props?.children); }
  }
  render();
  return { ...app, click(label) { const target = button(label); assert.ok(target, label); target.props.onClick(); render(); }, route(next) { path = next; render(); }, cta() { documentListeners.get('click')?.({ target: new Element() }); }, storage(value) { app.api.saveConsent(value === 'accepted'); listeners.get('storage')({ key: app.api.consentKey, newValue: value }); render(); } };
}
test('the mounted consent flow sends nothing until accepted, counts each route and CTA once, and stops on cross-tab withdrawal', () => {
  const app = component(); assert.equal(app.scripts.length, 0); app.cta(); assert.equal(app.commands().length, 0);
  app.click('Reject analytics'); app.route('/zh'); assert.equal(app.scripts.length, 0);
  app.click('Cookie settings'); app.click('Allow analytics'); assert.equal(app.scripts.length, 1);
  app.route('/zh'); app.cta(); app.route('/en/privacy');
  const events = app.commands().filter(args => args[0] === 'event');
  assert.deepEqual(Array.from(events, args => args[1]), ['page_view', 'download_click', 'page_view']);
  app.storage('rejected'); assert.equal(app.window['ga-disable-G-TEST'], true); assert.equal(app.reloads(), 1);
  const count = app.commands().length; app.cta(); assert.equal(app.commands().length, count, 'Withdrawal must stop new events even before reload finishes');
});
