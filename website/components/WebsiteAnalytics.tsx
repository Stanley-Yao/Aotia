'use client';

import { useEffect } from 'react';
import type { Locale } from '@/lib/copy';

export default function WebsiteAnalytics({ locale }: { locale: Locale }) {
  useEffect(() => {
    if (navigator.doNotTrack === '1' || (navigator as Navigator & { globalPrivacyControl?: boolean }).globalPrivacyControl) return;
    const send = (event: string) => {
      // No location, query, referrer, cookie, identifier, or visitor text is sent.
      void fetch('/_events', {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ event, locale }), credentials: 'omit',
        referrerPolicy: 'no-referrer', cache: 'no-store', keepalive: true,
      }).catch(() => {});
    };
    send('page_view');
    const click = (event: MouseEvent) => {
      const element = event.target instanceof Element ? event.target.closest('[data-stat]') : null;
      const name = element?.getAttribute('data-stat');
      if (name === 'download_click' || name === 'checkout_click') send(name);
    };
    document.addEventListener('click', click);
    return () => document.removeEventListener('click', click);
  }, [locale]);
  return null;
}
