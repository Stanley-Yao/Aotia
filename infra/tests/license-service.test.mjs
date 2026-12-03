import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createPublicKey, verify, randomBytes } from 'node:crypto';
import { createLicenseService, activationCode, hash, signingKey } from '../lambda/licensing/service.mjs';

function fixture(environment = 'sandbox', now = () => 1800000000, overrides = {}) {
  const livemode = environment === 'production';
  const seed = randomBytes(32).toString('base64');
  const config = { environment, currentPrice: 'price_beta', prices: [{ id: 'price_beta', amount: 499, seats: 1 }], automaticTax: false, deliveryEmailAllowlist: ['fixture@example.invalid'], ...(livemode ? { siteURL: 'https://aotia.app', checkoutEnabled: true, prices: [{ id: 'price_intro', amount: 499, seats: 1 }, { id: 'price_regular', amount: 999, seats: 1 }], promotion: { introductoryPrice: 'price_intro', regularPrice: 'price_regular', endsAt: 1796716800 } } : {}), ...overrides };
  const session = { id: livemode ? 'cs_live_fixture' : 'cs_test_fixture', livemode, mode: 'payment', payment_status: 'paid', currency: 'usd', amount_subtotal: 499, amount_total: 499, total_details: { amount_discount: 0, amount_tax: 0 },
    customer_details: { email: 'fixture@example.invalid' }, metadata: { aotia_locale: 'en' },
    payment_intent: { id: 'pi_fixture', livemode, currency: 'usd', status: 'succeeded', amount_received: 499, latest_charge: { livemode, refunded: false, paid: true, currency: 'usd' } },
    line_items: { data: [{ quantity: 1, price: { id: livemode ? 'price_intro' : 'price_beta', livemode, unit_amount: 499, currency: 'usd' } }], has_more: false } };
  const orders = new Map(), licenses = new Map(), emails = [];
  let failMail = false, checkoutArgs;
  const store = {
    async issue(o) { if (!orders.has(o.sessionId)) { orders.set(o.sessionId, { ...o, status: 'active', emailState: 'pending' }); licenses.set(o.codeHash, { licenseId: o.licenseId, status: 'active' }); } return orders.get(o.sessionId); },
    async claimEmail(id, owner) { const o = orders.get(id); if (o.emailState === 'sent' || o.owner || o.status !== 'active') return false; o.owner = owner; return true; },
    async finishEmail(id) { orders.get(id).emailState = 'sent'; delete orders.get(id).owner; },
    async releaseEmail(id) { delete orders.get(id).owner; },
    async activate(codeHash, deviceId) { const l = licenses.get(codeHash); if (!l || l.status !== 'active' || (l.deviceId && l.deviceId !== deviceId)) return null; l.deviceId = deviceId; return l; },
    async revokePayment() { for (const l of licenses.values()) l.status = 'revoked'; },
  };
  const stripe = { checkout: { sessions: { retrieve: async () => structuredClone(session), create: async (...args) => { checkoutArgs = args; return { id: session.id, url: 'https://checkout.stripe.com/c/pay/fixture', livemode }; } } } };
  const service = createLicenseService({ seed, config, store, stripe, mailer: async e => { if (failMail) throw Error('network'); emails.push(e); }, now });
  const event = { livemode, type: 'checkout.session.completed', data: { object: { id: session.id, payment_status: 'paid' } } };
  return { service, event, seed, config, stripe, orders, licenses, emails, session, setFail: v => { failMail = v; }, checkoutArgs: () => checkoutArgs };
}
test('duplicate and concurrent paid events issue one license and reuse one activation code', async () => {
  const f = fixture(); await Promise.allSettled([f.service.webhook(f.event), f.service.webhook(f.event)]); await f.service.webhook(f.event);
  assert.equal(f.licenses.size, 1); assert.equal(f.orders.size, 1); assert.equal(f.emails.length, 1);
  assert.equal(f.emails[0].activationCode, activationCode(f.seed, f.session.id)); assert.equal(f.emails[0].sandbox, true);
});
test('email failure leaves the same purchased entitlement retryable', async () => {
  const f = fixture(); f.setFail(true); await assert.rejects(f.service.webhook(f.event), /delivery_retry_required/);
  assert.equal(f.licenses.size, 1); f.setFail(false); await f.service.webhook(f.event);
  assert.equal(f.emails.length, 1); assert.equal(f.licenses.size, 1);
});
test('public sandbox checkout cannot be used to email arbitrary recipients', async () => {
  const f = fixture(); f.session.customer_details.email = 'outside@example.invalid';
  await assert.rejects(f.service.webhook(f.event), /sandbox_email_not_allowed/);
  assert.equal(f.emails.length, 0); assert.equal(f.licenses.size, 0);
});
test('unpaid, live, refunded and wrong-price purchases cannot grant access', async () => {
  for (const change of [s => { s.payment_status = 'unpaid'; }, s => { s.livemode = true; }, s => { s.amount_subtotal = 1; }, s => { s.line_items.data[0].price.id = 'price_unapproved'; }, s => { s.payment_intent.latest_charge.refunded = true; }]) {
    const f = fixture(); change(f.session); await f.service.webhook(f.event).catch(() => {});
    assert.equal(f.licenses.size, 0); assert.equal(f.emails.length, 0);
  }
});
test('discounted free sessions or missing payment intents cannot become paid licenses', async () => {
  for (const change of [s => { s.amount_total = 0; s.total_details.amount_discount = 499; }, s => { s.payment_intent = null; }, s => { s.payment_intent.amount_received = 0; }]) {
    const f = fixture(); change(f.session);
    await assert.rejects(f.service.webhook(f.event), /unapproved_payment/);
    assert.equal(f.licenses.size, 0);
  }
});
test('delayed success rechecks Stripe instead of trusting completed event contents', async () => {
  const f = fixture(); f.session.payment_status = 'unpaid'; await f.service.webhook(f.event); assert.equal(f.licenses.size, 0);
  f.session.payment_status = 'paid'; f.event.type = 'checkout.session.async_payment_succeeded'; await f.service.webhook(f.event); assert.equal(f.licenses.size, 1);
});
test('simultaneous devices cannot claim one license and signature binds the winner', async () => {
  const f = fixture(); await f.service.webhook(f.event);
  const body = { activationCode: f.emails[0].activationCode, deviceId: 'a'.repeat(64) };
  const attempts = await Promise.allSettled([f.service.activate(body), f.service.activate({ ...body, deviceId: 'b'.repeat(64) })]);
  assert.equal(attempts.filter(r => r.status === 'fulfilled').length, 1);
  const { license } = await f.service.activate(body), [payload, sig] = license.split('.');
  assert.equal(verify(null, Buffer.from(payload, 'base64url'), createPublicKey(signingKey(f.seed)), Buffer.from(sig, 'base64url')), true);
  assert.equal(JSON.parse(Buffer.from(payload, 'base64url')).deviceId, body.deviceId);
  assert.equal(f.licenses.get(hash(body.activationCode)).deviceId, body.deviceId);
});
test('full refunds block future activation without pretending offline tokens can be recalled', async () => {
  const f = fixture(); await f.service.webhook(f.event);
  await f.service.webhook({ livemode: false, type: 'charge.refunded', data: { object: { livemode: false, refunded: true, amount_refunded: 499, amount: 499, payment_intent: 'pi_fixture' } } });
  await assert.rejects(f.service.activate({ activationCode: f.emails[0].activationCode, deviceId: 'a'.repeat(64) }), /license_unavailable/);
});
test('checkout owns price and entitlement; request overrides are rejected', async () => {
  const f = fixture(), body = { locale: 'en', requestId: '12345678-1234-1234-1234-123456789abc' };
  await assert.rejects(f.service.checkout({ ...body, amount: 1 }), /invalid_checkout/); await f.service.checkout(body);
  const [params, options] = f.checkoutArgs(); assert.deepEqual(params.line_items, [{ price: 'price_beta', quantity: 1 }]);
  assert.equal(params.mode, 'payment'); assert.equal(params.payment_method_types, undefined); assert.match(options.idempotencyKey, /aotia-checkout/);
  assert.equal(params.success_url, 'https://d2chdj1tq14hc0.cloudfront.net/en/purchase-success/');
});

