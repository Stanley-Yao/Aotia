'use client';

import { useEffect, useRef, useState } from 'react';
import { usePathname } from 'next/navigation';
import type { Locale } from '@/lib/copy';
import { consentKey, readConsent, saveConsent, trackingBlocked, startGoogleAnalytics, sendGoogleEvent, stopGoogleAnalytics } from '@/lib/google-analytics';

export default function GoogleAnalytics({ id, locale }: { id: string; locale: Locale }) {
  const pathname = usePathname();
  const [choice, setChoice] = useState<string | null>('pending');
  const [open, setOpen] = useState(false);
  const lastPage = useRef('');
  useEffect(() => {
    if (trackingBlocked()) { setChoice('blocked'); return; }
    const saved = readConsent();
    setChoice(saved); setOpen(saved !== 'accepted' && saved !== 'rejected');
  }, []);
  useEffect(() => {
    if (choice !== 'accepted') return;
    startGoogleAnalytics(id);
    const path = `${pathname.replace(/\/$/, '')}/`;
    if (lastPage.current !== path) { sendGoogleEvent(id, 'page_view', path, locale); lastPage.current = path; }
    const click = (event: MouseEvent) => {
      const element = event.target instanceof Element ? event.target.closest('[data-stat]') : null;
      const name = element?.getAttribute('data-stat');
      if (name) sendGoogleEvent(id, name, path, locale);
    };
    document.addEventListener('click', click);
    return () => document.removeEventListener('click', click);
  }, [choice, id, pathname, locale]);
  useEffect(() => {
    const syncConsent = (event: StorageEvent) => {
      if (event.key !== consentKey && event.key !== null) return;
      if (choice === 'accepted' && event.newValue !== 'accepted') stopGoogleAnalytics(id);
      else if (!trackingBlocked()) { setChoice(readConsent()); setOpen(readConsent() === null); }
    };
    window.addEventListener('storage', syncConsent);
    return () => window.removeEventListener('storage', syncConsent);
  }, [choice, id]);
  function choose(accepted: boolean) {
    saveConsent(accepted); setChoice(accepted ? 'accepted' : 'rejected'); setOpen(false);
    if (!accepted && choice === 'accepted') stopGoogleAnalytics(id);
  }
  if (choice === 'pending' || choice === 'blocked') return null;
  const english = locale === 'en';
  return <>
    <button className="analytics-preferences" onClick={() => setOpen(true)}>{english ? 'Cookie settings' : 'Cookie 设置'}</button>
    {open && <section className="analytics-consent" aria-label={english ? 'Analytics preferences' : '统计偏好'}>
      <strong>{english ? 'Help us improve Aotia?' : '帮助我们改进 Aotia？'}</strong>
      <p>{english ? 'With your permission, Google Analytics uses cookies to measure website visits and download or purchase clicks. Your translations stay on your Mac.' : '经你同意，Google Analytics 使用 Cookie 统计官网访问、下载和购买入口点击。翻译内容留在你的 Mac 上。'} <a href={`/${locale}/privacy/`}>{english ? 'Privacy policy' : '隐私政策'}</a></p>
      <div><button onClick={() => choose(false)}>{english ? 'Reject analytics' : '拒绝统计'}</button><button onClick={() => choose(true)}>{english ? 'Allow analytics' : '允许统计'}</button></div>
    </section>}
  </>;
}
