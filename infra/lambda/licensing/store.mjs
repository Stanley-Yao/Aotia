import { GetCommand, PutCommand, TransactWriteCommand, UpdateCommand } from '@aws-sdk/lib-dynamodb';
import { hash, normalizeEmail } from './identity.mjs';

const key = (pk, sk = 'META') => ({ pk, sk });
const conditional = error => ['ConditionalCheckFailedException', 'TransactionCanceledException'].includes(error.name);
export function createStore(client, TableName) {
  const get = async pk => (await client.send(new GetCommand({ TableName, Key: key(pk), ConsistentRead: true }))).Item;
  return {
    async issue(order) {
      const orderKey = key(`ORDER#${order.sessionId}`);
      const record = { ...orderKey, ...order, status: 'active', emailState: 'pending' };
      const license = { ...key(`LICENSE#${order.codeHash}`), licenseId: order.licenseId, status: 'active', sessionId: order.sessionId, seats: 1 };
      const pointer = { ...key(`EMAIL#${hash(normalizeEmail(order.email))}`, `LICENSE#${order.codeHash}`), codeHash: order.codeHash, sessionId: order.sessionId, licenseId: order.licenseId, createdAt: order.createdAt };
      const writes = [record, license, pointer];
      if (order.paymentIntent) writes.push({ ...key(`PAYMENT#${order.paymentIntent}`), codeHash: order.codeHash, sessionId: order.sessionId, status: 'active' });
      try {
        await client.send(new TransactWriteCommand({ TransactItems: writes.map(Item => ({ Put: { TableName, Item, ConditionExpression: 'attribute_not_exists(pk)' } })) }));
        return record;
      } catch (error) {
        if (!conditional(error)) throw error;
        const existing = await get(orderKey.pk);
        if (!existing && order.paymentIntent && (await get(`PAYMENT#${order.paymentIntent}`))?.status === 'revoked') return null;
        if (!existing || existing.codeHash !== order.codeHash || existing.licenseId !== order.licenseId) throw error;
        return existing;
      }
    },
    async claimEmail(sessionId, owner, now) {
      try {
        await client.send(new UpdateCommand({ TableName, Key: key(`ORDER#${sessionId}`),
          UpdateExpression: 'SET emailOwner = :owner, emailLease = :lease',
          ConditionExpression: '#status = :active AND emailState <> :sent AND (attribute_not_exists(emailLease) OR emailLease < :now)',
          ExpressionAttributeNames: { '#status': 'status' }, ExpressionAttributeValues: { ':owner': owner, ':lease': now + 60, ':now': now, ':active': 'active', ':sent': 'sent' } }));
        return true;
      } catch (error) { if (error.name === 'ConditionalCheckFailedException') return false; throw error; }
    },
    async finishEmail(sessionId, owner) {
      await client.send(new UpdateCommand({ TableName, Key: key(`ORDER#${sessionId}`), UpdateExpression: 'SET emailState = :sent REMOVE emailOwner, emailLease', ConditionExpression: 'emailOwner = :owner', ExpressionAttributeValues: { ':sent': 'sent', ':owner': owner } }));
    },
    async releaseEmail(sessionId, owner) {
      try { await client.send(new UpdateCommand({ TableName, Key: key(`ORDER#${sessionId}`), UpdateExpression: 'REMOVE emailOwner, emailLease', ConditionExpression: 'emailOwner = :owner', ExpressionAttributeValues: { ':owner': owner } })); }
      catch (error) { if (error.name !== 'ConditionalCheckFailedException') throw error; }
    },
    async activate(codeHash, deviceId) {
      const current = await get(`LICENSE#${codeHash}`);
      if (current?.status !== 'active') return null;
      if (current.deviceId) return current.deviceId === deviceId ? current : null;
      try {
        return (await client.send(new UpdateCommand({ TableName, Key: key(`LICENSE#${codeHash}`), UpdateExpression: 'SET deviceId = :device, bindingRevision = if_not_exists(bindingRevision, :zero) + :one',
          ConditionExpression: '#status = :active AND attribute_not_exists(deviceId)',
          ExpressionAttributeNames: { '#status': 'status' }, ExpressionAttributeValues: { ':active': 'active', ':device': deviceId, ':zero': 0, ':one': 1 }, ReturnValues: 'ALL_NEW' }))).Attributes;
      } catch (error) {
        if (error.name !== 'ConditionalCheckFailedException') throw error;
        const actual = await get(`LICENSE#${codeHash}`);
        return actual?.status === 'active' && actual.deviceId === deviceId ? actual : null;
      }
    },
    async revokePayment(paymentIntent) {
      const paymentKey = `PAYMENT#${paymentIntent}`;
      let payment = await get(paymentKey);
      if (!payment) {
        try {
          // A refund can arrive after Stripe was read but before issuance commits.
          await client.send(new PutCommand({ TableName, Item: { ...key(paymentKey), status: 'revoked' }, ConditionExpression: 'attribute_not_exists(pk)' }));
          return;
        } catch (error) {
          if (error.name !== 'ConditionalCheckFailedException') throw error;
          payment = await get(paymentKey);
          if (!payment) throw error;
        }
      }
      if (payment.status === 'revoked') return;
      await client.send(new TransactWriteCommand({ TransactItems: [paymentKey, `LICENSE#${payment.codeHash}`, `ORDER#${payment.sessionId}`].map(pk => ({ Update: { TableName, Key: key(pk), UpdateExpression: 'SET #status = :revoked', ConditionExpression: 'attribute_exists(pk)', ExpressionAttributeNames: { '#status': 'status' }, ExpressionAttributeValues: { ':revoked': 'revoked' } } })) }));
    },
  };
}
