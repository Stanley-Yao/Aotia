import type { MetadataRoute } from 'next';
import { siteURL } from '@/lib/config';
export const dynamic = 'force-static';
export default function sitemap(): MetadataRoute.Sitemap {
  if (!siteURL) return [];
  return ['/', '/privacy/', '/help/'].flatMap(path => ['en','zh'].map(locale => ({ url: `${siteURL}/${locale}${path}`, alternates: { languages: { en: `${siteURL}/en${path}`, 'zh-Hans': `${siteURL}/zh${path}`, 'x-default': `${siteURL}/en${path}` } } })));
}
