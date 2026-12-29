import re, csv, io, collections as C, urllib.request as W, urllib.error, sys, json
sys.path.insert(0, 'strumenti'); import aggiorna as a
def prova(u):
    try:
        r = W.Request(u, headers={'User-Agent': 'UNR/1.0 (uso personale; github.com/siniking0/Sottotesto)'})
        with W.urlopen(r, timeout=30) as f: b = f.read().decode('utf-8', 'replace'); return f.status, b
    except urllib.error.HTTPError as e: return e.code, ''
    except Exception as e: return type(e).__name__, ''
for u in ['https://www.youtube.com/@yeat', 'https://www.youtube.com/@Yeat_', 'https://www.reddit.com/r/YEAT_/new/.rss', 'https://www.reddit.com/r/YEAT/new/.rss', 'https://www.reddit.com/r/yeat_/about.json', 'https://www.reddit.com/search.rss?q=yeat%20snippet&sort=new',
          'https://news.google.com/rss/search?q=Yeat+rapper&hl=en-US&gl=US&ceid=US:en', 'https://news.google.com/rss/search?q=Yeat+musica&hl=it&gl=IT&ceid=IT:it', 'https://www.unreleased.world/yeat', 'https://www.unreleased.world/robots.txt',
          'https://musicbrainz.org/ws/2/artist?query=artist:yeat&fmt=json']:
    s, b = prova(u); ch = re.findall(r'"(?:externalId|channelId)":"(UC[\w-]{22})"', b)
    print(s, len(b), u, C.Counter(ch).most_common(2), re.findall(r'<title>(.*?)</title>', b)[:6], b[:150].replace('\n', ' ') if 'robots' in u else '')
tabs = dict(a.schede())
for nome in ('Unreleased', 'Released'):
    R = list(csv.reader(io.StringIO(a.scarica(f'{a.FOGLIO}/export?format=csv&gid={tabs[nome]}'))))
    c = 1 if nome == 'Unreleased' else 2; n = p = w = 0; es = []; ew = []
    for r in R[1:]:
        if not r[c].strip() or not r[0].strip(): continue
        n += 1; t = r[c]
        if re.search(r'\(prod', t, re.I): p += 1; es.append(t.replace('\n', ' | '))
        if re.search(r'writ|songwrit|autor', r[c + 1], re.I): w += 1; ew.append(r[c + 1][:140].replace('\n', ' | '))
    print(nome, 'righe', n, 'con prod', p, 'note su autori', w); print(es[:12]); print(ew[:8])
