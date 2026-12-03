'use client';

import { useRef, useState } from 'react';
import type { Locale } from '@/lib/copy';

export default function CheckoutButton({ apiURL, locale, environment }: { apiURL: string; locale: Locale; environment: string }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const requestId = useRef<string | null>(null);
  async function checkout() {
    if (busy) return;
    setBusy(true); setError('');
    requestId.current ??= crypto.randomUUID();
    let stage = 'request';
    let status: number | null = null;
    try {
      const response = await fetch(`${apiURL}/checkout`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ locale, requestId: requestId.current }),
        credentials: 'omit', referrerPolicy: 'no-referrer', cache: 'no-store',
        signal: AbortSignal.timeout(30000),
      });
      status = response.status;
      stage = 'http';
      if (!response.ok) throw new Error('checkout_unavailable');
      stage = 'response_json';
      const result = await response.json();
      stage = 'environment';
      if (!['sandbox', 'production'].includes(environment) || result.environment !== environment) throw new Error('checkout_unavailable');
      stage = 'checkout_url';
      const url = typeof result.url === 'string' ? new URL(result.url) : null;
      const sessionPrefix = environment === 'production' ? 'cs_live_' : 'cs_test_';
      const checkoutPath = new RegExp(`^/[a-z]/pay/${sessionPrefix}[A-Za-z0-9_]+$`);
      stage = 'checkout_origin';
      if (!url || url.origin !== 'https://checkout.stripe.com' || url.username || url.password) throw new Error('checkout_unavailable');
      stage = 'checkout_path';
      if (!checkoutPath.test(url.pathname)) throw new Error('checkout_unavailable');
      stage = 'navigation';
      window.location.assign(url.href);
    } catch (failure) {
      const name = failure && typeof failure === 'object' && 'name' in failure ? failure.name : undefined;
      const errorName = typeof name === 'string' && ['Error', 'TypeError', 'SyntaxError', 'AbortError', 'TimeoutError', 'SecurityError'].includes(name) ? name : 'UnknownError';
      console.warn('Aotia checkout failed', JSON.stringify({ stage, status, errorName }));
      setError(locale === 'zh' ? '暂时无法打开付款页，请稍后重试或联系 info@nvapp.ai。' : 'Checkout is temporarily unavailable. Retry or contact info@nvapp.ai.');
    }
    finally { setBusy(false); }
  }
  return <div>
    {environment === 'sandbox' && <p className="launch-note">{locale === 'zh' ? '沙盒测试 · 不会真实扣款' : 'Sandbox test · No real charge'}</p>}
    <button className="button dark full" data-stat="checkout_click" onClick={checkout} disabled={busy}>{busy ? (locale === 'zh' ? '正在打开付款页…' : 'Opening checkout…') : (environment === 'production' ? (locale === 'zh' ? '购买永久许可证' : 'Buy a lifetime license') : (locale === 'zh' ? '测试购买流程' : 'Test checkout'))}</button>
    {error && <p role="alert" className="launch-note">{error}</p>}
  </div>;
}
