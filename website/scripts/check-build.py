from pathlib import Path
from html.parser import HTMLParser
import json
import os
import xml.etree.ElementTree as ET

site_url=os.environ.get("SITE_URL", "").rstrip("/")

class Page(HTMLParser):
    def __init__(self):super().__init__();self.ids=set();self.links=[];self.h1=0;self.meta={};self.scripts=[];self.in_ld=False;self.canonical=None;self.languages={}
    def handle_starttag(self,tag,attrs):
        a=dict(attrs)
        if a.get('id'):self.ids.add(a['id'])
        if tag=='link' and a.get('rel')=='canonical':self.canonical=a.get('href')
        if tag=='link' and a.get('hreflang'):self.languages[a['hreflang']]=a.get('href')
        if tag=='a':self.links.append(a.get('href',''))
        if tag=='h1':self.h1+=1
        if tag=='meta':self.meta[a.get('name',a.get('property',''))]=a.get('content','')
        if tag=='script' and a.get('type')=='application/ld+json':self.in_ld=True
    def handle_data(self,data):
        if self.in_ld:self.scripts.append(data)
    def handle_endtag(self,tag):
        if tag=='script':self.in_ld=False
root=Path(__file__).resolve().parent.parent
for lang in ['en','zh']:
    html=(root/'.next/server/app'/f'{lang}.html').read_text();p=Page();p.feed(html)
    assert p.h1==1,'Each locale must have exactly one main product heading'
    assert all(link[1:] in p.ids for link in p.links if link.startswith('#')),'All workflow/pricing links must scroll to real sections'
    assert all(link and link!='#' for link in p.links),'No dead placeholder links'
    assert p.meta.get('description') and p.meta.get('og:title') and p.meta.get('twitter:card')=='summary_large_image'
    if site_url:
        assert 'noindex' not in p.meta['robots'] and p.canonical==f'{site_url}/{lang}/','Release must be indexable at its real canonical URL'
    else:
        assert 'noindex' in p.meta['robots'],'Unconfigured preview must not be indexed as production'
    assert '4.99' in html and ('30 days free' in html if lang=='en' else '免费试用 30 天' in html),'Pricing and trial must match approved terms'
    assert '$9.99' in html and ('December 7, 2026' in html and 'December 8' in html and 'lifetime updates and maintenance' in html if lang=='en' else '2026 年 12 月 7 日' in html and '12 月 8 日' in html and '终身更新与维护' in html),'Promotion must disclose its deadline, future price and lifetime maintenance in both languages'
    assert any(link.rstrip('/') == ('/zh' if lang=='en' else '/en') for link in p.links),'Language link must point to the other page'
    ld=json.loads(p.scripts[0]);nodes=ld.get('@graph',[ld])
    app=next(node for node in nodes if node.get('@type')=='SoftwareApplication')
    assert app['name']=='Aotia' and 'aggregateRating' not in app and 'offers' not in app,'Search identity must match Aotia; do not invent ratings or embed a price that expires without a rebuild'
    assert len(app.get('featureList',[]))==5 and any('Rephrase' in f or '润色' in f for f in app['featureList']),'Structured features must include the visible translation and rephrasing product'
    if site_url:
        website=next(node for node in nodes if node.get('@type')=='WebSite')
        assert website['name']=='Aotia' and website['url']==site_url+'/', 'Website identity must point at the real domain root'
    assert p.meta.get('og:site_name')=='Aotia' and (not site_url or p.meta.get('og:image','').endswith('/aotia-social.png')),'Search/share identity must use the current brand and a price-independent social card'
    download_url=os.environ.get('DOWNLOAD_URL')
    if download_url:
        assert p.links.count(download_url)>=2,'Both hero and pricing must offer the configured installer'
        assert ('Not yet. Standalone packaging' not in html and '尚未开放。独立打包' not in html),'Public download must not retain pre-release FAQ copy'
    else:
        assert 'disabled' in html,'Download is explicitly unavailable until configured'
