import test from 'node:test';
import assert from 'node:assert/strict';
import { renderRecoveryEmail } from '../lambda/licensing/recovery-email.mjs';
for (const locale of ['en', 'zh']) test(`recovery email ${locale} clearly distinguishes short-lived OTP from perpetual activation`, () => {
  const rendered = renderRecoveryEmail({ otp: '012345', locale, sandbox: true });
  assert.match(rendered.subject, /^\[TEST\]/); assert.match(rendered.html, /012345/);
  assert.ok(rendered.html.includes(`https://aotia.app/${locale}/help/`));
  assert.ok(rendered.text.includes(locale === 'zh' ? '这不是激活码' : 'not an activation code'));
  assert.ok(rendered.text.includes('10')); assert.ok(rendered.html.includes('info@nvapp.ai'));
});
test('email renderer rejects injected or malformed OTPs', () => {
  assert.throws(() => renderRecoveryEmail({ otp: '<img>', locale: 'en', sandbox: true }));
});