const checkoutBody = { locale: 'en', requestId: '12345678-1234-1234-1234-123456789abc' };
test('production checkout follows the server cutoff, ignoring client time and currentPrice', async () => {
  for (const [timestamp, expected] of [[1796716799, 'price_intro'], [1796716800, 'price_regular'], [1796716801, 'price_regular']]) {
    const f = fixture('production', () => timestamp);
    assert.deepEqual(await f.service.checkout(checkoutBody), { url: 'https://checkout.stripe.com/c/pay/fixture', environment: 'production' });
    const [params] = f.checkoutArgs();
    assert.deepEqual(params.line_items, [{ price: expected, quantity: 1 }]);
    assert.equal(params.success_url, 'https://aotia.app/en/purchase-success/');
    assert.equal(params.automatic_tax.enabled, false);
    assert.equal(params.integration_identifier, 'aotia_production_qjmkzvpt');
    await assert.rejects(f.service.checkout({ ...checkoutBody, now: 1 }), /invalid_checkout/);
  }
});
test('production checkout requires explicit enablement, while sandbox remains usable without a gate', async () => {
  for (const checkoutEnabled of [false, undefined, 'true']) {
    const f = fixture('production', undefined, { checkoutEnabled });
    await assert.rejects(f.service.checkout(checkoutBody), /checkout_not_enabled/);
    assert.equal(f.checkoutArgs(), undefined);
  }
  await fixture().service.checkout(checkoutBody);
});
test('both purchased prices remain fulfillable after promotion ends and production emails deliver to customers', async () => {
  for (const [id, amount] of [['price_intro', 499], ['price_regular', 999]]) {
    const f = fixture('production');
    Object.assign(f.session.line_items.data[0].price, { id, unit_amount: amount });
    Object.assign(f.session, { amount_subtotal: amount, amount_total: amount });
    f.session.payment_intent.amount_received = amount;
    f.session.customer_details.email = 'customer@example.com';
    await f.service.webhook(f.event);
    assert.equal(f.emails[0].email, 'customer@example.com'); assert.equal(f.emails[0].sandbox, false);
    const { license } = await f.service.activate({ activationCode: f.emails[0].activationCode, deviceId: 'a'.repeat(64) });
    const [payload, signature] = license.split('.').map(part => Buffer.from(part, 'base64url'));
    assert.equal(JSON.parse(payload).environment, 'production');
    assert.equal(verify(null, payload, createPublicKey(signingKey(f.seed)), signature), true);
  }
});
test('every Stripe payment object must match the configured environment before entitlement issuance', async () => {
  for (const environment of ['sandbox', 'production']) {
    for (const mutate of [
      f => { f.event.livemode = !f.event.livemode; },
      f => { f.session.livemode = !f.session.livemode; },
      f => { f.session.payment_intent.livemode = !f.session.livemode; },
      f => { f.session.payment_intent.latest_charge.livemode = !f.session.livemode; },
      f => { f.session.line_items.data[0].price.livemode = !f.session.livemode; },
      f => { delete f.session.payment_intent.livemode; },
      f => { f.event.data.object.id = environment === 'sandbox' ? 'cs_live_other' : 'cs_test_other'; },
      f => { f.session.id = environment === 'sandbox' ? 'cs_live_other' : 'cs_test_other'; },
      f => { f.session.id += '_different'; },
    ]) {
      const f = fixture(environment); mutate(f);
      await assert.rejects(f.service.webhook(f.event), /wrong_payment_environment|invalid_session/);
      assert.equal(f.licenses.size, 0); assert.equal(f.emails.length, 0);
    }
  }
});
test('production preserves unpaid, discount, invalid price and refund protections', async () => {
  for (const mutate of [s => { s.payment_status = 'unpaid'; }, s => { s.total_details.amount_discount = 1; }, s => { s.line_items.data[0].price.id = 'price_unknown'; }, s => { s.payment_intent.latest_charge.refunded = true; }]) {
    const f = fixture('production'); mutate(f.session);
    await f.service.webhook(f.event).catch(() => {});
    assert.equal(f.licenses.size, 0); assert.equal(f.emails.length, 0);
  }
});
test('invalid or ambiguous production promotion configuration fails closed', () => {
  for (const overrides of [
    { promotion: undefined }, { promotion: { introductoryPrice: 'price_intro', regularPrice: 'price_missing', endsAt: 1796716800 } },
    { promotion: { introductoryPrice: 'price_intro', regularPrice: 'price_intro', endsAt: 1796716800 } },
    { promotion: { introductoryPrice: 'price_intro', regularPrice: 'price_regular', endsAt: '1796716800' } },
    { promotion: { introductoryPrice: 'price_intro', regularPrice: 'price_regular', endsAt: 0 } },
    { prices: [{ id: 'price_intro', amount: 499, seats: 1 }, { id: 'price_regular', amount: 499, seats: 1 }] },
    { siteURL: 'https://d2chdj1tq14hc0.cloudfront.net' },
  ]) assert.throws(() => fixture('production', undefined, overrides), /invalid_service_configuration|invalid_return_origin/);
  assert.throws(() => fixture('staging'), /invalid_service_configuration/);
});
test('mismatched refund objects cannot revoke licenses in either environment', async () => {
  for (const environment of ['sandbox', 'production']) {
    const f = fixture(environment); await f.service.webhook(f.event);
    await assert.rejects(f.service.webhook({ livemode: environment === 'production', type: 'charge.refunded', data: { object: { livemode: environment !== 'production', refunded: true, amount_refunded: 499, amount: 499, payment_intent: 'pi_fixture' } } }), /wrong_payment_environment/);
    assert.ok(await f.service.activate({ activationCode: f.emails[0].activationCode, deviceId: 'a'.repeat(64) }));
  }
});
test('checkout response must carry the right session prefix and environment', async () => {
  for (const environment of ['sandbox', 'production']) {
    const f = fixture(environment);
    f.stripe.checkout.sessions.create = async () => ({ id: environment === 'production' ? 'cs_test_wrong' : 'cs_live_wrong', livemode: environment === 'production', url: 'https://checkout.stripe.com/c/pay/fixture' });
    await assert.rejects(f.service.checkout(checkoutBody), /unexpected_checkout_response/);
  }
});