for lang in ['en', 'zh']:
    home_html=(root/'.next/server/app'/f'{lang}.html').read_text()
    home=Page();home.feed(home_html)
    policy_html=(root/'.next/server/app'/lang/'privacy.html').read_text()
    policy=Page();policy.feed(policy_html)
    help_html=(root/'.next/server/app'/lang/'help.html').read_text()
    help_page=Page();help_page.feed(help_html)
    assert help_page.h1==1 and help_page.meta.get('description'),'Help must be a standalone readable page with metadata'
    assert f'/{lang}/help/' in home.links and f'/{lang}/help/' in policy.links,'Every public page must expose localized Help'
    assert f'/{lang}/privacy/' in help_page.links and 'mailto:info@nvapp.ai' in help_page.links,'Help must expose privacy and actionable support'
    other='zh' if lang=='en' else 'en'
    assert f'/{other}/help/' in help_page.links,'Help language switching must keep the same topic'
    assert 'Control + Option + T' in help_html and 'Hy-MT2' in help_html and ('30-day' in help_html if lang=='en' else '30 天' in help_html),'Help must cover shortcuts, offline engine setup and the actual trial'
    assert ('cannot remotely disable' in help_html if lang=='en' else '无法远程停用' in help_html),'Transfer guidance must disclose the limit of offline license revocation'
    assert ('one-time verification' in policy_html if lang=='en' else '一次性验证码' in policy_html),'Privacy must disclose recovery verification records'
    assert ('Anonymous crash reports' in policy_html and 'off by default' in policy_html and '30 days' in policy_html if lang=='en' else '匿名崩溃报告' in policy_html and '默认关闭' in policy_html and '30 天' in policy_html),'Privacy must disclose opt-in anonymous crash diagnostics and retention'
    assert policy.h1==1 and policy.meta.get('description'),'Privacy policies must be standalone readable pages with metadata'
    for page,path in [(home,''),(policy,'privacy/'),(help_page,'help/')]:
        if site_url:
            assert page.canonical==f'{site_url}/{lang}/{path}', 'Each page must canonicalize to itself, not the homepage'
            assert page.languages=={'en':f'{site_url}/en/{path}','zh-Hans':f'{site_url}/zh/{path}','x-default':f'{site_url}/en/{path}'},'Language links must pair the same topic and include a default'
        assert page.meta.get('og:site_name')=='Aotia' and page.meta.get('twitter:card')=='summary_large_image','Every public page needs share metadata'
    assert ('public purchases are not available yet' not in help_html and 'sandbox-only' not in help_html and '正式购买尚未开放' not in help_html and '当前恢复服务仅用于沙盒' not in help_html),'Support must reflect the verified live payment/recovery release'
    assert ('public purchasing remains closed' not in policy_html and '尚未开放正式购买' not in policy_html),'Privacy must describe current production processing'

    assert f'/{lang}/privacy/' in home.links,'Every homepage must link to its own locale privacy policy'
    for page, html in [(home,home_html),(policy,policy_html),(help_page,help_html)]:
        assert 'https://nvapp.ai' in page.links and 'Created by' in html,'Creator credit must be consistent on home and privacy pages'
        emails=[link for link in page.links if link.startswith('mailto:')]
        if os.environ.get('REQUIRE_CONTACT')=='1':
            assert emails and all(link==emails[0] for link in emails),'Published contact details must exist and agree'
    assert ('15 months' in policy_html if lang=='en' else '15 个月' in policy_html),'Policy must disclose actual aggregate metric retention'
    assert 'Hugging Face' in policy_html and ('query strings' in policy_html if lang=='en' else '查询参数' in policy_html),'Policy must explain download providers and rejected analytics data'
print('PASS: bilingual creator/footer/help/privacy/contact links and factual policy disclosures')
print('PASS: both static locale pages, headings, anchors, metadata, honest pricing/download state and structured data')

if site_url:
    sitemap=ET.fromstring((root/'out/sitemap.xml').read_text())
    locations={node.text for node in sitemap.iter('{http://www.sitemaps.org/schemas/sitemap/0.9}loc')}
    assert locations=={f'{site_url}/{lang}/{path}' for lang in ['en','zh'] for path in ['','privacy/','help/']},'Sitemap must contain exactly the six public canonical pages'
    robots=(root/'out/robots.txt').read_text()
    assert f'Sitemap: {site_url}/sitemap.xml' in robots and 'Disallow: /' not in robots,'Release robots must permit crawling and advertise the sitemap'
    for lang in ['en','zh']:
        success=Page();success.feed((root/'out'/lang/'purchase-success/index.html').read_text())
        assert 'noindex' in success.meta['robots'],'Payment return pages must stay out of search results'
    print('PASS: release canonicals, sitemap, robots and private payment-return exclusion')
