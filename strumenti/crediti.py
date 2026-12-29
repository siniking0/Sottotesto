"""Autori dei dischi pubblicati, dalle tracklist di Wikipedia. Scrive tracker/crediti.json: {disco: {titolo: [autori]}}.
Solo dati di fatto (chi ha scritto cosa): la fonte viene indicata nell'app."""
import json, os, re, time, urllib.parse as P, urllib.request as W
from aggiorna import key
FILE = 'tracker/crediti.json'
PAGINE = {'2 Alivë': ['2 Alive'], 'Lyfë': ['Lyfe (EP)'], 'AftërLyfe': ['Afterlyfe', 'AfterLyfe (album)'], '2093': ['2093 (album)'], 'LYFESTYLE': ['Lyfestyle'],
          'Up 2 Më': ['Up 2 Me'], 'ADL': ['ADL (album)'], 'DANGEROUS SUMMER': ['Dangerous Summer (EP)'], 'COCOON': ['Cocoon (EP)', 'Cocoon (Yeat album)'],
          'Alivë': ['Alive (Yeat mixtape)'], '4L': ['4L (mixtape)', '4L (Yeat mixtape)']}

def pagina(t):
    u = 'https://en.wikipedia.org/w/api.php?' + P.urlencode(dict(action='parse', page=t, prop='wikitext', format='json', redirects=1, formatversion=2))
    r = W.Request(u, headers={'User-Agent': 'UNR/1.0 (uso personale; https://github.com/siniking0/Sottotesto)'})
    with W.urlopen(r, timeout=40) as f: return json.load(f).get('parse', {}).get('wikitext', '')

def pulisci(x):
    x = re.sub(r'<ref[^>]*/>|<ref.*?</ref>|<!--.*?-->', '', x, flags=re.S)
    x = re.sub(r'\[\[(?:[^\]|]*\|)?([^\]]*)\]\]', r'\1', x)
    x = re.sub(r"\{\{(?:hlist|flatlist|flat list|plainlist|ubl|unbulleted list)\s*\|", '|', x, flags=re.I)
    x = re.sub(r'\{\{[^{}|]*\|([^{}]*)\}\}', r'\1', x)
    return x.replace("''", '').replace('}}', '')
def nomi(x):
    out = [n.strip(' .;*\n') for n in re.split(r'\||\n\*|<br\s*/?>|;|,(?! ?Jr)', pulisci(x))]
    out = [re.sub(r'\s*\(.*?\)$', '', n) for n in out if n and '=' not in n and '{' not in n and '[' not in n and len(n) < 50]
    return list(dict.fromkeys(n for n in out if n))

def tracce(w):
    out = {}
    for m in re.finditer(r'\|\s*title(\d+)\s*=(.*?)(?=\n\s*\|\s*(?:title|note|writer|lyrics|music|extra|length)\d+\s*=|\n\}\})(.*?)(?=\n\s*\|\s*title\d+\s*=|\n\}\})', w, re.S):
        t = pulisci(m[2]).strip().strip('"')
        a = re.search(r'\|\s*(?:writer|lyrics)' + m[1] + r'\s*=(.*?)(?=\n\s*\|\s*(?:title|note|writer|lyrics|music|extra|length)\d+\s*=|$)', m[3], re.S)
        if t: out[key(re.sub(r'\(.*?\)', '', t)) or key(t)] = nomi(a[1]) if a else []
    # "All lyrics are written by X, except ...": vale per le tracce senza autori propri.
    g = re.search(r'[Aa]ll (?:lyrics|tracks|songs)(?: are)? written by ([^,.\n]+)', pulisci(w))
    if g and out:
        chi = [re.sub(r'\s*\(.*?\)', '', g[1]).strip()]
        if len(chi[0]) < 40: out = {k: v or chi for k, v in out.items()}
    return {k: v for k, v in out.items() if v}

def main():
    dati = json.load(open(FILE)) if os.path.exists(FILE) else {}
    for disco, titoli in PAGINE.items():
        for t in titoli:
            try: x = tracce(pagina(t))
            except Exception as e: print(disco, t, type(e).__name__); continue
            time.sleep(1)
            if x and any('noahsmith' in key(''.join(v)) or 'yeat' in key(''.join(v)) for v in x.values()): dati[disco] = x; print(disco, '<-', t, len(x), list(x.items())[:2]); break
        else: print(disco, 'non trovato')
    # Wikipedia scrive il nome intero solo la prima volta: "Dunne" torna "Lucien Dunne", se non ci sono dubbi.
    def interi(liste):
        m = {}
        for n in (n for l in liste for n in l):
            if ' ' in n:
                for i in range(1, len(n.split())): m.setdefault(' '.join(n.split()[i:]), set()).add(n)
        return m
    tutti = interi([l for d in dati.values() for l in d.values()])
    for d in dati.values():
        qui = interi(d.values())
        for k, l in d.items():
            d[k] = list(dict.fromkeys(next((next(iter(m[n])) for m in (qui, tutti) if ' ' not in n and len(m.get(n, ())) == 1), 'Yeat (Noah Smith)' if n in ('Smith', 'Noah Smith') else n) for n in l))
            d[k] = ['Yeat (Noah Smith)' if n in ('Smith', 'Noah Smith', 'Noah Olivier Smith', 'Yeat') else n for n in d[k]]
    json.dump(dati, open(FILE, 'w'), ensure_ascii=False, indent=0, sort_keys=True)
if __name__ == '__main__': main()
