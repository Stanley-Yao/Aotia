import { test } from 'node:test';
import assert from 'node:assert/strict';
import { renderLicenseEmail } from '../lambda/licensing/email.mjs';

const activationCode = 'AOTIA-DEMO-1234-5678-ABCD';

test('license delivery provides the complete code and actionable steps without requiring login', () => {
  const email = renderLicenseEmail({ activationCode });
  assert.equal(email.subject, 'Your Aotia activation code');
  for (const part of [activationCode, 'Settings → License', 'Paste your code', 'Activate online', 'One Mac', 'Lifetime updates', 'No login', 'works offline', 'info@nvapp.ai', 'nvapp.ai']) {
    assert.ok(email.text.includes(part), part);
    assert.ok(email.html.includes(part), part);
  }
  assert.match(email.text, /1\. Open Aotia[\s\S]*2\. Paste your code[\s\S]*3\. Activate online/);
  assert.match(email.html, /user-select:all/);
  assert.doesNotMatch(email.text, /TEST|sandbox/);
});

test('Chinese recipients receive localized instructions and entitlements', () => {
  for (const locale of ['zh', 'zh-CN', 'zh-TW']) {
    const email = renderLicenseEmail({ activationCode, locale });
    assert.equal(email.subject, '你的 Aotia 激活码');
    for (const part of ['一台 Mac', '终身更新', '无需登录', '离线使用', '设置 → 许可', '粘贴激活码', '联网激活']) {
      assert.ok(email.text.includes(part), part);
      assert.ok(email.html.includes(part), part);
    }
  }
  assert.equal(renderLicenseEmail({ activationCode, locale: 'fr' }).subject, 'Your Aotia activation code');
});

test('sandbox delivery cannot be mistaken for a real purchase in any part or language', () => {
  for (const locale of ['en', 'zh']) {
    const email = renderLicenseEmail({ activationCode, locale, sandbox: true });
    assert.match(email.subject, /^\[TEST\]/);
    const warning = locale === 'en' ? 'TEST EMAIL — NO REAL PURCHASE' : '测试邮件 — 不代表真实购买';
    assert.ok(email.text.startsWith(warning));
    assert.ok(email.html.indexOf(warning) < email.html.indexOf(activationCode));
    assert.match(email.text, locale === 'en' ? /does not confirm a real purchase or grant a production license/ : /不代表真实购买，也不授予正式许可/);
  }
});

test('malformed codes and header or link injection are rejected before rendering', () => {
  for (const code of [undefined, '', 'ABC', 'aotia-123456', '<script>alert(1)</script>', 'AOTIA-1234\nBcc:evil', 'A'.repeat(129), '-AOTIA-1234', 'AOTIA-1234-']) {
    assert.throws(() => renderLicenseEmail({ activationCode: code }), /Invalid activation code/);
  }
  for (const supportEmail of ['" onclick="alert(1)', 'info@example.com\r\nBcc:evil@example.com', 'javascript:alert(1)', 'info@example.com?subject=secret']) {
    assert.throws(() => renderLicenseEmail({ activationCode, supportEmail }), /Invalid support email/);
  }
  assert.throws(() => renderLicenseEmail({ activationCode, sandbox: 'false' }), /Invalid sandbox flag/);
});

test('valid special email characters are escaped while untrusted locale never reaches markup', () => {
  const supportEmail = "a&b'c@example.com";
  const email = renderLicenseEmail({ activationCode, supportEmail, locale: '<img src=x onerror=alert(1)>' });
  assert.match(email.html, /mailto:a%26b&#39;c@example\.com/);
  assert.match(email.html, />a&amp;b&#39;c@example\.com<\/a>/);
  assert.ok(email.text.includes(supportEmail));
  const special = renderLicenseEmail({ activationCode, supportEmail: 'a?b#c@example.com' });
  assert.match(special.html, /mailto:a%3Fb%23c@example\.com/);
  assert.doesNotMatch(email.html, /<img|onerror|alert\(/);
});

test('message is self-contained and never transports the activation secret in a link', () => {
  const { html, text } = renderLicenseEmail({ activationCode });
  assert.doesNotMatch(html, /<(?:script|img|iframe|link|style)\b|https?:\/\/|url\(/i);
  const hrefs = [...html.matchAll(/href="([^"]*)"/g)].map((match) => match[1]);
  assert.deepEqual(hrefs, ['mailto:info@nvapp.ai']);
  assert.ok(hrefs.every((href) => !href.includes(activationCode)));
  assert.doesNotMatch(text, /<[^>]+>/);
  assert.match(html, /<table role="presentation"/);
});
