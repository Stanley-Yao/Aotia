const escape = value => String(value).replace(/[&<>"']/g, char => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[char]);

export function renderRecoveryEmail({ otp, locale, sandbox }) {
  if (!/^\d{6}$/.test(otp)) throw new Error('invalid_recovery_code');
  const zh = locale === 'zh';
  const title = zh ? '恢复你的 Aotia 授权' : 'Restore your Aotia license';
  const intro = zh ? '在 Aotia 中输入以下验证码，查看购买记录并恢复此 Mac 的授权。' : 'Enter this verification code in Aotia to view your purchases and restore this Mac’s license.';
  const expires = zh ? '验证码 10 分钟内有效，仅限本次请求使用。' : 'This code expires in 10 minutes and works only for this request.';
  const safety = zh ? '这不是激活码。请勿转发此邮件或分享验证码。如果不是你发起的请求，可以忽略此邮件。' : 'This is not an activation code. Do not forward this email or share the code. If you did not request it, you can ignore this email.';
  const banner = sandbox ? (zh ? '沙盒测试 · 不涉及真实付款' : 'Sandbox test · No real payment') : '';
  const help = `https://aotia.app/${zh ? 'zh' : 'en'}/help/`;
  return {
    subject: `${sandbox ? '[TEST] ' : ''}${title}`,
    text: `${banner}\n\nAotia\n${title}\n\n${intro}\n\n${otp}\n\n${expires}\n${safety}\n\n${help}\ninfo@nvapp.ai\nCreated by nvapp.ai`,
    html: `<!doctype html><html lang="${zh ? 'zh-CN' : 'en'}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head><body style="margin:0;background:#f5f5f2;color:#242824;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Arial,sans-serif"><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td style="padding:40px 20px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;margin:auto;background:#fff;border:1px solid #e1e5df;border-radius:16px"><tr><td style="padding:36px"><p style="margin:0 0 28px;font-size:24px;font-weight:700;color:#355a43">Aotia</p>${banner ? `<p style="font-size:12px;color:#6b716b">${escape(banner)}</p>` : ''}<h1 style="font-size:28px;line-height:1.25;margin:0 0 20px">${escape(title)}</h1><p style="font-size:16px;line-height:1.65">${escape(intro)}</p><p style="padding:24px 12px;background:#f1f5ef;border-radius:12px;text-align:center;font-family:monospace;font-size:36px;font-weight:700;letter-spacing:8px;color:#355a43">${otp}</p><p style="font-size:14px;line-height:1.6">${escape(expires)}</p><p style="font-size:14px;line-height:1.6;color:#697069">${escape(safety)}</p><p style="margin-top:28px;font-size:14px"><a href="${help}" style="color:#355a43">${zh ? '需要帮助？' : 'Need help?'}</a> · <a href="mailto:info@nvapp.ai" style="color:#355a43">info@nvapp.ai</a></p></td></tr></table><p style="text-align:center;font-size:12px;color:#7d857b">Created by <a href="https://nvapp.ai" style="color:#7d857b">nvapp.ai</a></p></td></tr></table></body></html>`,
  };
}
