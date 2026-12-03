import { test } from 'node:test';
import assert from 'node:assert/strict';
import { GetCommand, PutCommand, UpdateCommand, TransactWriteCommand } from '@aws-sdk/lib-dynamodb';
import { createStore } from '../lambda/licensing/store.mjs';

const keyOf = key => `${key.pk}|${key.sk}`;
function memoryClient() {
  const records = new Map();
  const conflict = name => Object.assign(new Error(name), { name });
  const client = { async send(command) {
    const p = command.input;
    if (command instanceof GetCommand) return { Item: structuredClone(records.get(keyOf(p.Key))) };
    if (command instanceof PutCommand) {
      assert.equal(p.ConditionExpression, 'attribute_not_exists(pk)');
      if (records.has(keyOf(p.Item))) throw conflict('ConditionalCheckFailedException');
      records.set(keyOf(p.Item), structuredClone(p.Item)); return {};
    }
    if (command instanceof TransactWriteCommand) {
      for (const { Put, Update } of p.TransactItems) {
        if (Put) { assert.equal(Put.ConditionExpression, 'attribute_not_exists(pk)'); if (records.has(keyOf(Put.Item))) throw conflict('TransactionCanceledException'); }
        if (Update) { assert.equal(Update.ConditionExpression, 'attribute_exists(pk)'); if (!records.has(keyOf(Update.Key))) throw conflict('TransactionCanceledException'); }
      }
      for (const { Put, Update } of p.TransactItems) {
        if (Put) records.set(keyOf(Put.Item), structuredClone(Put.Item));
        if (Update) records.get(keyOf(Update.Key)).status = 'revoked';
      }
      return {};
    }
    if (command instanceof UpdateCommand) throw Error('not_part_of_refund_fixture');
    throw Error('unexpected_command');
  } };
  return { client, records };
}
const order = { sessionId: 'cs_test_fixture', licenseId: 'license_fixture', codeHash: 'code_hash', email: 'fixture@example.invalid', locale: 'en', paymentIntent: 'pi_fixture', createdAt: 1 };
test('a refund before issuance persists a tombstone and prevents a stale paid read granting access', async () => {
  const { client, records } = memoryClient(), store = createStore(client, 'table');
  await store.revokePayment(order.paymentIntent);
  assert.equal(await store.issue(order), null);
  assert.equal(records.get('PAYMENT#pi_fixture|META').status, 'revoked');
  assert.equal(records.has('LICENSE#code_hash|META'), false);
  assert.equal(records.has('ORDER#cs_test_fixture|META'), false);
});
test('a refund racing issuance revokes the winning issuance rather than losing the refund', async () => {
  const { client, records } = memoryClient(), store = createStore(client, 'table');
  await Promise.all([store.issue(order), store.revokePayment(order.paymentIntent)]);
  assert.equal(records.get('PAYMENT#pi_fixture|META').status, 'revoked');
  if (records.has('LICENSE#code_hash|META')) assert.equal(records.get('LICENSE#code_hash|META').status, 'revoked');
  await store.revokePayment(order.paymentIntent);
  assert.equal(records.get('PAYMENT#pi_fixture|META').status, 'revoked');
});

test('separate purchases by one email retain separate recovery pointers without affecting issuance idempotency', async () => {
  const { client, records } = memoryClient(), store = createStore(client, 'table');
  await store.issue(order);
  await store.issue(order);
  await store.issue({ ...order, sessionId: 'second', licenseId: 'second', codeHash: 'second', paymentIntent: 'second' });
  const pointers = [...records.values()].filter(item => item.pk.startsWith('EMAIL#'));
  assert.equal(pointers.length, 2);
  assert.equal(new Set(pointers.map(item => item.pk)).size, 1);
  assert.deepEqual(pointers.map(item => item.sk).sort(), ['LICENSE#code_hash', 'LICENSE#second']);
});
test('first activation increments the binding revision while a same-device retry preserves it', async () => {
  let record = { pk: 'LICENSE#code', sk: 'META', status: 'active', licenseId: 'license' };
  const client = { async send(command) {
    if (command instanceof GetCommand) return { Item: structuredClone(record) };
    assert.ok(command instanceof UpdateCommand);
    assert.match(command.input.ConditionExpression, /attribute_not_exists\(deviceId\)/);
    assert.match(command.input.UpdateExpression, /bindingRevision = if_not_exists\(bindingRevision, :zero\) \+ :one/);
    record = { ...record, deviceId: 'device', bindingRevision: 1 };
    return { Attributes: structuredClone(record) };
  } };
  const store = createStore(client, 'table');
  assert.equal((await store.activate('code', 'device')).bindingRevision, 1);
  assert.equal((await store.activate('code', 'device')).bindingRevision, 1);
  assert.equal(await store.activate('code', 'other-device'), null);
});
test('a competing first activation forces a fresh read and never returns its losing device', async () => {
  let record = { pk: 'LICENSE#code', sk: 'META', status: 'active', licenseId: 'license' };
  let reads = 0;
  const client = { async send(command) {
    if (command instanceof GetCommand) { reads++; return { Item: structuredClone(record) }; }
    assert.ok(command instanceof UpdateCommand);
    record = { ...record, deviceId: 'winner', bindingRevision: 1 };
    throw Object.assign(new Error('race'), { name: 'ConditionalCheckFailedException' });
  } };
  assert.equal(await createStore(client, 'table').activate('code', 'loser'), null);
  assert.equal(reads, 2);
});
