'use client';

import Image from 'next/image';
import { useAnimate } from 'motion/react';
import { useEffect, useRef, useState } from 'react';
import type { Locale } from '@/lib/copy';

const labels = {
  en: { title: 'From selected text to a translation.', stages: ['Select text', 'Press the shortcut', 'Read the translation'], pause: 'Pause demo', play: 'Play demo', replay: 'Replay demo', source: 'A document you’re reading', heading: 'Before you travel', paragraph: 'A small detail can make a big difference.', note: 'There’s no need to leave the document to understand it.', result: 'Translation example', screenshot: 'Actual language controls · supplied app screenshot', caption: 'Animated workflow illustration with real app screenshots. Not a recording or a live translator.', capture: 'Actual app screenshot · sample text · cropped for clarity', shortcut: 'Without leaving your document', sample: 'Sample document', motion: 'Animation disabled by your reduced-motion preference.', translating: 'Translating on your Mac…', local: 'Local translation', menu: ['Document', 'File', 'Edit', 'View'], translate: 'Translate' },
  zh: { title: '从选中原文，到读懂译文。', stages: ['选中文字', '按下快捷键', '查看译文'], pause: '暂停演示', play: '播放演示', replay: '重播演示', source: '你正在阅读的文档', heading: '出发前的提醒', paragraph: '一个小细节，也能影响整个行程。', note: '不必离开当前文档，就能理解这句话。', result: '译文示例', screenshot: '真实语言控件 · 用户提供的 App 截图', caption: '流程动画结合真实 App 截图；不是录屏，也不是在线翻译器。', capture: '真实 App 截图 · 示例文字 · 已裁剪空白区域', shortcut: '无需离开当前文档', sample: '示例文档', motion: '已按系统的减少动态效果偏好关闭动画。', translating: '正在 Mac 本机翻译…', local: '本机翻译', menu: ['文档', '文件', '编辑', '显示'], translate: '翻译' },
} as const;

const duration = 8.2;
const stageTimes = [2.5, 3.35, duration] as const;

