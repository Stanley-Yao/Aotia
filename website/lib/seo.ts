import type { Metadata } from 'next';
import type { Locale } from '@/lib/copy';
import { siteURL } from '@/lib/config';

export function localizedMetadata(locale: Locale, path: string, title: string, description: string): Metadata {
  const canonical = `/${locale}/${path}`;
  const image = siteURL ? { url: `${siteURL}/aotia-social.png`, width: 1200, height: 630, alt: 'Aotia — offline translation and rephrasing for Mac' } : undefined;
  return {
    title, description,
    robots: { index: !!siteURL, follow: !!siteURL },
    ...(siteURL ? { alternates: { canonical, languages: { en: `/en/${path}`, 'zh-Hans': `/zh/${path}`, 'x-default': `/en/${path}` } } } : {}),
    openGraph: {
      title, description, siteName: 'Aotia', type: 'website',
      locale: locale === 'zh' ? 'zh_CN' : 'en_US', alternateLocale: [locale === 'zh' ? 'en_US' : 'zh_CN'],
      ...(siteURL ? { url: canonical } : {}), ...(image ? { images: [image] } : {}),
    },
    twitter: { card: 'summary_large_image', title, description, ...(image ? { images: [image] } : {}) },
  };
}
