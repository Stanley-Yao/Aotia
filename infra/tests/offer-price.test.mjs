import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';

const code = transformSync(readFileSync(new URL('../../website/components/OfferPrice.tsx', import.meta.url), 'utf8'), { loader: 'tsx', format: 'cjs', jsx: 'automatic' }).code;
test('a tab opened before the offer expires updates its displayed price when the cutoff passes', () => {
  const cutoff = Date.parse('2026-12-08T00:00:00-08:00');
  let now = cutoff - 1, value, tick, cleanup;
  const sandbox = { module: { exports: {} }, exports: {}, Date: { now: () => now, parse: Date.parse },
    setInterval: fn => { tick = fn;return 1; }, clearInterval: id => assert.equal(id, 1),
    require: name => name === 'react' ? { useState: initial => [initial, next => { value = next; }], useEffect: fn => { cleanup = fn(); } } : { jsx: (type, props) => props, Fragment: 'fragment' } };
  vm.runInNewContext(code, sandbox);sandbox.module.exports.default();
  assert.equal(value, '4.99');now = cutoff;tick();assert.equal(value, '9.99');now += 86400000;tick();assert.equal(value, '9.99');cleanup();
});
