import type { MetadataRoute } from 'next';
import { siteURL } from '@/lib/config';
export const dynamic = 'force-static';
export default function robots(): MetadataRoute.Robots {
  return { rules: { userAgent: '*', ...(siteURL ? { allow: '/' } : { disallow: '/' }) }, ...(siteURL ? { sitemap: `${siteURL}/sitemap.xml` } : {}) };
}
