"""Catalogo ufficiale in streaming (Deezer e Apple Music): titolo, durata e disco. Scrive tracker/catalogo.json.
Le uscite ufficiali arrivano a tutti i servizi insieme, quindi vale come controllo anche per Spotify."""
import json, os, re, time, urllib.parse as P, urllib.request as W
from aggiorna import key
FILE, DEEZER, APPLE = 'tracker/catalogo.json', 13639985, 1318094493
def get(u):
    for n in range(4):
        r = W.Request(u, headers={'User-Agent': 'UNR/1.0 (uso personale; https://github.com/siniking0/Sottotesto)'})
        with W.urlopen(r, timeout=40) as f: d = json.load(f)
        if not (isinstance(d.get('error'), dict) and d['error'].get('code') == 4): return d
        time.sleep(5)  # troppe richieste: aspetta
    return {}
def titolo(t): return key(re.sub(r'\((?:feat|with|ft|prod)[^)]*\)|\[[^\]]*\]|- (?:Remix|Single).*', '', t, flags=re.I)) or key(t)
def main():
    out = {}
    def add(t, s, al, d, f):
        if titolo(t) and s: out.setdefault((titolo(t), round(s)), dict(k=titolo(t), t=t, s=round(s), al=al, d=d, f=f))
    u = f'https://api.deezer.com/artist/{DEEZER}/albums?limit=100'
    while u:
        d = get(u)
        for a in d.get('data', []):
            time.sleep(.15)
            for t in get(f"https://api.deezer.com/album/{a['id']}/tracks?limit=100").get('data', []): add(t['title'], t['duration'], a['title'], a['release_date'], 'Deezer')
        u = d.get('next')
    n = len(out)
    for paese in ('US', 'IT'):
        for q in (f'lookup?id={APPLE}&entity=song&limit=200&country={paese}', 'search?' + P.urlencode(dict(term='Yeat', entity='song', attribute='artistTerm', limit=200, country=paese))):
            for t in get('https://itunes.apple.com/' + q).get('results', []):
                if t.get('wrapperType') == 'track' and 'yeat' in key(t.get('artistName', '') + t.get('trackName', '')) and 'spedup' not in key(t['artistName']):
                    add(t['trackName'], t.get('trackTimeMillis', 0) / 1000, t.get('collectionName', ''), t.get('releaseDate', '')[:10], 'Apple Music')
            time.sleep(3)
    print('Deezer', n, 'con Apple Music', len(out))
    if n < 150: raise SystemExit('Catalogo incompleto: non aggiornato.')
    # Le collaborazioni stanno spesso sulla pagina di altri artisti: si cercano per titolo e durata.
    if os.path.exists(FILE):
        for z in json.load(open(FILE)):
            if z['f'] == 'Apple Music, ricerca': out.setdefault((z['k'], z['s']), z)
    for v in json.load(open('Resources/periodi.json'))['songs']:
        if not v['r'] or v.get('st') not in ('', 'NV') or any(k in v['k'] and abs(s - v['s']) <= 3 for k, s in out): continue
        trovata = False
        try:
            for t in get('https://itunes.apple.com/search?' + P.urlencode(dict(term=v['a'][0] + ' Yeat', entity='song', limit=50, country='US'))).get('results', []):
                chi = key(t.get('artistName', '') + t.get('trackName', ''))
                if titolo(t['trackName']) in v['k'] and abs(t.get('trackTimeMillis', 0) / 1000 - v['s']) <= 3 and 'yeat' in chi:
                    add(t['trackName'], t['trackTimeMillis'] / 1000, t.get('collectionName', ''), t.get('releaseDate', '')[:10], 'Apple Music, ricerca'); trovata = True; break
        except Exception as e: print('ricerca non riuscita', v['a'][0], e)
        print('RICERCA', v['a'][0], v['s'], 'trovata' if trovata else 'NO'); time.sleep(3.2)
    json.dump(sorted(out.values(), key=lambda x: (x['d'], x['k'])), open(FILE, 'w'), ensure_ascii=False, indent=0)
if __name__ == '__main__': main()
