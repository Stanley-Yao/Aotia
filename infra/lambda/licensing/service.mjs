import { createHash, createHmac, createPrivateKey, sign, randomUUID } from 'node:crypto';

export class RequestError extends Error {
  constructor(status, code) { super(code); this.status = status; this.code = code; }
}
export const hash = value => createHash('sha256').update(value).digest('hex');
export const signingKey = seed => createPrivateKey({ key: Buffer.concat([Buffer.from('302e020100300506032b657004220420', 'hex'), Buffer.from(seed, 'base64')]), format: 'der', type: 'pkcs8' });
export function activationCode(seed, sessionId) {
  const value = createHmac('sha256', Buffer.from(seed, 'base64')).update(`aotia-activation-v1:${sessionId}`).digest('hex').slice(0, 32).toUpperCase();
  return `AOTIA-${value.match(/.{8}/g).join('-')}`;
}

export function createLicenseService({ store, stripe, mailer, config, seed, now = () => Math.floor(Date.now() / 1000) }) {
  if (!['sandbox', 'production'].includes(config.environment) || Buffer.from(seed, 'base64').length !== 32) throw new Error('invalid_service_configuration');
  const environment = config.environment;
  const sandbox = environment === 'sandbox';
  const livemode = !sandbox;
  const sessionPrefix = sandbox ? 'cs_test_' : 'cs_live_';
  if (!Array.isArray(config.prices) || !config.prices.length || config.prices.some(p => !/^price_[A-Za-z0-9_]+$/.test(p.id ?? '') || !Number.isInteger(p.amount) || p.amount <= 0 || p.seats !== 1) || new Set(config.prices.map(p => p.id)).size !== config.prices.length) throw new Error('invalid_service_configuration');
  const approvedPrice = id => config.prices.find(p => p.id === id && Number.isInteger(p.amount) && p.amount > 0 && p.seats === 1);
  const siteURL = config.siteURL ?? 'https://d2chdj1tq14hc0.cloudfront.net';
  if (!sandbox && siteURL !== 'https://aotia.app') throw new Error('invalid_return_origin');
  if (!['https://aotia.app', 'https://d2chdj1tq14hc0.cloudfront.net'].includes(siteURL)) throw new Error('invalid_return_origin');

  const promotion = config.promotion;
  if (!sandbox && (!promotion || !Number.isSafeInteger(promotion.endsAt) || promotion.endsAt <= 0 ||
      promotion.introductoryPrice === promotion.regularPrice || approvedPrice(promotion.introductoryPrice)?.amount !== 499 || approvedPrice(promotion.regularPrice)?.amount !== 999)) throw new Error('invalid_service_configuration');

  async function fulfill(sessionId) {
    const session = await stripe.checkout.sessions.retrieve(sessionId, { expand: ['line_items.data.price', 'payment_intent.latest_charge'] });
    if (session.id !== sessionId || !session.id?.startsWith(sessionPrefix)) throw new RequestError(400, 'invalid_session');
    if (session.livemode !== livemode || session.mode !== 'payment') throw new RequestError(400, 'wrong_payment_environment');
    if (session.payment_status !== 'paid') return;
    if (session.payment_intent?.latest_charge?.refunded) return;
    const items = session.line_items?.data;
    const item = items?.[0];
    const price = item && approvedPrice(item.price?.id);
    if (item?.price?.livemode !== livemode || (session.payment_intent && session.payment_intent.livemode !== livemode) ||
        (session.payment_intent?.latest_charge && session.payment_intent.latest_charge.livemode !== livemode)) throw new RequestError(400, 'wrong_payment_environment');
    if (!price || items.length !== 1 || session.line_items.has_more || item.quantity !== 1 || session.currency !== 'usd' || session.amount_subtotal !== price.amount || item.price.unit_amount !== price.amount || item.price.currency !== 'usd') throw new RequestError(400, 'unapproved_purchase');
    const payment = session.payment_intent;
    if ((session.total_details?.amount_discount ?? 0) !== 0 || session.amount_total !== price.amount + (session.total_details?.amount_tax ?? 0) ||
        !payment || typeof payment !== 'object' || !payment.id?.startsWith('pi_') || payment.status !== 'succeeded' || !Number.isInteger(payment.amount_received) || payment.amount_received < session.amount_total ||
        payment.latest_charge?.paid !== true || payment.latest_charge.currency !== 'usd') throw new RequestError(400, 'unapproved_payment');
    const email = session.customer_details?.email;
    if (typeof email !== 'string' || email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) throw new RequestError(400, 'missing_delivery_email');
    if (sandbox && !config.deliveryEmailAllowlist?.some(allowed => allowed.toLowerCase() === email.toLowerCase())) throw new RequestError(400, 'sandbox_email_not_allowed');
    const code = activationCode(seed, session.id);
    const licenseId = `aot_${hash(session.id).slice(0, 32)}`;
    const order = await store.issue({ sessionId: session.id, licenseId, codeHash: hash(code), email, locale: session.metadata?.aotia_locale === 'zh' ? 'zh' : 'en', paymentIntent: typeof session.payment_intent === 'string' ? session.payment_intent : session.payment_intent?.id, createdAt: now() });
    if (!order) return;
    if (order.status !== 'active') return;
    const owner = randomUUID();
    const claimed = await store.claimEmail(session.id, owner, now());
    if (!claimed) {
      if (order.emailState !== 'sent') throw new RequestError(503, 'delivery_in_progress');
      return;
    }
    try {
      await mailer({ activationCode: code, email: order.email, locale: order.locale, sandbox });
      await store.finishEmail(session.id, owner);
    } catch {
      await store.releaseEmail(session.id, owner);
      throw new RequestError(503, 'delivery_retry_required');
    }
  }

  async function webhook(event) {
    if (event.livemode !== livemode) throw new RequestError(400, 'wrong_payment_environment');
    if (['checkout.session.completed', 'checkout.session.async_payment_succeeded'].includes(event.type)) {
      const id = event.data?.object?.id;
      if (typeof id !== 'string' || !id.startsWith(sessionPrefix)) throw new RequestError(400, 'invalid_session');
      await fulfill(id);
    } else if (event.type === 'charge.refunded') {
      const charge = event.data?.object;
      if (charge?.livemode !== livemode) throw new RequestError(400, 'wrong_payment_environment');
      if (charge?.refunded === true && charge.amount_refunded >= charge.amount && typeof charge.payment_intent === 'string') await store.revokePayment(charge.payment_intent);
    }
  }

  async function activate(body) {
    if (!body || Object.keys(body).some(k => !['activationCode', 'deviceId'].includes(k))) throw new RequestError(400, 'invalid_activation');
    const code = typeof body.activationCode === 'string' ? body.activationCode.trim().toUpperCase() : '';
    if (!/^AOTIA-(?:[A-F0-9]{8}-){3}[A-F0-9]{8}$/.test(code) || !/^[a-f0-9]{64}$/.test(body.deviceId ?? '')) throw new RequestError(400, 'invalid_activation');
    const record = await store.activate(hash(code), body.deviceId);
    if (!record) throw new RequestError(409, 'license_unavailable_or_bound');
    const payload = Buffer.from(JSON.stringify({ v: 1, product: 'aotia', licenseId: record.licenseId, deviceId: body.deviceId, seats: 1, issuedAt: now(), environment }));
    return { license: `${payload.toString('base64url')}.${sign(null, payload, signingKey(seed)).toString('base64url')}` };
  }

  async function checkout(body) {
    if (!body || Object.keys(body).some(k => !['locale', 'requestId'].includes(k)) || !['en', 'zh'].includes(body.locale) || !/^[a-f0-9-]{36}$/.test(body.requestId ?? '')) throw new RequestError(400, 'invalid_checkout');
    if (!sandbox && config.checkoutEnabled !== true) throw new RequestError(503, 'checkout_not_enabled');
    const price = approvedPrice(sandbox ? config.currentPrice : now() < promotion.endsAt ? promotion.introductoryPrice : promotion.regularPrice);
    if (!price) throw new RequestError(503, 'checkout_not_configured');
    // Tax is enabled only after registrations and checkout settings are ready.
    const session = await stripe.checkout.sessions.create({
      mode: 'payment', line_items: [{ price: price.id, quantity: 1 }],
      automatic_tax: { enabled: config.automaticTax === true },
      adaptive_pricing: { enabled: false },
      metadata: { aotia_locale: body.locale },
      success_url: `${siteURL}/${body.locale}/purchase-success/`,
      cancel_url: `${siteURL}/${body.locale}/#pricing`,
      integration_identifier: sandbox ? 'aotia_sandbox_qjmkzvpt' : 'aotia_production_qjmkzvpt',
    }, { idempotencyKey: `aotia-checkout-${body.requestId}-${price.id}` });
    if (session.livemode !== livemode || !session.id?.startsWith(sessionPrefix) || !session.url?.startsWith('https://checkout.stripe.com/')) throw new RequestError(503, 'unexpected_checkout_response');
    return { url: session.url, environment };
  }
  return { webhook, activate, checkout };
}
