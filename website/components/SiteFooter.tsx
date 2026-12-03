import Image from 'next/image';
import Link from 'next/link';
import type { Locale } from '@/lib/copy';
import { contactEmail } from '@/lib/config';

export default function SiteFooter({ locale }: { locale: Locale }) {
  return <footer className="wrap">
    <div className="footer-brand"><Image src="/app-icon.png" alt="" width={28} height={28}/><span>Aotia</span></div>
    <p>Created by <a href="https://nvapp.ai">nvapp.ai</a></p>
    <div className="footer-links"><Link href={`/${locale}/help/`}>{locale === 'en' ? 'Help & support' : '帮助与支持'}</Link><Link href={`/${locale}/privacy/`}>{locale === 'en' ? 'Privacy policy' : '隐私政策'}</Link>{contactEmail && <a href={`mailto:${contactEmail}`}>{contactEmail}</a>}<span>© {new Date().getFullYear()}</span></div>
  </footer>;
}