test('retrying checkout across the cutoff uses the new price without colliding with the introductory request', async () => {
  let timestamp = 1796716799;
  const f = fixture('production', () => timestamp);
  await f.service.checkout(checkoutBody);
  const [introParams, introOptions] = f.checkoutArgs();
  await f.service.checkout(checkoutBody);
  assert.equal(f.checkoutArgs()[1].idempotencyKey, introOptions.idempotencyKey);
  timestamp = 1796716800;
  await f.service.checkout(checkoutBody);
  const [regularParams, regularOptions] = f.checkoutArgs();
  assert.deepEqual(introParams.line_items, [{ price: 'price_intro', quantity: 1 }]);
  assert.deepEqual(regularParams.line_items, [{ price: 'price_regular', quantity: 1 }]);
  assert.notEqual(regularOptions.idempotencyKey, introOptions.idempotencyKey);
  timestamp++;
  await f.service.checkout(checkoutBody);
  assert.equal(f.checkoutArgs()[1].idempotencyKey, regularOptions.idempotencyKey);
  assert.equal(f.licenses.size, 0);
});

test('checkout disables currency localization so a paid purchase stays fulfillable under the approved USD prices', async () => {
  for (const environment of ['sandbox', 'production']) {
    const f = fixture(environment);
    await f.service.checkout(checkoutBody);
    const [params] = f.checkoutArgs();
    assert.deepEqual(params.adaptive_pricing, { enabled: false });
    await f.service.webhook(f.event);
    assert.equal(f.licenses.size, 1);
    assert.equal(f.emails.length, 1);
  }
});
