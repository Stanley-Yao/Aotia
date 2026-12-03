import { GetCommand, TransactWriteCommand, UpdateCommand, paginateQuery } from '@aws-sdk/lib-dynamodb';
import { hash, normalizeEmail } from './identity.mjs';

const key = pk => ({ pk, sk: 'META' });
const conditional = error => error.name === 'ConditionalCheckFailedException' || (error.name === 'TransactionCanceledException' && error.CancellationReasons?.some(reason => reason.Code === 'ConditionalCheckFailed'));
export class RecoveryRateLimited extends Error {}

export function createRecoveryStore(client, TableName) {
  const get = async pk => (await client.send(new GetCommand({ TableName, Key: key(pk), ConsistentRead: true }))).Item;
  const sameChallenge = (challenge, args) => challenge.emailHash === args.emailHash && challenge.deviceId === args.deviceId ? { created: false, challenge } : null;
  const completed = async (session, licenseId, deviceId) => {
    if (session.state !== 'completed' || session.selectedLicenseId !== licenseId) return null;
    const purchase = session.purchases.find(item => item.licenseId === licenseId);
    if (!purchase) return null;
    const license = await get(`LICENSE#${purchase.codeHash}`);
    return license?.status === 'active' && license.licenseId === licenseId && license.deviceId === deviceId && (license.bindingRevision ?? 0) === session.completedRevision
      ? { licenseId, issuedAt: session.completedAt } : null;
  };
  return {
    async beginRecovery(args) {
      const { challengeHash, emailHash, deviceId, locale, otpHash, nonce, now, expiresAt } = args;
      const existing = await get(`RECOVERY#${challengeHash}`);
      if (existing) return sameChallenge(existing, args);
      const challenge = { ...key(`RECOVERY#${challengeHash}`), emailHash, deviceId, locale, otpHash, nonce, state: 'pending', attempts: 0, mailState: 'pending', createdAt: now, expiresAt };
      try {
        await client.send(new TransactWriteCommand({ TransactItems: [
          { Update: { TableName, Key: key(`RECOVERY_RATE#${emailHash}#${Math.floor(now / 3600)}`),
            UpdateExpression: 'SET requests = if_not_exists(requests, :zero) + :one, nextSendAt = :next, expiresAt = :expiry',
            ConditionExpression: '(attribute_not_exists(requests) OR requests < :limit) AND (attribute_not_exists(nextSendAt) OR nextSendAt <= :now)',
            ExpressionAttributeValues: { ':zero': 0, ':one': 1, ':next': now + 60, ':expiry': now + 7200, ':limit': 5, ':now': now } } },
          { Put: { TableName, Item: challenge, ConditionExpression: 'attribute_not_exists(pk)' } },
          { Update: { TableName, Key: key(`RECOVERY_COOLDOWN#${emailHash}`),
            UpdateExpression: 'SET nextSendAt = :next, expiresAt = :expiry',
            ConditionExpression: 'attribute_not_exists(nextSendAt) OR nextSendAt <= :now',
            ExpressionAttributeValues: { ':next': now + 60, ':expiry': now + 7200, ':now': now } } },
        ] }));
        return { created: true, challenge };
      } catch (error) {
        if (!conditional(error)) throw error;
        const raced = await get(`RECOVERY#${challengeHash}`);
        if (raced) return sameChallenge(raced, args);
        if ([0, 2].some(index => error.CancellationReasons?.[index]?.Code === 'ConditionalCheckFailed')) throw new RecoveryRateLimited('recovery_rate_limited');
        throw error;
      }
    },
    getRecovery: challengeHash => get(`RECOVERY#${challengeHash}`),
    async claimRecoveryMail(challengeHash, owner, now) {
      try {
        await client.send(new UpdateCommand({ TableName, Key: key(`RECOVERY#${challengeHash}`),
          UpdateExpression: 'SET mailOwner = :owner, mailLease = :lease',
          ConditionExpression: '#state = :pending AND expiresAt > :now AND mailState <> :sent AND (attribute_not_exists(mailLease) OR mailLease <= :now)',
          ExpressionAttributeNames: { '#state': 'state' }, ExpressionAttributeValues: { ':pending': 'pending', ':sent': 'sent', ':now': now, ':owner': owner, ':lease': now + 60 } }));
        return true;
      } catch (error) { if (conditional(error)) return false; throw error; }
    },
    async finishRecoveryMail(challengeHash, owner) {
      await client.send(new UpdateCommand({ TableName, Key: key(`RECOVERY#${challengeHash}`), UpdateExpression: 'SET mailState = :sent REMOVE mailOwner, mailLease', ConditionExpression: 'mailOwner = :owner', ExpressionAttributeValues: { ':sent': 'sent', ':owner': owner } }));
    },
    async releaseRecoveryMail(challengeHash, owner) {
      try {
        await client.send(new UpdateCommand({ TableName, Key: key(`RECOVERY#${challengeHash}`), UpdateExpression: 'REMOVE mailOwner, mailLease', ConditionExpression: 'mailOwner = :owner', ExpressionAttributeValues: { ':owner': owner } }));
      } catch (error) { if (!conditional(error)) throw error; }
    },
    async listRecoveryPurchases(emailHash) {
      const purchases = [];
      for await (const page of paginateQuery({ client }, { TableName, KeyConditionExpression: 'pk = :email', ExpressionAttributeValues: { ':email': `EMAIL#${emailHash}` }, ConsistentRead: true })) {
        for (const pointer of page.Items ?? []) {
          if (!pointer.codeHash || !pointer.sessionId || !pointer.licenseId) continue;
          const [license, order] = await Promise.all([get(`LICENSE#${pointer.codeHash}`), get(`ORDER#${pointer.sessionId}`)]);
          if (license?.status !== 'active' || order?.status !== 'active' || order.sessionId !== pointer.sessionId || order.codeHash !== pointer.codeHash || order.licenseId !== pointer.licenseId || license.licenseId !== pointer.licenseId || license.sessionId !== pointer.sessionId) continue;
          let normalized;
          try { normalized = normalizeEmail(order.email); } catch { continue; }
          if (!normalized || hash(normalized) !== emailHash) continue;
          purchases.push({ codeHash: pointer.codeHash, licenseId: pointer.licenseId, purchasedAt: order.createdAt, email: order.email, bindingRevision: license.bindingRevision ?? 0,
            ...(license.deviceId ? { deviceId: license.deviceId } : {}), ...(license.lastTransferAt !== undefined ? { lastTransferAt: license.lastTransferAt } : {}) });
        }
      }
      return purchases;
    },
    async failRecoveryAttempt(challengeHash, deviceId, now) {
      try {
        await client.send(new UpdateCommand({ TableName, Key: key(`RECOVERY#${challengeHash}`), UpdateExpression: 'SET attempts = attempts + :one',
          ConditionExpression: '#state = :pending AND deviceId = :device AND expiresAt > :now AND attempts < :limit',
          ExpressionAttributeNames: { '#state': 'state' }, ExpressionAttributeValues: { ':one': 1, ':pending': 'pending', ':device': deviceId, ':now': now, ':limit': 5 } }));
        return true;
      } catch (error) { if (conditional(error)) return false; throw error; }
    },
    async verifyRecovery({ challengeHash, emailHash, deviceId, otpHash, now, sessionHash, purchases, expiresAt }) {
      try {
        await client.send(new TransactWriteCommand({ TransactItems: [
          { Update: { TableName, Key: key(`RECOVERY#${challengeHash}`), UpdateExpression: 'SET #state = :verified',
            ConditionExpression: '#state = :pending AND deviceId = :device AND emailHash = :email AND otpHash = :otp AND expiresAt > :now AND attempts < :limit',
            ExpressionAttributeNames: { '#state': 'state' }, ExpressionAttributeValues: { ':verified': 'verified', ':pending': 'pending', ':device': deviceId, ':email': emailHash, ':otp': otpHash, ':now': now, ':limit': 5 } } },
          { Put: { TableName, Item: { ...key(`RECOVERY_SESSION#${sessionHash}`), state: 'verified', emailHash, deviceId, purchases, expiresAt }, ConditionExpression: 'attribute_not_exists(pk)' } },
        ] }));
        return true;
      } catch (error) { if (conditional(error)) return false; throw error; }
    },
    getRecoverySession: sessionHash => get(`RECOVERY_SESSION#${sessionHash}`),
    async completeRecovery({ sessionHash, licenseId, deviceId, acknowledgeTransfer, now }) {
      const session = await get(`RECOVERY_SESSION#${sessionHash}`);
      if (!session || session.expiresAt <= now || session.deviceId !== deviceId) return null;
      if (session.state === 'completed') return completed(session, licenseId, deviceId);
      if (session.state !== 'verified') return null;
      const purchase = session.purchases.find(item => item.licenseId === licenseId);
      if (!purchase) return null;
      const transfer = purchase.deviceId && purchase.deviceId !== deviceId;
      if (transfer && !acknowledgeTransfer) return { error: 'transfer_confirmation_required' };
      if (transfer && purchase.lastTransferAt !== undefined && now - purchase.lastTransferAt < 86400) return { error: 'transfer_rate_limited' };
      const revision = purchase.bindingRevision ?? 0;
      const nextRevision = revision + (purchase.deviceId !== deviceId ? 1 : 0);
      const values = { ':active': 'active', ':device': deviceId, ':license': licenseId, ':revision': revision, ':nextRevision': nextRevision };
      const revisionCondition = revision === 0 ? '(attribute_not_exists(bindingRevision) OR bindingRevision = :revision)' : 'bindingRevision = :revision';
      const deviceCondition = purchase.deviceId ? 'deviceId = :previous' : 'attribute_not_exists(deviceId)';
      if (purchase.deviceId) values[':previous'] = purchase.deviceId;
      if (transfer) { values[':now'] = now; values[':cutoff'] = now - 86400; }
      try {
        await client.send(new TransactWriteCommand({ TransactItems: [
          { Update: { TableName, Key: key(`RECOVERY_SESSION#${sessionHash}`),
            UpdateExpression: 'SET #state = :completed, selectedLicenseId = :license, completedAt = :now, completedRevision = :revision',
            ConditionExpression: '#state = :verified AND deviceId = :device AND expiresAt > :now',
            ExpressionAttributeNames: { '#state': 'state' }, ExpressionAttributeValues: { ':completed': 'completed', ':verified': 'verified', ':device': deviceId, ':license': licenseId, ':now': now, ':revision': nextRevision } } },
          { Update: { TableName, Key: key(`LICENSE#${purchase.codeHash}`),
            UpdateExpression: `SET deviceId = :device, bindingRevision = :nextRevision${transfer ? ', lastTransferAt = :now' : ''}`,
            ConditionExpression: `#status = :active AND licenseId = :license AND ${revisionCondition} AND ${deviceCondition}${transfer ? ' AND (attribute_not_exists(lastTransferAt) OR lastTransferAt <= :cutoff)' : ''}`,
            ExpressionAttributeNames: { '#status': 'status' }, ExpressionAttributeValues: values } },
        ] }));
        return { licenseId, issuedAt: now };
      } catch (error) {
        if (!conditional(error)) throw error;
        const raced = await get(`RECOVERY_SESSION#${sessionHash}`);
        if (!raced || raced.expiresAt <= now || raced.deviceId !== deviceId) return null;
        return completed(raced, licenseId, deviceId);
      }
    },
  };
}
