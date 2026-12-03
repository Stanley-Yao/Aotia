const escapeHtml = (value) => String(value).replace(/[&<>"']/g, (character) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
})[character]);

const copy = {
  en: {
    subject: 'Your Aotia activation code',
    eyebrow: 'AOTIA · LIFETIME LICENSE',
    title: 'A little less friction.\nA world of understanding.',
    intro: 'Thank you for choosing Aotia. Your lifetime license is ready — a quieter, more natural way to translate on your Mac.',
    codeLabel: 'YOUR ACTIVATION CODE',
    codeHint: 'Select and copy the complete code above. Keep this email for your records.',
    start: 'Make yourself at home.',
    steps: [
      ['Open Aotia', 'Go to Settings → License in the app.'],
      ['Paste your code', 'Copy the activation code above into the license field.'],
      ['Activate online', 'Click Activate while connected to the internet.'],
    ],
    includes: 'One Mac. Lifetime updates. No login.',
    offline: 'After the first activation, translation works offline. Your words stay on your Mac.',
    supportTitle: 'A hand, if you need one.',
    support: 'For activation help, contact',
    footer: 'Created by nvapp.ai',
    testTitle: 'TEST EMAIL — NO REAL PURCHASE',
    testBody: 'This email was generated in a sandbox. It does not confirm a real purchase or grant a production license.',
  },
  zh: {
    subject: '你的 Aotia 激活码',
    eyebrow: 'AOTIA · 终身许可',
    title: '少一点打扰，\n多一份理解。',
    intro: '感谢你选择 Aotia。你的终身许可已准备就绪，让 Mac 上的翻译更安静、更自然。',
    codeLabel: '你的激活码',
    codeHint: '选中并复制上方完整激活码。请保留此邮件，以便日后查阅。',
    start: '三步，开始使用。',
    steps: [
      ['打开 Aotia', '在应用中前往「设置 → 许可」（Settings → License）。'],
      ['粘贴激活码', '将上方完整激活码复制到许可输入框中。'],
      ['联网激活', '连接互联网，然后点击「激活」（Activate）。'],
    ],
    includes: '一台 Mac · 终身更新 · 无需登录',
    offline: '首次激活后，翻译可离线使用。你的文字始终留在 Mac 上。',
    supportTitle: '需要帮助？我们在这里。',
    support: '如需激活帮助，请联系',
    footer: '由 nvapp.ai 打造',
    testTitle: '测试邮件 — 不代表真实购买',
    testBody: '此邮件由沙盒环境生成，不代表真实购买，也不授予正式许可。',
  },
};

