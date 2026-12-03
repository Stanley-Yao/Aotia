from pathlib import Path
from html.parser import HTMLParser
class Links(HTMLParser):
    def __init__(self): super().__init__(); self.links=[]
    def handle_starttag(self, tag, attrs):
        if tag=='a': self.links.append(dict(attrs).get('href',''))
root=Path(__file__).resolve().parent.parent
for locale in ['en','zh']:
    for route in ['', 'privacy/']:
        html=(root/'out'/locale/route/'index.html').read_text()
        p=Links();p.feed(html)
        assert 'mailto:info@nvapp.ai' in p.links and 'info@nvapp.ai' in html
        assert 'https://nvapp.ai' in p.links and 'Created by' in html
print('PASS: exact approved email and creator links on all four exported pages')
