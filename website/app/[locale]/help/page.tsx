import type { Metadata } from 'next';
import Image from 'next/image';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import SiteFooter from '@/components/SiteFooter';
import { localizedMetadata } from '@/lib/seo';
import { type Locale } from '@/lib/copy';

export const dynamicParams = false;
export function generateStaticParams() { return [{ locale: 'en' }, { locale: 'zh' }]; }
export async function generateMetadata({ params }: { params: Promise<{ locale: string }> }): Promise<Metadata> {
  const { locale } = await params;
  return localizedMetadata(locale === 'zh' ? 'zh' : 'en', 'help/',
    locale === 'zh' ? 'Aotia 使用帮助 — Mac 选区翻译、润色与授权' : 'Aotia Help — Mac Translation, Rephrasing & Licenses',
    locale === 'zh' ? '了解 Aotia 的快捷键、辅助功能权限、离线模型、原语言润色、30 天试用、激活与换机，以及自动更新。' : 'Set up Aotia shortcuts and offline models, rephrase in your original language, activate or restore a license, and troubleshoot Mac app updates.');
}

const help = {
  en: {
    title: 'Help & support', back: 'Back to the website',
    intro: 'Help with Aotia for Mac: translate selected text, rephrase in the original language, and manage your one-time license. The public beta includes a 30-day free trial without an account.',
    sections: [
      ['Translate selected text', 'Select text in the original app, then click the menu-bar translation icon. To use Control + Option + T or Control + Option + Space, first enable that shortcut in Settings. In System Settings → Privacy & Security → Accessibility, allow Aotia. If macOS asks, quit and reopen the app after changing permission.'],
      ['When selection capture does not work', 'Selection support varies by app. Keep the source app and its selection active when using the shortcut. Check Accessibility permission and try another text field. Some apps require the automatic copy fallback, which updates your clipboard; the app shows which capture method was used. If needed, paste text into the translation window yourself.'],
      ['Set up an offline engine', 'Choose Apple Translation or Hy-MT2 in Settings. Apple Translation may ask to download language resources for the selected languages. The installer includes the compact Hy-MT2 model (about 440 MiB). The optional Q4 model (about 1.13 GB) can be downloaded in Settings. Check that the local runtime starts successfully. Download size is not running memory. Initial downloads need a connection; translations run on your Mac after setup. Importing a GGUF file alone does not guarantee compatibility.'],
      ['Rephrase in the original language', 'Select text in the original app and open Aotia. Choose Proofreading, Casual, or Formal, then click Rephrase (Beta). A supported local Hy-MT2 model is required; Apple Translation does not provide this rephrasing feature. Review the result for meaning and tone.'],
      ['Resize, minimize, or pin the translation window', 'Drag the selection window’s edges to resize it, or use the yellow title-bar button to minimize it. Reopen it using your shortcut or the translation command. The window remembers its size. In Settings → Appearance, Keep translation window on top is optional and off by default.'],
      ['30-day trial', 'The beta includes a 30-day free trial without registration or login. After it expires, activate a license to continue translating. Trial and license information is stored in macOS Keychain. There is no subscription or automatic renewal. Download the beta from our homepage. Use the purchase button on the website or in Aotia Settings to buy a one-time license.'],
      ['Activate a license manually', 'When you receive an activation code, open Settings → License, paste the complete code and activate while connected to the internet. The signed license is tied to this Mac and can then be verified locally for offline use. Keep your purchase email for support.'],
      ['Recover a license or move to another Mac', 'In Settings → License and trial, choose Restore purchase / Move to another Mac. Enter your purchase email, verify the 6-digit code, then select a purchase. Transferring from another Mac requires explicit confirmation and a 24-hour interval between transfers. Recovery and transfers require internet access. An ordinary reinstall on the same Mac can retain the license already saved in Keychain. Never send that code to another person. A transfer updates the server’s device binding, but cannot remotely disable a signed license already stored on an offline Mac. Stop using the old copy when transferring. Contact support if you cannot access your purchase email.'],
      ['Anonymous crash reports (optional)', 'In Settings, you can enable Anonymous crash reports to help diagnose crashes. It is off by default. Reports contain only version/chip information, numeric crash details and app code positions. They exclude your text, clipboard, email, license and device identifiers. Turning it off clears pending reports. Network connections still expose IP metadata to AWS; report/access logs do not store it. Read the privacy policy for retention and limits.'],
      ['Updates and troubleshooting', 'Move Aotia.app into your Applications folder, quit any copy running from Downloads or a temporary folder, then reopen it from Applications. Use Settings → Version and updates → Check for Updates. Compatible releases use incremental downloads and reuse unchanged models; if an incremental update cannot be applied, a full download is available. Update checks and downloads need internet access. For support, include your app version, macOS version, selected engine, and the error message or steps that reproduce the problem. Do not include activation codes, verification codes, or private translation content.'],
    ],
    contact: 'Contact support', privacy: 'Read our privacy policy',
  },
  zh: {
    title: '帮助与支持', back: '返回官网',
    intro: 'Aotia Mac 版使用指南：选区翻译、原语言润色、离线模型与一次性授权。公开 Beta 提供 30 天免费试用，无需注册。',
    sections: [
      ['翻译选中文字', '在原 App 中选中文字，然后点击菜单栏翻译图标。如需使用 Control + Option + T 或 Control + Option + Space，请先在设置中开启对应快捷键。在“系统设置 → 隐私与安全性 → 辅助功能”中允许 Aotia。更改权限后，如 macOS 提示，请退出并重新打开 App。'],
      ['无法读取选区时', '选区支持因 App 而异。使用快捷键时，让原 App 和选区保持有效。检查辅助功能权限，并尝试其他文本框。部分 App 需要自动复制作为后备方式，这会更新剪贴板；App 会显示使用的读取方式。必要时，也可以自己把文字粘贴到翻译窗口。'],
      ['设置离线引擎', '在设置中选择 Apple Translation 或 Hy-MT2。Apple Translation 首次使用所选语言时可能要求下载语言资源。安装包已包含约 440 MiB 的轻量 Hy-MT2 模型；可在设置中另外下载约 1.13 GB 的 Q4 模型。请确认本地运行时成功启动。下载大小不等于运行内存。首次下载需要联网，完成设置后在你的 Mac 上翻译。仅导入 GGUF 文件并不保证兼容。'],
      ['原语言润色', '在原 App 中选中文字并打开 Aotia，选择校对、随意或正式语调，然后点击“润色（Beta）”。此功能需要兼容的本地 Hy-MT2 模型；Apple Translation 不提供这项润色功能。请检查结果的含义和语气。'],
      ['调整窗口、最小化与置顶', '拖动选区窗口边缘调整大小，点击标题栏黄色按钮最小化。可通过快捷键或翻译命令重新打开，窗口会记住尺寸。“设置 → 外观 → 翻译窗口保持置顶”为可选功能，默认关闭。'],
      ['30 天免费试用', 'Beta 提供 30 天免费试用，无需注册或登录。试用到期后，需要激活许可证才能继续翻译。试用和授权信息保存在 macOS 钥匙串中。没有订阅，也不会自动续费。可从官网首页下载 Beta；可通过官网或 Aotia 设置中的购买按钮，一次性购买许可证。'],
      ['手动激活许可证', '收到激活码后，打开“设置 → 授权”，粘贴完整激活码，并在联网时激活。签名授权绑定当前 Mac，之后可在本机验证以支持离线使用。请保留购买邮箱以便获得支持。'],
      ['恢复授权或更换 Mac', '在“设置 → 授权与试用”中选择“恢复购买 / 更换 Mac”，输入购买邮箱，验证 6 位验证码后选择购买记录。换机需要明确确认，同一授权两次换机至少间隔 24 小时。恢复授权和换机需要联网。同一台 Mac 上正常重装 App 时，钥匙串中保存的授权可以保留。不要把验证码发送给其他人。换机会更新服务器上的设备绑定，但无法远程停用已保存在离线 Mac 上的签名授权。换机后请停止使用旧设备上的副本。如果无法访问购买邮箱，请联系支持。'],
      ['匿名崩溃报告（可选）', '设置中的“匿名崩溃报告”默认关闭，你可以主动开启，帮助定位崩溃。报告只包含版本、芯片、数字崩溃信息和 App 代码位置，不包含原文、译文、剪贴板、邮箱、授权信息或设备标识。关闭后会清空待发报告。AWS 建立网络连接时仍会处理 IP 等元数据，但报告和访问日志不保存它。保留期限和限制请查看隐私政策。'],
      ['更新与故障排查', '将 Aotia.app 移入“应用程序”文件夹，退出从下载或临时目录运行的副本，再从“应用程序”重新打开。通过“设置 → 版本与更新 → 检查更新”升级。兼容版本使用增量下载并复用未变化的模型；增量无法应用时，可使用完整安装包。检查和下载更新需要联网。联系支持时，请提供 App 版本、macOS 版本、所选引擎、报错信息或重现步骤。请勿提供激活码、验证码或私密翻译内容。'],
    ],
    contact: '联系支持', privacy: '阅读隐私政策',
  },
} as const;

export default async function HelpPage({ params }: { params: Promise<{ locale: string }> }) {
  const { locale } = await params;
  if (locale !== 'en' && locale !== 'zh') notFound();
  const lang = locale as Locale, t = help[lang];
  return <>
    <header className="nav wrap"><Link className="brand" href={`/${locale}/`}><Image src="/app-icon.png" width={36} height={36} alt=""/><span>Aotia</span></Link><Link className="language" href={locale === 'en' ? '/zh/help/' : '/en/help/'} lang={locale === 'en' ? 'zh-Hans' : 'en'}>{locale === 'en' ? '中文' : 'EN'}</Link></header>
    <main className="policy-page wrap"><Link className="text-link" href={`/${locale}/`}>{t.back} <span aria-hidden="true">↗</span></Link><h1>{t.title}</h1><p className="policy-intro">{t.intro}</p>{t.sections.map(([title, body]) => <section key={title}><h2>{title}</h2><p>{body}</p></section>)}<section><h2>{t.contact}</h2><a className="policy-email" href="mailto:info@nvapp.ai">info@nvapp.ai</a><p><Link href={`/${locale}/privacy/`}>{t.privacy}</Link></p></section></main>
    <SiteFooter locale={lang}/>
  </>;
}
