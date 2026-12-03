import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';

export const dynamicParams = false;
export function generateStaticParams() { return [{ locale: 'en' }, { locale: 'zh' }]; }
export const metadata: Metadata = { title: 'Check your email — Aotia', robots: { index: false, follow: false } };

export default async function PurchaseSuccess({ params }: { params: Promise<{ locale: string }> }) {
  const { locale } = await params;
  if (locale !== 'en' && locale !== 'zh') notFound();
  const zh = locale === 'zh';
  return <main className="wrap" style={{ maxWidth: 720, paddingBlock: 100 }}>
    <p className="eyebrow">Aotia</p>
    <h1 style={{ fontSize: 'clamp(36px, 6vw, 64px)', lineHeight: 1.1 }}>{zh ? '下一步，查看邮箱。' : 'Next, check your inbox.'}</h1>
    <p style={{ fontSize: 20, lineHeight: 1.7, marginBlock: 28 }}>{zh ? '付款确认后，我们会向结账时填写的邮箱发送激活码。部分付款方式需要更多时间确认；返回此页面本身不代表付款成功。' : 'Once payment is confirmed, we’ll email an activation code to the address you entered at checkout. Some payment methods take longer to confirm. Returning to this page alone does not confirm payment.'}</p>
    <ol style={{ fontSize: 18, lineHeight: 2 }}>
      <li>{zh ? '打开 Aotia → 设置 → 授权与试用。' : 'Open Aotia → Settings → License and trial.'}</li>
      <li>{zh ? '复制邮件里的完整激活码。' : 'Copy the complete activation code from your email.'}</li>
      <li>{zh ? '联网激活这台 Mac，之后即可离线使用。' : 'Activate this Mac online, then use Aotia offline.'}</li>
    </ol>
    <p style={{ marginBlock: 28 }}>{zh ? '没收到邮件？请检查垃圾邮件，或联系 ' : 'Missing the email? Check spam, or contact '}<a href="mailto:info@nvapp.ai">info@nvapp.ai</a>.</p>
    <Link href={`/${locale}/`}>{zh ? '返回官网' : 'Back to Aotia'} →</Link>
  </main>;
}
