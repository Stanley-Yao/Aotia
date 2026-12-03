import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';

const code = transformSync(readFileSync(new URL('../../website/components/CheckoutButton.tsx', import.meta.url), 'utf8'), { loader: 'tsx', format: 'cjs', jsx: 'automatic' }).code;
async function checkout(environment, responseEnvironment, url, overrides = {}) {
  const errors = [], navigations = [], warnings = [];
  const jsx = (type, props) => ({ type, props });
  const sandbox = { module: { exports: {} }, exports: {}, URL, AbortSignal, crypto: { randomUUID: () => '12345678-1234-1234-1234-123456789abc' },
    require: name => name === 'react' ? { useState: initial => [initial, value => { if (typeof value === 'string' && value) errors.push(value); }], useRef: initial => ({ current: initial }) } : { jsx, jsxs: jsx },
    fetch: async () => ({ ok: true, status: 200, json: async () => ({ environment: responseEnvironment, url }) }), window: { location: { assign: value => navigations.push(value) } },
    console: { warn: (...args) => warnings.push(args) }, ...overrides };
  vm.runInNewContext(code, sandbox);
  const tree = sandbox.module.exports.default({ apiURL: 'https://example.invalid', locale: 'en', environment });
  const button = tree.props.children.find(child => child?.type === 'button');
  await button.props.onClick();
  return { errors, navigations, warnings };
}
test('production and sandbox buyers can only be redirected to a Checkout session from their configured environment', async () => {
  for (const environment of ['production', 'sandbox']) {
    const mode = environment === 'production' ? 'live' : 'test';
    for (const route of ['c', 'f', 'g', 'z']) {
      const good = await checkout(environment, environment, `https://checkout.stripe.com/${route}/pay/cs_${mode}_fixture`);
      assert.equal(good.navigations.length, 1, 'Stripe may serve any observed legitimate hosted Checkout route');assert.equal(good.errors.length, 0);
    }
    for (const [responseEnvironment, url] of [
      [environment === 'production' ? 'sandbox' : 'production', `https://checkout.stripe.com/c/pay/cs_${mode}_fixture`],
      [environment, `https://checkout.stripe.com/c/pay/cs_${mode === 'live' ? 'test' : 'live'}_fixture`],
      [environment, `https://evil.example/c/pay/cs_${mode}_fixture`],
      [environment, `https://user:password@checkout.stripe.com/c/pay/cs_${mode}_fixture`],
      [environment, `https://checkout.stripe.com/f/pay/cs_${mode}_fixture/other`],
      [environment, `https://checkout.stripe.com/checkout/pay/cs_${mode}_fixture`],
      [environment, `https://checkout.stripe.com/F/pay/cs_${mode}_fixture`],
    ]) { const bad = await checkout(environment, responseEnvironment, url);assert.equal(bad.navigations.length, 0);assert.equal(bad.errors.length, 1); }
  }
});

test('checkout failures identify their boundary without logging checkout tokens, response bodies or error messages', async () => {
  const privateValue = 'private-checkout-token-customer@example.invalid';
  const goodURL = 'https://checkout.stripe.com/f/pay/cs_live_fixture';
  const cases = [
    [{ fetch: async () => { throw new TypeError(privateValue); } }, 'request', null, 'TypeError'],
    [{ fetch: async () => ({ ok: false, status: 503, json: async () => ({ error: privateValue }) }) }, 'http', 503, 'Error'],
    [{ fetch: async () => ({ ok: true, status: 200, json: async () => { throw new SyntaxError(privateValue); } }) }, 'response_json', 200, 'SyntaxError'],
    [{ fetch: async () => ({ ok: true, status: 200, json: async () => ({ environment: 'sandbox', url: goodURL }) }) }, 'environment', 200, 'Error'],
    [{ fetch: async () => ({ ok: true, status: 200, json: async () => ({ environment: 'production', url: `https://evil.invalid/${privateValue}` }) }) }, 'checkout_origin', 200, 'Error'],
    [{ fetch: async () => ({ ok: true, status: 200, json: async () => ({ environment: 'production', url: `https://checkout.stripe.com/f/pay/${privateValue}` }) }) }, 'checkout_path', 200, 'Error'],
    [{ window: { location: { assign: () => { throw Object.assign(new Error(privateValue), { name: privateValue }); } } } }, 'navigation', 200, 'UnknownError'],
  ];
  for (const [overrides, stage, status, errorName] of cases) {
    const result = await checkout('production', 'production', goodURL, overrides);
    assert.equal(result.errors.length, 1, 'A failed purchase attempt must retain the visible retry message');
    assert.equal(result.navigations.length, 0);
    assert.deepEqual(JSON.parse(JSON.stringify(result.warnings)), [['Aotia checkout failed', JSON.stringify({ stage, status, errorName })]], 'Diagnostics must pinpoint the failed boundary using only bounded non-sensitive fields');
    assert.ok(!JSON.stringify(result.warnings).includes(privateValue));
  }
  const success = await checkout('production', 'production', goodURL);
  assert.deepEqual(success.warnings, [], 'Successful checkout must not emit diagnostics containing its URL');
});
