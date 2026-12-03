import test from 'node:test';
import assert from 'node:assert/strict';
import { createCrashHandler } from '../lambda/crashes/collector.mjs';

const report = { v: 1, appVersion: '0.2.5', build: '10', osVersion: '27.0.0', architecture: 'arm64', exceptionType: 1, signal: 11,
  frames: [{ module: 'app', binaryUUID: '11111111-2222-3333-4444-555555555555', offset: 1200 }] };
const request = (body = report) => ({ rawPath: '/diagnostics/crash', rawQueryString: '', requestContext: { http: { method: 'POST', sourceIp: '192.0.2.8', userAgent: 'private-user-agent' } }, headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });

test('accepted report logs only the diagnostic allowlist, excluding network context and identifiers', async () => {
  const logs = []; const handle = createCrashHandler(value => logs.push(value));
  assert.equal((await handle(request())).statusCode, 202);
  assert.deepEqual(logs, [report]);
  assert.doesNotMatch(JSON.stringify(logs), /192\.0\.2|private-user-agent|requestContext|sourceIp/);
});
test('unexpected private fields at every level reject the entire report instead of silently retaining them', async () => {
  const logs = []; const handle = createCrashHandler(value => logs.push(value));
  for (const field of ['email', 'deviceId', 'activationCode', 'originalText', 'translation', 'clipboard', 'path', 'user', 'timestamp']) {
    assert.equal((await handle(request({ ...report, [field]: 'private-sentinel' }))).statusCode, 400);
  }
  assert.equal((await handle(request({ ...report, frames: [{ ...report.frames[0], address: 123, path: '/Users/private' }] }))).statusCode, 400);
  assert.equal(logs.length, 0);
});
test('free-form diagnostic strings cannot masquerade as version or module fields', async () => {
  const handle = createCrashHandler(() => assert.fail('invalid report was logged'));
  for (const mutation of [{ appVersion: 'user@example.com' }, { build: 'activation-code' }, { osVersion: '/Users/private' }, { architecture: 'MacBook-stanley' },
    { exceptionType: 'reason with private text' }, { signal: -1 }, { frames: [{ ...report.frames[0], module: 'private-app-name' }] },
    { frames: [{ ...report.frames[0], binaryUUID: 'device-identifier' }] }, { frames: [{ ...report.frames[0], offset: 2 ** 50 }] }]) {
    assert.equal((await handle(request({ ...report, ...mutation }))).statusCode, 400);
  }
});
test('transport rejects query strings, auth/cookies, wrong routes/media/methods and oversized input without logging', async () => {
  const logs = []; const handle = createCrashHandler(value => logs.push(value));
  for (const mutation of [{ rawQueryString: 'email=private' }, { headers: { 'content-type': 'application/json', Cookie: 'user=private' } },
    { headers: { 'content-type': 'application/json', authorization: 'private-token' } }, { cookies: ['identity=private-sentinel'] }, { body: 'x'.repeat(16385) },
    { body: '{' }, { body: 'null' }, { body: '[]' }, { rawPath: '/other' }, { requestContext: { http: { method: 'GET' } } },
    { headers: { 'content-type': 'text/plain' } }]) {
    const result = await handle({ ...request(), ...mutation });
    assert.ok(result.statusCode >= 400 && result.statusCode < 500);
  }
  assert.equal(logs.length, 0);
});
test('base64 JSON is validated equally and report size/frame count stay bounded', async () => {
  const logs = []; const handle = createCrashHandler(value => logs.push(value));
  assert.equal((await handle({ ...request(), body: Buffer.from(JSON.stringify(report)).toString('base64'), isBase64Encoded: true })).statusCode, 202);
  assert.equal((await handle(request({ ...report, frames: Array(65).fill(report.frames[0]) }))).statusCode, 400);
  assert.equal(logs.length, 1);
});
test('logging failures return a generic error and do not expose private error messages', async () => {
  const handle = createCrashHandler(() => { throw new Error('private-provider-secret'); });
  const result = await handle(request()); assert.equal(result.statusCode, 503); assert.doesNotMatch(result.body, /private-provider/);
});
