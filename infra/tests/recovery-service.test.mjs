import test from 'node:test';
import assert from 'node:assert/strict';
import { createPublicKey, verify } from 'node:crypto';
import { createRecoveryService } from '../lambda/licensing/recovery.mjs';
import { signingKey } from '../lambda/licensing/service.mjs';
import { hash } from '../lambda/licensing/identity.mjs';

const seed = Buffer.alloc(32, 4).toString('base64');
const deviceId = 'a'.repeat(64);
function setup(environment = 'sandbox', allowlist = ['owner@example.com']) {
  let challenge, session, otp, queued, emailContent, attempts = 0, nonceCount = 0;
  const purchases = [{ licenseId: 'aot_example', codeHash: 'secret', email: 'Owner@Example.com', purchasedAt: 100, deviceId: 'b'.repeat(64), bindingRevision: 2 }];
  const store = {
    async beginRecovery(args) { challenge = { ...args, state: 'pending', attempts }; return { created: true, challenge }; },
    async getRecovery() { return challenge; },
    async listRecoveryPurchases() { return purchases; },
    async claimRecoveryMail() { return true; }, async finishRecoveryMail() {}, async releaseRecoveryMail() {},
    async failRecoveryAttempt() { challenge.attempts = ++attempts; },
    async verifyRecovery(args) { if (challenge.state !== 'pending') return false; challenge.state = 'verified'; session = args; return true; },
    async completeRecovery(args) { return args.acknowledgeTransfer ? { licenseId: args.licenseId, issuedAt: 200 } : { error: 'transfer_confirmation_required' }; },
  };
  const service = createRecoveryService({ store, seed, config: { environment, deliveryEmailAllowlist: allowlist }, now: () => 200, newNonce: () => (++nonceCount).toString(16).padStart(64, '0'),
    enqueue: async event => { queued = event; }, mailer: async content => { emailContent = content; otp = content.otp; assert.equal(content.email, 'Owner@Example.com'); } });
  return { service, purchases, resetChallenge() { challenge = undefined; }, get challenge() { return challenge; }, get session() { return session; }, get otp() { return otp; }, get queued() { return queued; }, get emailContent() { return emailContent; } };
}
const request = { email: ' Owner@Example.com ', deviceId, locale: 'en', requestId: '11111111-1111-4111-8111-111111111111' };
test('request does not look up purchases or send email, preventing purchase enumeration in the response path', async () => {
  const f = setup(); const response = await f.service.request(request);
  assert.match(response.recoveryId, /^[a-f0-9]{64}$/); assert.equal(f.otp, undefined);
  assert.equal(f.queued.recoveryId, response.recoveryId); assert.equal(f.challenge.emailHash, hash('owner@example.com'));
  assert.equal(JSON.stringify(f.challenge).includes('Owner@'), false);
});
test('verified mailbox ownership returns purchase choices without exposing stored device or activation hashes', async () => {
  const f = setup(); const { recoveryId } = await f.service.request(request);
  await f.service.deliverRecoveryMail({ recoveryId });
  const result = await f.service.verify({ recoveryId, deviceId, otp: f.otp });
  assert.match(result.recoveryToken, /^[a-f0-9]{64}$/);
  assert.deepEqual(result.purchases, [{ licenseId: 'aot_example', purchasedAt: 100, requiresTransfer: true }]);
  assert.equal(f.session.sessionHash, hash(result.recoveryToken)); assert.equal(f.session.purchases[0].bindingRevision, 2);
  await assert.rejects(f.service.verify({ recoveryId, deviceId, otp: f.otp }), /invalid_recovery/);
});
test('unknown addresses receive identical acknowledgment, but no verification email', async () => {
  const f = setup(); f.purchases.splice(0);
  const result = await f.service.request(request); await f.service.deliverRecoveryMail(result);
  assert.equal(result.expiresInSeconds, 600); assert.equal(f.otp, undefined);
});
test('five failed guesses lock the challenge even if the correct code is later supplied', async () => {
  const f = setup(); const { recoveryId } = await f.service.request(request); await f.service.deliverRecoveryMail({ recoveryId });
  const wrong = f.otp === '000000' ? '000001' : '000000';
  for (let i = 0; i < 5; i++) await assert.rejects(f.service.verify({ recoveryId, deviceId, otp: wrong }), /invalid_recovery/);
  await assert.rejects(f.service.verify({ recoveryId, deviceId, otp: f.otp }), /invalid_recovery/);
});
test('transfer requires acknowledgment and returns a perpetual signed license for only the requested Mac', async () => {
  const f = setup(); const body = { recoveryToken: 'd'.repeat(64), licenseId: 'aot_example', deviceId, acknowledgeTransfer: false };
  await assert.rejects(f.service.complete(body), /transfer_confirmation_required/);
  const response = await f.service.complete({ ...body, acknowledgeTransfer: true });
  const [payload, signature] = response.license.split('.').map(part => Buffer.from(part, 'base64url'));
  assert.equal(verify(null, payload, createPublicKey(signingKey(seed)), signature), true);
  assert.equal(JSON.parse(payload).deviceId, deviceId); assert.equal(JSON.parse(payload).expiresAt, undefined);
});
test('device mismatches and extra input fields fail before issuing sessions', async () => {
  const f = setup(); const { recoveryId } = await f.service.request(request); await f.service.deliverRecoveryMail({ recoveryId });
  await assert.rejects(f.service.verify({ recoveryId, deviceId: 'b'.repeat(64), otp: f.otp }), /invalid_recovery/);
  await assert.rejects(f.service.request({ ...request, activationCode: 'private' }), /invalid_recovery_request/);
});

test('TTL deletion never lets a captured old OTP authorize a recreated request', async () => {
  const f = setup(); const { recoveryId } = await f.service.request(request);
  await f.service.deliverRecoveryMail({ recoveryId }); const oldOTP = f.otp; const oldNonce = f.challenge.nonce;
  f.resetChallenge();
  await f.service.request(request);
  assert.notEqual(f.challenge.nonce, oldNonce);
  await assert.rejects(f.service.verify({ recoveryId, deviceId, otp: oldOTP }), /invalid_recovery/);
  await f.service.deliverRecoveryMail({ recoveryId });
  const result = await f.service.verify({ recoveryId, deviceId, otp: f.otp });
  assert.equal(result.purchases.length, 1);
});

test('production recovery delivers to the verified purchase email and signs only production licenses', async () => {
  const f = setup('production', []);
  const requested = await f.service.request(request); assert.equal(requested.environment, 'production');
  await f.service.deliverRecoveryMail(requested);
  assert.equal(f.emailContent.sandbox, false);
  const verified = await f.service.verify({ recoveryId: requested.recoveryId, deviceId, otp: f.otp });
  assert.equal(verified.environment, 'production');
  const result = await f.service.complete({ recoveryToken: verified.recoveryToken, licenseId: 'aot_example', deviceId, acknowledgeTransfer: true });
  const [payload, signature] = result.license.split('.').map(part => Buffer.from(part, 'base64url'));
  assert.equal(result.environment, 'production'); assert.equal(JSON.parse(payload).environment, 'production');
  assert.equal(verify(null, payload, createPublicKey(signingKey(seed)), signature), true);
});
test('sandbox recovery keeps its recipient restriction and environment allowlist is strict', async () => {
  const f = setup('sandbox', []); await f.service.deliverRecoveryMail(await f.service.request(request));
  assert.equal(f.otp, undefined);
  for (const environment of ['live', 'test', '', null]) assert.throws(() => setup(environment), /invalid_service_configuration/);
});
