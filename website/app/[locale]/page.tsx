import type { Metadata } from 'next';
import Image from 'next/image';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import SiteFooter from '@/components/SiteFooter';
import SelectionDemo from '@/components/SelectionDemo';
import { copy, type Locale } from '@/lib/copy';
import { siteURL, downloadURL, checkoutURL, checkoutAPIURL, checkoutEnvironment } from '@/lib/config';
import CheckoutButton from '@/components/CheckoutButton';
import OfferPrice from '@/components/OfferPrice';
import { localizedMetadata } from '@/lib/seo';
export const dynamicParams = false;
export function generateStaticParams() { return [{ locale: 'en' }, { locale: 'zh' }]; }
export async function generateMetadata({ params }: { params: Promise<{ locale: string }> }): Promise<Metadata> {
  const { locale } = await params;
  const zh = locale === 'zh';
  const title = zh ? 'Aotia — Mac 离线翻译与原语言润色' : 'Aotia — Offline Translation & Rephrasing for Mac';
  const description = zh ? '在 Mac App 中选中文字，用快捷键离线翻译，或以原语言校对、润色。支持 Apple Translation 和本地 Hy-MT2、33 种界面语言，免费试用 30 天，无需注册。' : 'Translate selected text in Mac apps and rephrase locally with Aotia. Apple Translation or Hy-MT2, 30 days free, no account. One-time lifetime license.';
  return localizedMetadata(zh ? 'zh' : 'en', '', title, description);
}
const arrow = <span aria-hidden="true">↗</span>;
export default async function Page({ params }: { params: Promise<{ locale: string }> }) {
  const { locale } = await params;
  if (locale !== 'en' && locale !== 'zh') notFound();
  const lang = locale as Locale, t = copy[lang];
  const schema = {
    '@context': 'https://schema.org',
    '@graph': [
      { '@type': 'SoftwareApplication', name: 'Aotia', applicationCategory: 'UtilitiesApplication', operatingSystem: 'macOS 26 or later (Apple Silicon)', inLanguage: locale === 'zh' ? 'zh-Hans' : 'en', description: `${t.intro} ${t.rephraseIntro}`,
        featureList: t.features.map(([label, body]) => `${label} — ${body}`), publisher: { '@id': 'https://nvapp.ai/#organization' },
        ...(siteURL ? { '@id': `${siteURL}/${locale}/#app`, url: `${siteURL}/${locale}/`, image: `${siteURL}/app-icon.png`, screenshot: `${siteURL}/screenshots/slack-aotia-english.png` } : {}), ...(downloadURL ? { downloadUrl: downloadURL } : {}) },
      ...(siteURL ? [{ '@type': 'WebSite', '@id': `${siteURL}/#website`, name: 'Aotia', alternateName: 'Aotia - AI Offline Translator in App', url: `${siteURL}/`, publisher: { '@id': 'https://nvapp.ai/#organization' } }] : []),
      { '@type': 'Organization', '@id': 'https://nvapp.ai/#organization', name: 'nvapp.ai', url: 'https://nvapp.ai' },
    ],
  };
  return <>
    <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(schema).replace(/</g, '\\u003c') }} />
    <a className="skip" href="#main">{t.skip}</a>
    <header className="nav wrap"><Link className="brand" href={`/${locale}`}><Image src="/app-icon.png" alt="" width={36} height={36} /><span>Aotia</span></Link><nav aria-label={locale === 'en' ? 'Main navigation' : '主导航'}><a href="#workflow">{t.nav[0]}</a><a href="#engines">{t.nav[1]}</a><a href="#pricing">{t.nav[2]}</a></nav><Link className="language" href={locale === 'en' ? '/zh' : '/en'} lang={locale === 'en' ? 'zh-Hans' : 'en'}>{locale === 'en' ? '中文' : 'EN'} <span aria-hidden="true">↗</span></Link></header>
    <main id="main">
      <section className="hero wrap"><div className="hero-copy"><h1>{t.title[0]}<br/>{t.title[1]}</h1><p className="intro">{t.intro}</p><ul className="hero-features">{t.features.map(([label,body])=><li key={label}><strong>{label}</strong><span> — {body}</span></li>)}</ul><div className="actions"><a className="button dark" data-stat={downloadURL ? 'download_click' : undefined} href={downloadURL ?? '#pricing'}>{downloadURL ? t.download : t.primary}{arrow}</a><a className="text-link" href="#workflow">{t.secondary}<span aria-hidden="true">↓</span></a></div><ul className="promises">{t.promises.map(s=><li key={s}><span aria-hidden="true">✓</span>{s}</li>)}</ul></div><SelectionDemo locale={lang}/></section>
      <div className="rail"><div className="wrap">{t.rail.map((s,i)=><span key={s}><b aria-hidden="true">{['⌘','⇄','文'][i]}</b>{s}</span>)}</div></div>
      <section id="workflow" className="section wrap"><div className="section-heading"><h2>{t.workflowTitle}</h2><p>{t.workflowIntro}</p></div><div className="steps">{t.steps.map(([n,title,body])=><article key={n}><span className="step-number">{n}</span><h3>{title}</h3><p>{body}</p></article>)}</div><p className="fine-print">{t.compatibility}</p><figure className="workflow-proof"><a href="/screenshots/slack-aotia-english.png" target="_blank" rel="noreferrer" aria-label={locale === 'en' ? 'View the Slack translation screenshot at full size' : '查看 Slack 翻译截图原始尺寸'}><Image src="/screenshots/slack-aotia-english.png" width={1524} height={708} alt={locale === 'en' ? 'Real screenshot excerpt: selected sample text in Slack alongside the app’s source and Chinese translation panes' : '真实截图节选：Slack 中选中的示例文字，与 App 的原文及中文译文并排显示'}/></a><figcaption><div><strong>{locale === 'en' ? 'Selected in Slack. Translated on your Mac.' : '在 Slack 里选中，在 Mac 本机翻译。'}</strong><p>{locale === 'en' ? 'Real screenshot with sample content. Names and channel details are hidden.' : '真实截图，使用示例内容；已隐藏账号、作者和频道信息。'}</p></div><a href="/screenshots/slack-aotia-english.png" target="_blank" rel="noreferrer">{locale === 'en' ? 'View screenshot ↗' : '查看大图 ↗'}</a></figcaption></figure></section>
      <section id="rephrase" className="section wrap"><div className="section-heading"><h2>{t.rephraseTitle}</h2><p>{t.rephraseIntro}</p></div><div className="steps">{t.rephraseStyles.map(([style,body])=><article key={style}><h3>{style}</h3><p>{body}</p></article>)}</div><p className="fine-print">{t.rephraseNote}</p><Link className="text-link" href={`/${locale}/help/`}>{t.rephraseLink}<span aria-hidden="true">↗</span></Link></section>
      <section id="engines" className="engine-section"><div className="wrap"><div className="engine-heading"><h2>{t.enginesTitle}</h2><p>{t.enginesIntro}</p></div><div className="engine-grid">{t.engines.map(([title,label,body,note])=><article className="engine" key={title}><p className="eyebrow">{label}</p><h3>{title}</h3><p>{body}</p><small>{note}</small></article>)}</div><figure className="model-proof"><Image src="/screenshots/model-files.png" width={332} height={194} alt={locale === 'en' ? 'Supplied Finder screenshot showing the local Hy-MT2 GGUF model files' : '用户提供的 Finder 截图，显示本地 Hy-MT2 GGUF 模型文件'}/><figcaption>{locale === 'en' ? 'The models are files on your Mac. This is the actual model folder, shown in Finder.' : '模型是保存在 Mac 上的文件。这是实际模型文件夹在 Finder 中的截图。'}</figcaption></figure></div></section>
      <section className="privacy wrap"><span className="privacy-symbol" aria-hidden="true">⌑</span><h2>{t.privacyTitle}</h2><p>{t.privacyBody}</p></section>
      <section id="pricing" className="pricing-section"><div className="wrap pricing"><div><h2>{t.pricingTitle}</h2><p className="pricing-aside">{locale === 'en' ? 'No account. No subscription. No tricks.' : '无需注册，无需登录，没有套路。'}</p></div><div className="price-card"><div className="price-top"><span className="pill">BETA</span><span>{t.priceCaption}</span></div><p className="price"><span>$</span><OfferPrice/> <small>USD</small></p><p className="launch-note">{t.promotion}</p><ul>{t.pricingPoints.map(s=><li key={s}><span aria-hidden="true">✓</span>{s}</li>)}</ul>{downloadURL ? <a className="button dark full" data-stat="download_click" href={downloadURL}>{t.download}{arrow}</a> : <button className="button full" disabled>{t.coming}<span aria-hidden="true">↗</span></button>}{checkoutAPIURL ? <CheckoutButton apiURL={checkoutAPIURL} locale={locale as Locale} environment={checkoutEnvironment}/> : checkoutURL ? <a className="purchase-link" data-stat="checkout_click" href={checkoutURL}>{t.buy} →</a> : <p className="purchase-link muted">{t.purchaseSoon}</p>}{(!downloadURL || (!checkoutURL && !checkoutAPIURL)) && <p className="launch-note">{t.launchNote}</p>}</div></div></section>
      <section className="faq section wrap"><div><h2>{t.faqTitle}</h2></div><div>{t.faqs.map(([q,a])=><details key={q}><summary>{q}<span aria-hidden="true">+</span></summary><p>{a}</p></details>)}</div></section>
      {process.env.NEXT_PUBLIC_ANONYMOUS_STATS === '1' && <section className="wrap stats-note" aria-label={locale === 'en' ? 'Website statistics' : '网站统计'}><p>{locale === 'en' ? 'Our aggregate counters measure page views and download/purchase clicks without cookies or permanent visitor IDs. Optional Google Analytics uses cookies only with your consent; you can change your choice in Cookie settings. No translation content is collected. Do Not Track and Global Privacy Control are respected. Counts are not unique visitor numbers. Network services process connection metadata; application analytics do not retain IP addresses or raw requests. App usage is not reported.' : '我们的聚合次数统计不使用 Cookie 或永久访客 ID。可选的 Google Analytics 仅在你同意后使用 Cookie，可通过 Cookie 设置更改选择。不收集翻译内容，尊重 Do Not Track 与 Global Privacy Control。次数不代表独立访客人数。网络服务会处理连接信息，应用统计不保留 IP 或原始请求。App 使用情况不上传。'}</p></section>}
    </main><SiteFooter locale={lang}/>
  </>;
}
