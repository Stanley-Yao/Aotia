import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { siteURL, googleAnalyticsID, googleSiteVerification } from '@/lib/config';
import '../globals.css';
import GoogleAnalytics from '@/components/GoogleAnalytics';
import WebsiteAnalytics from '@/components/WebsiteAnalytics';
export const metadata: Metadata = {
  ...(siteURL ? { metadataBase: new URL(siteURL) } : {}),
  ...(googleSiteVerification ? { verification: { google: googleSiteVerification } } : {}),
  icons: { icon: '/app-icon.png', apple: '/app-icon.png' },
};
export default async function RootLayout({ children, params }: { children: React.ReactNode; params: Promise<{ locale: string }> }) {
  const { locale } = await params;
  if (locale !== 'en' && locale !== 'zh') notFound();
  return <html lang={locale === 'zh' ? 'zh-Hans' : 'en'}><body>{children}{process.env.NEXT_PUBLIC_ANONYMOUS_STATS === '1' && <WebsiteAnalytics locale={locale as 'en' | 'zh'}/>}{googleAnalyticsID && <GoogleAnalytics id={googleAnalyticsID} locale={locale as 'en' | 'zh'}/>}</body></html>;
}
