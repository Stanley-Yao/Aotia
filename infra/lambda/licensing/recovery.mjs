import { createHmac, randomBytes, randomUUID, sign, timingSafeEqual } from 'node:crypto';
import { hash, normalizeEmail } from './identity.mjs';
import { RequestError, signingKey } from './service.mjs';
import { RecoveryRateLimited } from './recovery-store.mjs';

const hex = value => typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
const fields = (body, allowed) => body && typeof body === 'object' && !Array.isArray(body) && Object.keys(body).every(key => allowed.includes(key));
const invalid = () => new RequestError(401, 'invalid_recovery');

export function createRecoveryService({ store, enqueue, mailer, seed, config, now = () => Math.floor(Date.now() / 1000), newNonce = () => randomBytes(32).toString('hex') }) {
  if (!['sandbox', 'production'].includes(config.environment) || Buffer.from(seed, 'base64').length !== 32) throw new Error('invalid_service_configuration');
  const digest = value => createHmac('sha256', Buffer.from(seed, 'base64')).update(value).digest();
  const codeFor = (recoveryId, nonce) => (digest(`aotia-recovery-code-v1:${recoveryId}:${nonce}`).readUInt32BE(0) % 1000000).toString().padStart(6, '0');
  const otpHash = (recoveryId, emailHash, deviceId, otp) => digest(`aotia-recovery-proof-v1:${recoveryId}:${emailHash}:${deviceId}:${otp}`).toString('hex');
  const environment = config.environment;
  const sandbox = environment === 'sandbox';
  async function request(body) {
    if (!fields(body, ['email', 'deviceId', 'locale', 'requestId']) || !hex(body.deviceId) || !['en', 'zh'].includes(body.locale) || !/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(body.requestId ?? '')) throw new RequestError(400, 'invalid_recovery_request');
    let email;
    try { email = normalizeEmail(body.email); } catch { throw new RequestError(400, 'invalid_recovery_request'); }
    const emailHash = hash(email);
    const recoveryId = digest(`aotia-recovery-challenge-v1:${emailHash}:${body.deviceId}:${body.requestId.toLowerCase()}`).toString('hex');
    const timestamp = now();
    const nonce = newNonce();
    let result;
    try {
      result = await store.beginRecovery({ challengeHash: hash(recoveryId), emailHash, deviceId: body.deviceId, locale: body.locale, nonce,
        otpHash: otpHash(recoveryId, emailHash, body.deviceId, codeFor(recoveryId, nonce)), now: timestamp, expiresAt: timestamp + 600 });
    } catch (error) {
      if (error instanceof RecoveryRateLimited) throw new RequestError(429, 'recovery_rate_limited');
      throw error;
    }
    if (!result || result.challenge.expiresAt <= timestamp || result.challenge.state !== 'pending') throw invalid();
    // The public request path never queries purchases or waits for SES delivery.
    await enqueue({ source: 'aotia.recovery-mail', recoveryId });
    return { recoveryId, expiresInSeconds: result.challenge.expiresAt - timestamp, resendAfterSeconds: 60, environment };
  }
  async function deliverRecoveryMail({ recoveryId }) {
    if (!hex(recoveryId)) throw invalid();
    const challengeHash = hash(recoveryId);
    const challenge = await store.getRecovery(challengeHash);
    if (!challenge || challenge.state !== 'pending' || challenge.expiresAt <= now()) return;
    const purchases = await store.listRecoveryPurchases(challenge.emailHash);
    const email = purchases[0]?.email;
    if (!email || (sandbox && !config.deliveryEmailAllowlist?.some(allowed => normalizeEmail(allowed) === normalizeEmail(email)))) return;
    const owner = randomUUID();
    if (!await store.claimRecoveryMail(challengeHash, owner, now())) return;
    try {
      await mailer({ email, otp: codeFor(recoveryId, challenge.nonce), locale: challenge.locale, sandbox });
      await store.finishRecoveryMail(challengeHash, owner);
    } catch (error) {
      await store.releaseRecoveryMail(challengeHash, owner);
      throw new Error('recovery_delivery_retry_required');
    }
  }
  async function verify(body) {
    if (!fields(body, ['recoveryId', 'deviceId', 'otp']) || !hex(body.recoveryId) || !hex(body.deviceId) || !/^\d{6}$/.test(body.otp ?? '')) throw invalid();
    const challengeHash = hash(body.recoveryId);
    const challenge = await store.getRecovery(challengeHash);
    const timestamp = now();
    if (!challenge || challenge.state !== 'pending' || challenge.deviceId !== body.deviceId || challenge.expiresAt <= timestamp || challenge.attempts >= 5) throw invalid();
    const proof = otpHash(body.recoveryId, challenge.emailHash, body.deviceId, body.otp);
    if (!timingSafeEqual(Buffer.from(proof, 'hex'), Buffer.from(challenge.otpHash, 'hex'))) {
      await store.failRecoveryAttempt(challengeHash, body.deviceId, timestamp);
      throw invalid();
    }
    const purchases = await store.listRecoveryPurchases(challenge.emailHash);
    if (!purchases.length) throw invalid();
    const recoveryToken = randomBytes(32).toString('hex');
    if (!await store.verifyRecovery({ challengeHash, emailHash: challenge.emailHash, deviceId: body.deviceId, otpHash: proof,
      now: timestamp, sessionHash: hash(recoveryToken), purchases: purchases.map(({ email, ...purchase }) => purchase), expiresAt: timestamp + 600 })) throw invalid();
    return { recoveryToken, purchases: purchases.map(purchase => ({ licenseId: purchase.licenseId, purchasedAt: purchase.purchasedAt,
      requiresTransfer: Boolean(purchase.deviceId && purchase.deviceId !== body.deviceId) })), environment };
  }
  async function complete(body) {
    if (!fields(body, ['recoveryToken', 'licenseId', 'deviceId', 'acknowledgeTransfer']) || !hex(body.recoveryToken) || !hex(body.deviceId) || typeof body.licenseId !== 'string' || !/^aot_[A-Za-z0-9_-]{1,80}$/.test(body.licenseId) || typeof body.acknowledgeTransfer !== 'boolean') throw invalid();
    const result = await store.completeRecovery({ sessionHash: hash(body.recoveryToken), licenseId: body.licenseId,
      deviceId: body.deviceId, acknowledgeTransfer: body.acknowledgeTransfer, now: now() });
    if (!result) throw invalid();
    if (result.error) throw new RequestError(409, result.error);
    const payload = Buffer.from(JSON.stringify({ v: 1, product: 'aotia', licenseId: result.licenseId, deviceId: body.deviceId, seats: 1, issuedAt: result.issuedAt, environment }));
    return { license: `${payload.toString('base64url')}.${sign(null, payload, signingKey(seed)).toString('base64url')}`, environment };
  }
  return { request, verify, complete, deliverRecoveryMail };
}
