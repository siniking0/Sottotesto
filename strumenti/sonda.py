import re, csv, io, collections as C, sys, json, urllib.request as W, urllib.parse as P, time
sys.path.insert(0, 'strumenti'); import aggiorna as a
tabs = dict(a.schede())
R = list(csv.reader(io.StringIO(a.scarica(f"{a.FOGLIO}/export?format=csv&gid={tabs['Released']}"))))[1:]
print('REL', C.Counter(r[1].strip() for r in R).most_common(60))
tr = C.Counter(); ex = []
for r in R:
    m = re.search(r'[Tt]rack (\d+) (?:on|from|off) (.+?)(?:\.(?:\s|$)|,|\n|$)', r[3]); tr[m[2][:50] if m else '-'] += 1
    if not m and len(ex) < 25: ex.append((r[1], r[2].split('\n')[0], r[3][:110].replace('\n', ' '), r[5], r[6], r[7]))
print('TRK', tr.most_common(60)); print('NO', ex); print('TYPE', C.Counter(r[6] for r in R).most_common(20), C.Counter(r[7] for r in R).most_common(8))
def get(u, h={}):
    try:
        with W.urlopen(W.Request(u, headers={'User-Agent': 'UNR/1.0 (uso personale; https://github.com/siniking0/Sottotesto)', **h}), timeout=30) as f: return f.read().decode('utf-8', 'replace')
    except Exception as e: return 'ERR ' + repr(e)[:150]
for t in ['2 Alive', 'Lyfe (EP)', 'AfterLyfe', '2093 (album)', 'Lyfestyle', 'Up 2 Me', 'ADL (album)', 'Dangerous Summer (EP)', 'Alive (Yeat album)', '4L (EP)', 'Cocoon (Yeat EP)', 'Yeat discography']:
    x = get('https://en.wikipedia.org/w/api.php?' + P.urlencode(dict(action='parse', page=t, prop='wikitext', format='json', redirects=1, formatversion=2)))
    try: d = json.loads(x); w = d['parse']['wikitext']; print('WIKI', t, '->', d['parse']['title'], len(w), 'title', len(re.findall(r'\|\s*title\d+', w)), 'writer', len(re.findall(r'\|\s*writer\d+', w)), 'extra', len(re.findall(r'\|\s*extra\d+', w)), re.findall(r'\|\s*(?:title|writer)1\s*=.*', w)[:3], re.findall(r'(?i)all (?:lyrics|tracks|songs).{0,90}', w)[:3])
    except Exception as e: print('WIKI', t, x[:200])
# LRCMux contro LRCLIB su titoli presi a caso dal tracker (nessun dato personale)
print('MUX', get('https://api.lrcmux.dev/')[:300]); print('MUX2', get('https://api.lrcmux.dev/get?artist=Yeat&track=Rollin')[:300]); print('OPEN', get('https://api.lrcmux.dev/openapi.json')[:1500])