export default function SelectionDemo({ locale }: { locale: Locale }) {
  const t = labels[locale];
  const [scope, animate] = useAnimate<HTMLElement>();
  const timeline = useRef<ReturnType<typeof animate> | null>(null);
  const position = useRef(duration);
  const hasPlayed = useRef(false);
  const [step, setStep] = useState(2);
  const [playing, setPlaying] = useState(false);
  const [visible, setVisible] = useState(false);
  const [foreground, setForeground] = useState(true);
  const [reducedMotion, setReducedMotion] = useState(false);
  const [width, setWidth] = useState(0);

  useEffect(() => {
    const element = scope.current;
    if (!element) return;
    const preference = window.matchMedia('(prefers-reduced-motion: reduce)');
    const applyPreference = () => {
      setReducedMotion(preference.matches);
      if (preference.matches) {
        timeline.current?.pause();
        if (timeline.current) timeline.current.time = duration;
        setStep(2);
        setPlaying(false);
        position.current = duration;
      }
    };
    applyPreference();
    preference.addEventListener('change', applyPreference);
    const observer = new IntersectionObserver(([entry]) => setVisible(entry.isIntersecting), { threshold: 0.15 });
    observer.observe(element);
    const resize = new ResizeObserver(([entry]) => setWidth(Math.round(entry.contentRect.width)));
    resize.observe(element);
    const applyVisibility = () => setForeground(document.visibilityState === 'visible');
    applyVisibility();
    document.addEventListener('visibilitychange', applyVisibility);
    return () => {
      observer.disconnect();
      resize.disconnect();
      preference.removeEventListener('change', applyPreference);
      document.removeEventListener('visibilitychange', applyVisibility);
    };
  }, [scope]);

  useEffect(() => {
    if (!visible || reducedMotion || !width) return;
    const scene = scope.current.querySelector('.demo-scene')!;
    const bounds = scene.getBoundingClientRect();
    const lines = scope.current.querySelectorAll('.demo-line');
    const point = (index: number, end = false) => {
      const rect = lines[index].getBoundingClientRect();
      return { x: (end ? rect.right : rect.left) - bounds.left, y: rect.top - bounds.top + rect.height * 0.65 };
    };
    const start = point(0), middle = point(0, true), next = point(1), end = point(1, true);
    const showCapture = width > 700;
    const controls = animate([
      ['.demo-cursor', { x: [start.x - 30, start.x], y: [start.y + 50, start.y], opacity: [0, 1] }, { at: 0.25, duration: 0.65 }],
      ['.demo-cursor', { x: [start.x, middle.x], y: [start.y, middle.y] }, { at: 1.0, duration: 0.7, ease: 'linear' }],
      ['.demo-highlight-first', { clipPath: ['inset(0 100% 0 0)', 'inset(0 0% 0 0)'] }, { at: 1.0, duration: 0.7, ease: 'linear' }],
      ['.demo-cursor', { x: [middle.x, next.x], y: [middle.y, next.y] }, { at: 1.75, duration: 0.18 }],
      ['.demo-cursor', { x: [next.x, end.x], y: [next.y, end.y] }, { at: 1.93, duration: 0.5, ease: 'linear' }],
      ['.demo-highlight-second', { clipPath: ['inset(0 100% 0 0)', 'inset(0 0% 0 0)'] }, { at: 1.93, duration: 0.5, ease: 'linear' }],
      ['.demo-shortcut', { opacity: [0, 1], y: [10, 0] }, { at: 2.7, duration: 0.3 }],
      ['.demo-shortcut kbd', { y: [0, 3, 0], backgroundColor: ['#ffffff', '#cfe0d0', '#ffffff'] }, { at: 3.05, duration: 0.4 }],
      ['.demo-menu-translator', { backgroundColor: ['#ffffff00', '#d6e1d7', '#ffffff00'] }, { at: 3.05, duration: 0.7 }],
      ['.demo-cursor', { opacity: [1, 0] }, { at: 3.1, duration: 0.25 }],
      ['.demo-result', { opacity: [0, 1], y: [24, 0], scale: [0.96, 1] }, { at: 3.6, duration: 0.55, ease: [0.22, 1, 0.36, 1] }],
      ['.demo-loading', { opacity: [0, 1, 1, 0] }, { at: 3.6, duration: 1.4, times: [0, 0.2, 0.8, 1] }],
      ['.demo-loading span', { y: [0, -4, 0, -4, 0] }, { at: 3.8, duration: 0.95 }],
      ['.demo-translation-first', { opacity: [0, 1], clipPath: ['inset(0 0 100% 0)', 'inset(0 0 0% 0)'], y: [8, 0] }, { at: 4.9, duration: 0.5 }],
      ['.demo-translation-second', { opacity: [0, 1], clipPath: ['inset(0 0 100% 0)', 'inset(0 0 0% 0)'], y: [8, 0] }, { at: 5.2, duration: 0.5 }],
      ['.demo-result-footer', { opacity: [0, 1] }, { at: 5.6, duration: 0.4 }],
      ['.demo-result', { opacity: [1, showCapture ? 0 : 1] }, { at: 5.9, duration: 0.25 }],
      ['.demo-real-result', { opacity: [0, showCapture ? 1 : 0], y: [16, 0], scale: [0.98, 1] }, { at: 6.0, duration: 0.5, ease: [0.22, 1, 0.36, 1] }],
      ['.demo-document', { opacity: [1, showCapture ? 0.2 : 1] }, { at: 6.0, duration: 0.4 }],
      ['.demo-shortcut', { opacity: [1, showCapture ? 0 : 1] }, { at: 6.0, duration: 0.25 }],
      ['.demo-progress-fill', { scaleX: [0, 1] }, { at: 0, duration, ease: 'linear' }],
    ]);
    timeline.current = controls;
    if (!hasPlayed.current) {
      hasPlayed.current = true;
      position.current = 0;
      setStep(0);
      setPlaying(true);
    }
    controls.time = position.current;
    controls.pause();
    return () => {
      position.current = controls.time;
      controls.stop();
      timeline.current = null;
    };
  }, [animate, scope, visible, width, reducedMotion, locale]);

  useEffect(() => {
    const controls = timeline.current;
    if (!controls) return;
    if (!playing || !visible || !foreground || reducedMotion) {
      controls.pause();
      return;
    }
    controls.play();
    const timer = window.setInterval(() => {
      const time = controls.time;
      position.current = time;
      setStep(time < 2.7 ? 0 : time < 4.9 ? 1 : 2);
      if (time >= duration - 0.05) {
        setPlaying(false);
        setStep(2);
      }
    }, 120);
    return () => {
      window.clearInterval(timer);
      controls.pause();
    };
  }, [playing, visible, foreground, reducedMotion, width]);

  function seek(index: number) {
    if (reducedMotion || !timeline.current) return;
    timeline.current.pause();
    position.current = stageTimes[index];
    timeline.current.time = position.current;
    setStep(index);
    setPlaying(false);
  }

  function togglePlayback() {
    if (reducedMotion || !timeline.current) return;
    if (!playing && position.current >= duration - 0.05) {
      position.current = 0;
      timeline.current.time = 0;
      setStep(0);
    }
    setPlaying(!playing);
  }

  return <section ref={scope} className="selection-demo" data-reduced={reducedMotion} aria-label={t.title}>
    <div className="demo-controls">
      <div className="demo-stages" aria-label={t.title}>{t.stages.map((name, index) => <button key={name} disabled={reducedMotion} aria-pressed={step === index} onClick={() => seek(index)}><span>{index + 1}</span>{name}</button>)}</div>
      <button className="demo-play" disabled={reducedMotion} onClick={togglePlayback}>{playing ? t.pause : position.current >= duration - 0.05 ? t.replay : t.play}<span aria-hidden="true">{playing ? 'Ⅱ' : '↻'}</span></button>
    </div>
    <div className="demo-scene" data-step={step}>
      <div className="demo-menubar" aria-hidden="true"><div><span className="demo-menu-symbol">⌘</span>{t.menu.map((label, index) => index === 0 ? <strong key={label}>{label}</strong> : <span key={label}>{label}</span>)}</div><div className="demo-menu-translator"><Image src="/app-icon.png" width={20} height={20} alt=""/><span>{t.translate}</span></div></div>
      <article className="demo-document">
        <div className="document-bar"><div className="demo-window-buttons" aria-hidden="true"><i/><i/><i/></div><span>{t.source}</span><span>{t.sample}</span></div>
        <div className="document-content"><h3>{t.heading}</h3><p>{t.paragraph}</p><p className="selected-sentence" lang="en"><span className="demo-line"><span className="demo-highlight demo-highlight-first" aria-hidden="true"/><span>Please keep your train ticket.</span></span><span className="demo-line"><span className="demo-highlight demo-highlight-second" aria-hidden="true"/><span>Do not cancel the reservation.</span></span></p><p>{t.note}</p></div>
      </article>
      <div className="demo-cursor" aria-hidden="true"><svg width="30" height="36" viewBox="0 0 30 36"><path d="M4 2L24 21L15 22L11 32L7 30L11 20L4 23Z" fill="#202320" stroke="white" strokeWidth="2" strokeLinejoin="round"/></svg></div>
      <div className="demo-shortcut" aria-hidden="true"><div><kbd>⌃</kbd><kbd>⌥</kbd><kbd>T</kbd></div><div><strong>Control + Option + T</strong><span>{t.shortcut}</span></div></div>
      <aside className="demo-result" aria-hidden={step !== 2}>
        <div className="demo-result-title"><Image src="/app-icon.png" width={36} height={36} alt=""/><strong>AI Offline Translator</strong><span aria-hidden="true">↗</span></div>
        <Image className="real-ui" src="/screenshots/language-controls.png" width={372} height={61} alt={locale === 'en' ? 'Actual app source and target language controls: English to Simplified Chinese' : 'App 原文和译文语言控件：英语到简体中文'} />
        <p className="screenshot-label">{t.screenshot}</p><p className="result-label">{t.result}</p>
        <div className="demo-translation-area"><div className="demo-loading" aria-hidden="true"><span/><span/><span/><p>{t.translating}</p></div><p className="demo-translation" lang="zh-Hans"><span className="demo-translation-first">请保留您的火车票。</span><span className="demo-translation-second">不要取消预订。</span></p></div>
        <div className="demo-result-footer"><span aria-hidden="true">●</span>{t.local}</div>
      </aside>
      <figure className="demo-real-result" aria-hidden={step !== 2}>
        <Image src={`/screenshots/translation-demo-${locale}.png`} width={900} height={418} alt={locale === 'en' ? 'Actual app showing English source text on the left and its Simplified Chinese translation on the right' : '真实 App：左侧是英文原文，右侧是简体中文译文'}/>
        <figcaption>{t.capture}</figcaption>
      </figure>
      <div className="demo-progress-track" aria-hidden="true"><span className="demo-progress-fill"/></div>
    </div>
    <p className="demo-caption">{t.caption}{reducedMotion && <> {t.motion}</>}</p>
  </section>;
}
