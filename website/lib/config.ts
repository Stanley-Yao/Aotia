function httpsURL(value: string | undefined): string | undefined {
  if (!value) return undefined;
  const url = new URL(value);
  if (url.protocol !== 'https:' || url.username || url.password) throw new Error('Release URLs must use HTTPS without embedded credentials.');
  return url.toString().replace(/\/$/, '');
}
export const siteURL = httpsURL(process.env.SITE_URL);
export const downloadURL = httpsURL(process.env.DOWNLOAD_URL);
export const checkoutURL = httpsURL(process.env.CHECKOUT_URL);
export const checkoutAPIURL = httpsURL(process.env.CHECKOUT_API_URL);
export const checkoutEnvironment = process.env.CHECKOUT_ENVIRONMENT ?? 'sandbox';
if (!['sandbox', 'production'].includes(checkoutEnvironment)) throw new Error('Invalid CHECKOUT_ENVIRONMENT');
export const contactEmail = process.env.CONTACT_EMAIL;
if (contactEmail && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(contactEmail)) throw new Error('Invalid CONTACT_EMAIL');

export const googleAnalyticsID = process.env.NEXT_PUBLIC_GA_ID || undefined;
if (googleAnalyticsID && !/^G-[A-Z0-9]+$/.test(googleAnalyticsID)) throw new Error('Invalid GA4 Measurement ID');
export const googleSiteVerification = process.env.GOOGLE_SITE_VERIFICATION || undefined;
