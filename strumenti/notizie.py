"""Notizie su Yeat per l'app: video del canale ufficiale e articoli dei giornali. Scrive tracker/notizie.json.
Tiene solo titolo, fonte, data e link: l'articolo si legge sul sito che l'ha scritto."""
import datetime as D, email.utils, json, os, re, urllib.parse as P, urllib.request as W, xml.etree.ElementTree as X

FILE = 'tracker/notizie.json'
CANALE = 'UCV4UK9LNNLViFP4qZA_Wmfw'  # youtube.com/@yeat
RICERCHE = [('Yeat rapper', 'en-US', 'US', 'US:en'), ('Yeat snippet OR album OR song OR tour', 'en-US', 'US', 'US:en'), ('Yeat musica', 'it', 'IT', 'IT:it')]

def leggi(u):
    r = W.Request(u, headers={'User-Agent': 'UNR/1.0 (uso personale; github.com/siniking0/Sottotesto)'})
    with W.urlopen(r, timeout=45) as f: return X.fromstring(f.read())
iso = lambda d: d.astimezone(D.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')

def youtube():
    n = {'a': 'http://www.w3.org/2005/Atom', 'y': 'http://www.youtube.com/xml/schemas/2015'}
    for e in leggi('https://www.youtube.com/feeds/videos.xml?channel_id=' + CANALE).findall('a:entry', n):
        yield dict(t=e.findtext('a:title', '', n), f='YouTube', d=iso(D.datetime.fromisoformat(e.findtext('a:published', '', n))),
                   u='https://www.youtube.com/watch?v=' + e.findtext('y:videoId', '', n), c='video')

def giornali(q, hl, gl, ceid):
    for e in leggi('https://news.google.com/rss/search?' + P.urlencode(dict(q=q + ' when:45d', hl=hl, gl=gl, ceid=ceid))).iter('item'):
        t, f = e.findtext('title', ''), e.findtext('source', '')
        if f and t.endswith(' - ' + f): t = t[:-len(f) - 3]
        if not re.search(r'\bYeat\b|\bYEAT\b', t): continue
        yield dict(t=t, f=f or 'Google News', d=iso(email.utils.parsedate_to_datetime(e.findtext('pubDate'))), u=e.findtext('link', ''), c='articolo')

def main():
    vecchie = json.load(open(FILE)) if os.path.exists(FILE) else []
    nuove, rotte = [], []
    for nome, fonte in [('YouTube', youtube)] + [(r[0], lambda r=r: giornali(*r)) for r in RICERCHE]:
        try: x = list(fonte()); nuove += x; print(nome, len(x))
        except Exception as e: rotte.append(nome); print(nome, 'non letta:', type(e).__name__, e)
    limite = iso(D.datetime.now(D.timezone.utc) - D.timedelta(days=90)); viste, out = set(), []
    # Le voci gia' salvate vincono: cosi' il file cambia solo quando c'e' davvero qualcosa di nuovo.
    for x in sorted(vecchie + nuove, key=lambda x: x['d'], reverse=True):
        k = re.sub(r'\W', '', x['t'].lower())
        if '#' in x['t'] or x['d'] < limite or not x['u'].startswith('https://') or k in viste: continue
        viste.add(k); out.append(x)
    os.makedirs('tracker', exist_ok=True)
    json.dump(out[:80], open(FILE, 'w'), ensure_ascii=False, indent=0)
    print('Totale', len(out[:80]))
    for x in out[:14]: print(' ', x['d'][:10], x['f'], '|', x['t'])
    if len(rotte) == 1 + len(RICERCHE): raise SystemExit('Nessuna fonte raggiungibile')

if __name__ == '__main__': main()
