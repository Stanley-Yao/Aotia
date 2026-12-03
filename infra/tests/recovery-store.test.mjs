import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { DynamoDBDocumentClient, GetCommand, QueryCommand, UpdateCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { createRecoveryStore, RecoveryRateLimited } from '../lambda/licensing/recovery-store.mjs';

const hash = value => createHash('sha256').update(value).digest('hex');
const keyOf = key => `${key.pk}|${key.sk}`;
const conflict = (transaction = false, index = 0) => Object.assign(new Error('conditional'), { name: transaction ? 'TransactionCanceledException' : 'ConditionalCheckFailedException', ...(transaction ? { CancellationReasons: Array.from({ length: index + 1 }, (_, i) => ({ Code: i === index ? 'ConditionalCheckFailed' : 'None' })) } : {}) });
function fixture(items = [], send) {
  const records = new Map(items.map(item => [keyOf(item), structuredClone(item)]));
  const commands = [];
  const client = Object.create(DynamoDBDocumentClient.prototype);
  client.send = async command => {
    commands.push(command);
    if (command instanceof GetCommand) { assert.equal(command.input.ConsistentRead, true); return { Item: structuredClone(records.get(keyOf(command.input.Key))) }; }
    return send(command, records, commands);
  };
  return { records, commands, store: createRecoveryStore(client, 'table') };
}
const challenge = { pk: 'RECOVERY#challenge', sk: 'META', emailHash: hash('buyer@example.com'), deviceId: 'new-device', locale: 'en', otpHash: 'otp', state: 'pending', attempts: 0, expiresAt: 500, mailState: 'pending' };
const begin = { challengeHash: 'challenge', emailHash: challenge.emailHash, deviceId: challenge.deviceId, locale: 'en', otpHash: 'otp', nonce: '12'.repeat(32), now: 100, expiresAt: 500 };
const snapshot = { codeHash: 'code', licenseId: 'license', purchasedAt: 1, email: 'buyer@example.com', deviceId: 'old-device', bindingRevision: 1 };
const session = { pk: 'RECOVERY_SESSION#session', sk: 'META', state: 'verified', emailHash: challenge.emailHash, deviceId: 'new-device', purchases: [snapshot], expiresAt: 500 };
const license = { pk: 'LICENSE#code', sk: 'META', licenseId: 'license', sessionId: 'order', status: 'active', deviceId: 'old-device', bindingRevision: 1 };
const complete = { sessionHash: 'session', licenseId: 'license', deviceId: 'new-device', acknowledgeTransfer: true, now: 100 };

test('replaying an issued challenge does not consume another email send allowance or accept a different device', async () => {
  const { store, commands } = fixture([challenge]);
  assert.equal((await store.beginRecovery(begin)).created, false);
  assert.equal(await store.beginRecovery({ ...begin, deviceId: 'intruder' }), null);
  assert.equal(commands.every(command => command instanceof GetCommand), true);
});
test('all addresses atomically consume hourly and cooldown allowances before any mail lookup', async () => {
  const { store, commands } = fixture([], async command => {
    assert.ok(command instanceof TransactWriteCommand);
    const [rate, recovery] = command.input.TransactItems;
    assert.equal(rate.Update.Key.pk, `RECOVERY_RATE#${challenge.emailHash}#0`);
    assert.match(rate.Update.ConditionExpression, /requests < :limit/);
    assert.match(rate.Update.ConditionExpression, /nextSendAt <= :now/);
    assert.equal(rate.Update.ExpressionAttributeValues[':limit'], 5);
    assert.equal(rate.Update.ExpressionAttributeValues[':next'], 160);
    assert.equal(recovery.Put.Item.mailState, 'pending');
    assert.equal(recovery.Put.ConditionExpression, 'attribute_not_exists(pk)');
    throw conflict(true);
  });
  await assert.rejects(store.beginRecovery(begin), RecoveryRateLimited);
  assert.equal(commands.some(command => command instanceof QueryCommand), false);
});
test('verification commits only once and carries the bound device, expiry and guess limit into its database condition', async () => {
  let won = false;
  const { store } = fixture([challenge], async command => {
    assert.ok(command instanceof TransactWriteCommand);
    const [verify, token] = command.input.TransactItems;
    for (const part of ['#state = :pending', 'deviceId = :device', 'otpHash = :otp', 'attempts < :limit', 'expiresAt > :now', 'emailHash = :email']) assert.ok(verify.Update.ConditionExpression.includes(part));
    assert.equal(token.Put.Item.pk, 'RECOVERY_SESSION#token');
    assert.equal(token.Put.ConditionExpression, 'attribute_not_exists(pk)');
    if (won) throw conflict(true);
    won = true;
    return {};
  });
  const args = { challengeHash: 'challenge', deviceId: 'new-device', otpHash: 'otp', now: 100, sessionHash: 'token', emailHash: challenge.emailHash, purchases: [snapshot], expiresAt: 400 };
  assert.equal(await store.verifyRecovery(args), true);
  assert.equal(await store.verifyRecovery(args), false);
});
test('failed attempts retain expiry, device and five-guess guards in the atomic increment', async () => {
  const { store } = fixture([], async command => {
    assert.ok(command instanceof UpdateCommand);
    for (const part of ['#state = :pending', 'deviceId = :device', 'attempts < :limit', 'expiresAt > :now']) assert.ok(command.input.ConditionExpression.includes(part));
    assert.equal(command.input.ExpressionAttributeValues[':limit'], 5);
    assert.match(command.input.UpdateExpression, /attempts/);
    throw conflict();
  });
  assert.equal(await store.failRecoveryAttempt('challenge', 'new-device', 100), false);
});
test('unowned selections, expired sessions and cross-device tokens never mutate a license', async () => {
  for (const [item, args] of [[session, { ...complete, licenseId: 'unowned' }], [{ ...session, expiresAt: 100 }, complete], [session, { ...complete, deviceId: 'intruder' }]]) {
    const { store, commands } = fixture([item, license]);
    assert.equal(await store.completeRecovery(args), null);
    assert.equal(commands.every(command => command instanceof GetCommand), true);
  }
});
test('moving an existing binding requires explicit consent and enforces its cooldown', async () => {
  const { store } = fixture([session, license]);
  assert.deepEqual(await store.completeRecovery({ ...complete, acknowledgeTransfer: false }), { error: 'transfer_confirmation_required' });
  const recent = { ...session, purchases: [{ ...snapshot, lastTransferAt: 90 }] };
  assert.deepEqual(await fixture([recent, { ...license, lastTransferAt: 90 }]).store.completeRecovery(complete), { error: 'transfer_rate_limited' });
});
test('a stale transfer snapshot cannot overwrite another transfer or grant a refunded license', async () => {
  for (const current of [{ ...license, bindingRevision: 2 }, { ...license, status: 'revoked' }]) {
    const { store } = fixture([session, current], async command => {
      const update = command.input.TransactItems.find(item => item.Update?.Key.pk === 'LICENSE#code').Update;
      for (const part of ['#status = :active', 'bindingRevision = :revision', 'deviceId = :previous', 'licenseId = :license']) assert.ok(update.ConditionExpression.includes(part));
      assert.equal(update.ExpressionAttributeValues[':revision'], 1);
      throw conflict(true, 1);
    });
    assert.equal(await store.completeRecovery(complete), null);
  }
});
test('same-device recovery does not restart transfer cooldown or increment the revision', async () => {
  const own = { ...snapshot, deviceId: 'new-device', lastTransferAt: 99 };
  const { store } = fixture([{ ...session, purchases: [own] }, { ...license, deviceId: 'new-device', lastTransferAt: 99 }], async command => {
    const updates = command.input.TransactItems.filter(item => item.Update).map(item => item.Update);
    const binding = updates.find(item => item.Key.pk === 'LICENSE#code');
    assert.doesNotMatch(binding.UpdateExpression, /lastTransferAt/);
    assert.equal(binding.ExpressionAttributeValues[':nextRevision'], 1);
    return {};
  });
  assert.deepEqual(await store.completeRecovery({ ...complete, acknowledgeTransfer: false }), { licenseId: 'license', issuedAt: 100 });
});
test('a lost completion response is recoverable only while its exact binding remains active', async () => {
  const done = { ...session, state: 'completed', selectedLicenseId: 'license', completedAt: 95, completedRevision: 2 };
  for (const [current, expected] of [[{ ...license, deviceId: 'new-device', bindingRevision: 2 }, { licenseId: 'license', issuedAt: 95 }], [{ ...license, deviceId: 'new-device', bindingRevision: 3 }, null], [{ ...license, deviceId: 'new-device', bindingRevision: 2, status: 'revoked' }, null]]) {
    assert.deepEqual(await fixture([done, current]).store.completeRecovery(complete), expected);
  }
});
test('paginated email pointers preserve multiple purchases and reject mismatched or refunded records', async () => {
  const items = [license, { pk: 'ORDER#order', sk: 'META', sessionId: 'order', codeHash: 'code', licenseId: 'license', email: ' Buyer@Example.Com ', status: 'active', createdAt: 1 }, { ...license, pk: 'LICENSE#second', licenseId: 'second', sessionId: 'second-order' }, { pk: 'ORDER#second-order', sk: 'META', sessionId: 'second-order', codeHash: 'second', licenseId: 'second', email: 'buyer@example.com', status: 'active', createdAt: 2 }];
  let pages = 0;
  const { store } = fixture(items, async command => {
    assert.ok(command instanceof QueryCommand);
    assert.equal(command.input.ConsistentRead, true);
    pages++;
    if (pages === 1) return { Items: [{ codeHash: 'code', licenseId: 'license', sessionId: 'order' }], LastEvaluatedKey: { pk: `EMAIL#${challenge.emailHash}`, sk: 'LICENSE#code' } };
    assert.equal(command.input.ExclusiveStartKey.sk, 'LICENSE#code');
    return { Items: [{ codeHash: 'second', licenseId: 'second', sessionId: 'second-order' }, { codeHash: 'code', licenseId: 'forged', sessionId: 'order' }] };
  });
  assert.deepEqual((await store.listRecoveryPurchases(challenge.emailHash)).map(item => item.licenseId), ['license', 'second']);
  assert.equal(pages, 2);
});

test('mail leases suppress duplicate sends and cannot finish or release another worker’s claim', async () => {
  const { store } = fixture([], async command => {
    assert.ok(command instanceof UpdateCommand);
    const input = command.input;
    if (input.UpdateExpression.startsWith('SET mailOwner')) {
      for (const part of ['#state = :pending', 'expiresAt > :now', 'mailState <> :sent', 'mailLease <= :now']) assert.ok(input.ConditionExpression.includes(part));
      assert.equal(input.ExpressionAttributeValues[':lease'], 160);
    } else {
      assert.equal(input.ConditionExpression, 'mailOwner = :owner');
      assert.equal(input.ExpressionAttributeValues[':owner'], 'worker');
    }
    throw conflict();
  });
  assert.equal(await store.claimRecoveryMail('challenge', 'worker', 100), false);
  await store.releaseRecoveryMail('challenge', 'worker');
  await assert.rejects(store.finishRecoveryMail('challenge', 'worker'), { name: 'ConditionalCheckFailedException' });
});

test('a completed transfer invalidates a separately verified session with the old binding snapshot', async () => {
  // Controlled ordering models the conditional commit, not DynamoDB atomicity itself.
  const secondSession = { ...session, pk: 'RECOVERY_SESSION#other-session', deviceId: 'third-device' };
  const { store, records } = fixture([session, secondSession, license], async (command, records) => {
    assert.ok(command instanceof TransactWriteCommand);
    const [sessionWrite, licenseWrite] = command.input.TransactItems.map(item => item.Update);
    const current = records.get(keyOf(licenseWrite.Key));
    const values = licenseWrite.ExpressionAttributeValues;
    assert.match(licenseWrite.ConditionExpression, /bindingRevision = :revision/);
    assert.match(licenseWrite.ConditionExpression, /deviceId = :previous/);
    if (current.bindingRevision !== values[':revision'] || current.deviceId !== values[':previous']) throw conflict(true, 1);
    Object.assign(current, { deviceId: values[':device'], bindingRevision: values[':nextRevision'], lastTransferAt: values[':now'] });
    Object.assign(records.get(keyOf(sessionWrite.Key)), { state: 'completed', selectedLicenseId: 'license', completedAt: 100, completedRevision: 2 });
    return {};
  });
  assert.deepEqual(await store.completeRecovery(complete), { licenseId: 'license', issuedAt: 100 });
  assert.equal(await store.completeRecovery({ ...complete, sessionHash: 'other-session', deviceId: 'third-device' }), null);
  assert.equal(records.get('LICENSE#code|META').deviceId, 'new-device');
  assert.equal(records.get('RECOVERY_SESSION#other-session|META').state, 'verified');
});

test('an activation between verification and completion prevents recovery from claiming an unbound snapshot', async () => {
  const unbound = { ...snapshot, bindingRevision: 0 };
  delete unbound.deviceId;
  const { store } = fixture([{ ...session, purchases: [unbound] }, license], async command => {
    const binding = command.input.TransactItems[1].Update;
    assert.match(binding.ConditionExpression, /attribute_not_exists\(deviceId\)/);
    assert.match(binding.ConditionExpression, /attribute_not_exists\(bindingRevision\) OR bindingRevision = :revision/);
    assert.equal(binding.ExpressionAttributeValues[':revision'], 0);
    assert.equal(binding.ExpressionAttributeValues[':nextRevision'], 1);
    assert.doesNotMatch(binding.UpdateExpression, /lastTransferAt/);
    throw conflict(true, 1);
  });
  assert.equal(await store.completeRecovery({ ...complete, acknowledgeTransfer: false }), null);
});

test('five rejected guesses exhaust a pending challenge while expiry and device mismatch never consume guesses', async () => {
  const { store, records } = fixture([challenge], async (command, records) => {
    assert.ok(command instanceof UpdateCommand);
    const input = command.input, values = input.ExpressionAttributeValues;
    const item = records.get(keyOf(input.Key));
    for (const part of ['#state = :pending', 'deviceId = :device', 'attempts < :limit', 'expiresAt > :now']) assert.ok(input.ConditionExpression.includes(part));
    assert.equal(values[':limit'], 5);
    if (item.state !== values[':pending'] || item.deviceId !== values[':device'] || item.expiresAt <= values[':now'] || item.attempts >= values[':limit']) throw conflict();
    item.attempts += values[':one'];
    return {};
  });
  assert.equal(await store.failRecoveryAttempt('challenge', 'intruder', 100), false);
  assert.equal(await store.failRecoveryAttempt('challenge', 'new-device', 500), false);
  for (let attempt = 0; attempt < 5; attempt++) assert.equal(await store.failRecoveryAttempt('challenge', 'new-device', 100), true);
  assert.equal(await store.failRecoveryAttempt('challenge', 'new-device', 100), false);
  assert.equal(records.get('RECOVERY#challenge|META').attempts, 5);
});

test('conditional transaction errors are handled but infrastructure errors propagate for retry and diagnosis', async () => {
  const unavailable = Object.assign(new Error('conflict'), { name: 'TransactionCanceledException', CancellationReasons: [{ Code: 'TransactionConflict' }] });
  const { store } = fixture([], async () => { throw unavailable; });
  await assert.rejects(store.beginRecovery(begin), error => error === unavailable);
  await assert.rejects(store.verifyRecovery({ challengeHash: 'challenge', emailHash: challenge.emailHash, deviceId: 'new-device', otpHash: 'otp', now: 100, sessionHash: 'token', purchases: [snapshot], expiresAt: 400 }), error => error === unavailable);
});

test('hourly caps, resend cooldowns and replay idempotency share one atomic write path for an unknown address', async () => {
  const { store, records } = fixture([], async (command, records) => {
    assert.ok(command instanceof TransactWriteCommand);
    const [rate, recovery] = command.input.TransactItems;
    const input = rate.Update, values = input.ExpressionAttributeValues;
    assert.match(input.ConditionExpression, /requests < :limit/);
    assert.match(input.ConditionExpression, /nextSendAt <= :now/);
    const item = records.get(keyOf(input.Key));
    if (item && (item.requests >= values[':limit'] || item.nextSendAt > values[':now'])) throw conflict(true);
    records.set(keyOf(input.Key), { ...input.Key, requests: (item?.requests ?? 0) + values[':one'], nextSendAt: values[':next'] });
    records.set(keyOf(recovery.Put.Item), structuredClone(recovery.Put.Item));
    return {};
  });
  assert.equal((await store.beginRecovery(begin)).created, true);
  assert.equal((await store.beginRecovery(begin)).created, false);
  await assert.rejects(store.beginRecovery({ ...begin, challengeHash: 'too-soon', now: 159 }), RecoveryRateLimited);
  for (let i = 1; i < 5; i++) assert.equal((await store.beginRecovery({ ...begin, challengeHash: `request-${i}`, now: 100 + 60 * i })).created, true);
  await assert.rejects(store.beginRecovery({ ...begin, challengeHash: 'sixth', now: 400 }), RecoveryRateLimited);
  assert.equal(records.get(`RECOVERY_RATE#${challenge.emailHash}#0|META`).requests, 5);
});

test('a duplicate request that loses the creation transaction reloads the winner instead of reporting a rate limit', async () => {
  const { store } = fixture([], async (command, records) => {
    records.set('RECOVERY#challenge|META', challenge);
    throw conflict(true);
  });
  assert.deepEqual(await store.beginRecovery(begin), { created: false, challenge });
});

test('email pointers cannot recover a refunded order, refunded license, or another customer’s purchase', async () => {
  const order = { pk: 'ORDER#order', sk: 'META', sessionId: 'order', codeHash: 'code', licenseId: 'license', email: 'buyer@example.com', status: 'active', createdAt: 1 };
  for (const [purchase, currentLicense] of [[{ ...order, status: 'revoked' }, license], [order, { ...license, status: 'revoked' }], [{ ...order, email: 'someone-else@example.com' }, license], [{ ...order, sessionId: 'someone-else' }, license]]) {
    const { store } = fixture([purchase, currentLicense], async command => {
      assert.ok(command instanceof QueryCommand);
      return { Items: [{ codeHash: 'code', licenseId: 'license', sessionId: 'order' }] };
    });
    assert.deepEqual(await store.listRecoveryPurchases(challenge.emailHash), []);
  }
});

test('a send just before the hour boundary still blocks another send until the full cooldown expires', async () => {
  const { store } = fixture([], async (command, records) => {
    const [rate, recovery, cooldown] = command.input.TransactItems;
    assert.ok(cooldown?.Update, 'a stable cooldown item must survive changes to the hourly bucket');
    assert.equal(cooldown.Update.Key.pk, `RECOVERY_COOLDOWN#${challenge.emailHash}`);
    assert.match(cooldown.Update.ConditionExpression, /nextSendAt <= :now/);
    const values = cooldown.Update.ExpressionAttributeValues;
    const current = records.get(keyOf(cooldown.Update.Key));
    if (current && current.nextSendAt > values[':now']) throw conflict(true, 2);
    records.set(keyOf(cooldown.Update.Key), { ...cooldown.Update.Key, nextSendAt: values[':next'] });
    records.set(keyOf(recovery.Put.Item), recovery.Put.Item);
    return {};
  });
  assert.equal((await store.beginRecovery({ ...begin, now: 3590 })).created, true);
  await assert.rejects(store.beginRecovery({ ...begin, challengeHash: 'after-boundary', now: 3600 }), RecoveryRateLimited);
  assert.equal((await store.beginRecovery({ ...begin, challengeHash: 'after-cooldown', now: 3650 })).created, true);
});

test('new challenges persist the OTP nonce while request retries keep the original nonce', async () => {
  const nonce = '12'.repeat(32);
  const { store } = fixture([], async (command, records) => {
    const item = command.input.TransactItems.find(write => write.Put)?.Put.Item;
    assert.equal(item.nonce, nonce);
    records.set(keyOf(item), structuredClone(item));
    return {};
  });
  const created = await store.beginRecovery({ ...begin, nonce });
  assert.equal(created.challenge.nonce, nonce);
  const replay = await store.beginRecovery({ ...begin, nonce: '34'.repeat(32) });
  assert.equal(replay.created, false);
  assert.equal(replay.challenge.nonce, nonce);
});
