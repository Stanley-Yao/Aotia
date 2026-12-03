import { test } from 'node:test';
import assert from 'node:assert/strict';
import Stripe from 'stripe';
import { createHandler } from '../lambda/licensing/handler.mjs';
import { RequestError } from '../lambda/licensing/service.mjs';

const request = (body, headers = {}) => ({ rawPath: '/stripe/webhook', rawQueryString: '', requestContext: { http: { method: 'POST' } }, headers, body });
test('missing cloud credentials fail closed rather than acknowledging payment', async () => {
  const handler = createHandler(async () => { throw new RequestError(503, 'licensing_not_configured'); });
  assert.equal((await handler(request('{}'))).statusCode, 503);
});
test('webhook uses exact signed bytes and rejects forgery before business logic', async () => {
  const stripe = new Stripe('sk_test_synthetic_fixture');
  let calls = 0;
  const handler = createHandler(async () => ({ stripe, webhookSecret: 'whsec_fixture', service: { webhook: async () => { calls++; } } }));
  const payload = JSON.stringify({ id: 'evt_fixture', type: 'irrelevant', data: { object: {} } });
  const signature = stripe.webhooks.generateTestHeaderString({ payload, secret: 'whsec_fixture' });
  assert.equal((await handler(request(payload, { 'stripe-signature': signature }))).statusCode, 200);
  assert.equal(calls, 1);
  assert.equal((await handler(request(payload + ' ', { 'stripe-signature': signature }))).statusCode, 400);
  assert.equal((await handler(request(payload))).statusCode, 400);
  assert.equal(calls, 1);
});
test('SDK failures never expose credentials or customer data to clients', async () => {
  const handler = createHandler(async () => { throw new Error('private_secret customer@example.com'); });
  const result = await handler(request('{}'));
  assert.equal(result.statusCode, 503);
  assert.doesNotMatch(result.body, /private_secret|example.com/);
});

test('recovery HTTP routes dispatch typed actions without allowing body-forged mail workers', async () => {
  let workerCalls = 0;
  const handler = createHandler(async () => ({ recovery: {
    request: async () => ({ acknowledged: true }),
    deliverRecoveryMail: async () => { workerCalls++; },
  } }));
  const event = { ...request(JSON.stringify({ source: 'aotia.recovery-mail', recoveryId: 'a'.repeat(64) })), rawPath: '/licenses/recovery/request' };
  assert.equal((await handler(event)).statusCode, 200); assert.equal(workerCalls, 0);
  await handler({ source: 'aotia.recovery-mail', recoveryId: 'a'.repeat(64) });
  assert.equal(workerCalls, 1);
});
test('async recovery delivery failures propagate so Lambda retries rather than silently losing email', async () => {
  const handler = createHandler(async () => ({ recovery: { deliverRecoveryMail: async () => { throw new Error('temporary_delivery_failure'); } } }));
  await assert.rejects(handler({ source: 'aotia.recovery-mail', recoveryId: 'a'.repeat(64) }), /temporary_delivery_failure/);
});

test('runtime isolates secret paths, deployment environment and Stripe credential mode before accepting webhooks', async t => {
  const { SSMClient } = await import('@aws-sdk/client-ssm');
  const saved = Object.fromEntries(['PAYMENT_ENVIRONMENT', 'SECRET_PREFIX', 'LICENSE_CONFIG'].map(name => [name, process.env[name]]));
  let key = 'sk_test_fixture', calls = 0, names;
  t.mock.method(SSMClient.prototype, 'send', async command => {
    calls++; names = command.input.Names;
    return { Parameters: names.map(Name => ({ Name, Value: Name.endsWith('/stripe-api-key') ? key : Name.endsWith('/license-signing-seed') ? Buffer.alloc(32, 5).toString('base64') : 'whsec_fixture' })) };
  });
  let sequence = 0;
  const run = async (environment, prefix, configEnvironment, apiKey) => {
    key = apiKey; calls = 0;
    process.env.PAYMENT_ENVIRONMENT = environment;
    process.env.SECRET_PREFIX = prefix;
    process.env.LICENSE_CONFIG = JSON.stringify({ environment: configEnvironment, siteURL: 'https://aotia.app', currentPrice: 'price_intro', prices: [{ id: 'price_intro', amount: 499, seats: 1 }, { id: 'price_regular', amount: 999, seats: 1 }], promotion: { introductoryPrice: 'price_intro', regularPrice: 'price_regular', endsAt: 1796716800 }, checkoutEnabled: false });
    const { handler } = await import(`../lambda/licensing/handler.mjs?runtime-test=${sequence++}`);
    return handler(request('{}'));
  };
  try {
    for (const [environment, prefix, configEnvironment] of [
      ['production', '/aotia/sandbox', 'production'], ['sandbox', '/aotia/production', 'sandbox'],
      ['sandbox', '/aotia/sandbox/extra', 'sandbox'], ['production', '', 'production'],
      ['staging', '/aotia/staging', 'staging'], ['production', '/aotia/production', 'sandbox'],
      ['sandbox', '/aotia/sandbox', 'production'],
    ]) {
      assert.equal((await run(environment, prefix, configEnvironment, 'sk_live_fixture')).statusCode, 503);
      assert.equal(calls, 0, 'invalid isolation settings must fail before decrypting any credentials');
    }
    for (const [environment, keyMode] of [['production', 'test'], ['sandbox', 'live']]) {
      const response = await run(environment, `/aotia/${environment}`, environment, `sk_${keyMode}_fixture`);
      assert.equal(response.statusCode, 503); assert.match(response.body, /wrong_payment_environment/);
    }
    for (const [environment, keyMode] of [['production', 'live'], ['sandbox', 'test']]) {
      for (const type of ['sk', 'rk']) {
        const response = await run(environment, `/aotia/${environment}`, environment, `${type}_${keyMode}_fixture`);
        assert.equal(response.statusCode, 400); assert.match(response.body, /invalid_signature/);
        assert.deepEqual(names, ['stripe-api-key', 'stripe-webhook-secret', 'license-signing-seed'].map(name => `/aotia/${environment}/${name}`));
      }
    }
  } finally {
    for (const [name, value] of Object.entries(saved)) { if (value === undefined) delete process.env[name]; else process.env[name] = value; }
  }
});