export function renderLicenseEmail({ activationCode, locale = 'en', supportEmail = 'info@nvapp.ai', sandbox = false }) {
  if (typeof activationCode !== 'string' || !/^[A-Z0-9][A-Z0-9-]{6,126}[A-Z0-9]$/.test(activationCode)) {
    throw new TypeError('Invalid activation code');
  }
  if (typeof supportEmail !== 'string' || !/^[A-Za-z0-9.!#$%&'*+\-/=?^_`{|}~]+@[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?\.[A-Za-z]{2,}$/.test(supportEmail)) {
    throw new TypeError('Invalid support email');
  }
  if (typeof sandbox !== 'boolean') throw new TypeError('Invalid sandbox flag');
  const language = typeof locale === 'string' && /^zh(?:-|$)/i.test(locale) ? 'zh' : 'en';
  const c = copy[language];
  const e = escapeHtml;
  const subject = `${sandbox ? '[TEST] ' : ''}${c.subject}`;
  const text = [
    ...(sandbox ? [c.testTitle, c.testBody, ''] : []),
    'Aotia', c.title.replace('\n', ' '), '', c.intro, '',
    c.codeLabel, activationCode, c.codeHint, '', c.start,
    ...c.steps.map(([title, detail], index) => `${index + 1}. ${title} — ${detail}`),
    '', c.includes, c.offline, '', `${c.support} ${supportEmail}`, c.footer,
  ].join('\n');
  const steps = c.steps.map(([title, detail], index) => `<tr>
    <td width="38" valign="top" style="width:38px;padding:0 0 22px;color:#365944;font-size:16px;line-height:25px;">0${index + 1}</td>
    <td valign="top" style="padding:0 0 22px;"><p style="margin:0 0 4px;font-size:16px;font-weight:600;line-height:25px;color:#202320;">${e(title)}</p><p style="margin:0;font-size:14px;line-height:23px;color:#555c55;">${e(detail)}</p></td>
  </tr>`).join('');
  const html = `<!doctype html>
<html lang="${language === 'zh' ? 'zh-CN' : 'en'}">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="color-scheme" content="light"><title>${e(subject)}</title></head>
<body style="margin:0;padding:0;background-color:#eceee8;color:#202320;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;background-color:#eceee8;font-family:'Avenir Next',Avenir,'Trebuchet MS',sans-serif;">
<tr><td align="center" style="padding:28px 12px;">
<table role="presentation" width="600" cellpadding="0" cellspacing="0" border="0" style="width:100%;max-width:600px;background-color:#faf9f6;">
${sandbox ? `<tr><td style="padding:20px 28px;background-color:#fff0d1;border-bottom:1px solid #d3b675;color:#704b16;"><p style="margin:0 0 6px;font-size:14px;font-weight:700;line-height:22px;">${e(c.testTitle)}</p><p style="margin:0;font-size:13px;line-height:21px;">${e(c.testBody)}</p></td></tr>` : ''}
<tr><td style="padding:32px 28px 24px;border-bottom:1px solid #d9ddd6;"><p style="margin:0;font-family:Georgia,'Times New Roman',serif;font-size:30px;line-height:36px;letter-spacing:-1px;">Aotia<span style="color:#365944;">.</span></p></td></tr>
<tr><td style="padding:36px 28px 28px;">
<p style="margin:0 0 18px;font-size:11px;font-weight:600;line-height:18px;letter-spacing:2px;color:#365944;">${e(c.eyebrow)}</p>
<h1 style="margin:0 0 22px;font-family:Georgia,'Times New Roman',serif;font-size:36px;font-weight:400;line-height:1.2;letter-spacing:-1px;">${c.title.split('\n').map(e).join('<br>')}</h1>
<p style="margin:0;font-size:15px;line-height:26px;color:#555c55;">${e(c.intro)}</p>
</td></tr>
<tr><td style="padding:0 28px 32px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;background-color:#253b2e;"><tr><td style="padding:24px 20px;">
<p style="margin:0 0 14px;font-size:11px;font-weight:600;line-height:18px;letter-spacing:1.5px;color:#d5dfd5;">${e(c.codeLabel)}</p>
<p dir="ltr" style="margin:0;font-family:'Courier New',Courier,monospace;font-size:22px;font-weight:700;line-height:34px;letter-spacing:1px;color:#ffffff;word-break:break-all;overflow-wrap:anywhere;user-select:all;">${e(activationCode)}</p>
</td></tr></table>
<p style="margin:12px 0 0;font-size:12px;line-height:20px;color:#555c55;">${e(c.codeHint)}</p>
</td></tr>
<tr><td style="padding:0 28px 8px;">
<h2 style="margin:0 0 24px;font-family:Georgia,'Times New Roman',serif;font-size:26px;font-weight:400;line-height:34px;">${e(c.start)}</h2>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;">${steps}</table>
</td></tr>
<tr><td style="padding:24px 28px;background-color:#f0f2ed;border-top:1px solid #d9ddd6;border-bottom:1px solid #d9ddd6;">
<p style="margin:0 0 8px;font-size:15px;font-weight:600;line-height:24px;color:#365944;">${e(c.includes)}</p>
<p style="margin:0;font-size:14px;line-height:24px;color:#555c55;">${e(c.offline)}</p>
</td></tr>
<tr><td style="padding:28px;">
<p style="margin:0 0 7px;font-size:15px;font-weight:600;line-height:24px;">${e(c.supportTitle)}</p>
<p style="margin:0;font-size:13px;line-height:22px;color:#555c55;">${e(c.support)} <a href="mailto:${e(encodeURIComponent(supportEmail).replace(/%40/g, '@'))}" style="color:#365944;text-decoration:underline;">${e(supportEmail)}</a></p>
</td></tr>
<tr><td style="padding:20px 28px;border-top:1px solid #d9ddd6;"><p style="margin:0;font-size:12px;line-height:20px;color:#555c55;">${e(c.footer)}</p></td></tr>
</table>
</td></tr></table>
</body></html>`;
  return { subject, html, text };
}
