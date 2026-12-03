type AnalyticsWindow = Window & { dataLayer?: unknown[]; gtag?: (...args: unknown[]) => void } & Partial<Record<`ga-disable-${string}`, boolean>>;
export const consentKey = 'aotia-analytics-consent-v1';
export function trackingBlocked() {
  return navigator.doNotTrack === '1' || !!(navigator as Navigator & { globalPrivacyControl?: boolean }).globalPrivacyControl;
}
export function readConsent() {
  try { return localStorage.getItem(consentKey); } catch { return null; }
}
export function saveConsent(accepted: boolean) {
  try { localStorage.setItem(consentKey, accepted ? 'accepted' : 'rejected'); } catch { /* Choice still applies to this page. */ }
}
export function startGoogleAnalytics(id: string) {
  if (trackingBlocked() || !/^G-[A-Z0-9]+$/.test(id)) return;
  const browser = window as unknown as AnalyticsWindow;
  if (browser.gtag) return;
  browser.dataLayer = [];
  browser.gtag = function () { browser.dataLayer!.push(arguments); };
  browser.gtag('consent', 'default', { analytics_storage: 'granted', ad_storage: 'denied', ad_user_data: 'denied', ad_personalization: 'denied' });
  browser.gtag('js', new Date());
  browser.gtag('config', id, { send_page_view: false, allow_google_signals: false, allow_ad_personalization_signals: false, cookie_expires: 60 * 60 * 24 * 30, page_location: `${window.location.origin}/`, page_title: 'Aotia', page_referrer: safeReferrer() });
  const script = document.createElement('script');
  script.async = true;
  script.src = `https://www.googletagmanager.com/gtag/js?id=${id}`;
  document.head.appendChild(script);
}
function safeReferrer() {
  try { return document.referrer ? new URL(document.referrer).origin : ''; } catch { return ''; }
}
export function sendGoogleEvent(id: string, event: string, pathname: string, locale: 'en' | 'zh') {
  if (trackingBlocked() || !['page_view', 'download_click', 'checkout_click'].includes(event)) return;
  if (!/^\/(en|zh)\/(privacy\/|purchase-success\/)?$/.test(pathname)) return;
  const browser = window as unknown as AnalyticsWindow;
  if (browser[`ga-disable-${id}`]) return;
  // Explicit values prevent activation codes, checkout queries and document titles leaking into GA.
  browser.gtag?.('event', event, { send_to: id, page_location: `${window.location.origin}${pathname}`, page_referrer: safeReferrer(), page_title: pathname.includes('/privacy/') ? 'Privacy policy' : pathname.includes('/purchase-success/') ? 'Purchase return' : 'Aotia', language: locale });
}
export function stopGoogleAnalytics(id: string) {
  const browser = window as unknown as AnalyticsWindow;
  browser[`ga-disable-${id}`] = true;
  // Reload unloads the Google runtime and queued events. Clear GA cookies first, including domain cookies.
  const names = document.cookie.split(';').map(cookie => cookie.trim().split('=')[0]).filter(name => /^_ga(?:_|$)/.test(name));
  const parts = window.location.hostname.split('.');
  for (const name of names) {
    document.cookie = `${name}=; Max-Age=0; path=/`;
    for (let i = 0; i < parts.length - 1; i++) document.cookie = `${name}=; Max-Age=0; path=/; domain=${parts.slice(i).join('.')}`;
  }
  window.location.reload();
}
