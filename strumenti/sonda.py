import json, re, sys, time, collections as C, urllib.request as W, urllib.parse as P, csv, io
sys.path.insert(0, 'strumenti'); import aggiorna as a
def get(u):
    try:
        with W.urlopen(W.Request(u, headers={'User-Agent': 'UNR/1.0 (uso personale; https://github.com/siniking0/Sottotesto)'}), timeout=30) as f: return json.load(f)
    except Exception as e: return {'err': repr(e)[:120]}
r = get('https://api.deezer.com/search/artist?q=Yeat'); print('DEEZER', [(x['id'], x['name'], x['nb_fan'], x['nb_album']) for x in r.get('data', [])[:3]], r.get('err'))
if r.get('data'):
    i = max((x for x in r['data'] if x['name'].lower() == 'yeat'), key=lambda x: x['nb_fan'])['id']; al = []; u = f'https://api.deezer.com/artist/{i}/albums?limit=100'
    while u: d = get(u); al += d.get('data', []); u = d.get('next')
    print(len(al), [(x['title'], x['record_type'], x['release_date']) for x in al][:70])
r = get('https://itunes.apple.com/search?' + P.urlencode(dict(term='Yeat', entity='musicArtist', limit=3))); print('ITUNES', [(x['artistId'], x['artistName']) for x in r.get('results', [])], r.get('err'))
if r.get('results'):
    i = r['results'][0]['artistId']; q = get(f'https://itunes.apple.com/lookup?id={i}&entity=song&limit=200&country=US'); q2 = get(f'https://itunes.apple.com/lookup?id={i}&entity=album&limit=200&country=US')
    print(len(q.get('results', [])), len(q2.get('results', [])), [(x.get('collectionName'), x.get('trackCount')) for x in q2.get('results', [])[1:60]])
tabs = dict(a.schede()); R = list(csv.reader(io.StringIO(a.scarica(f"{a.FOGLIO}/export?format=csv&gid={tabs['Released']}"))))
print(R[0]); print(C.Counter((r[6].split('\n')[0][:25], r[7].strip()) for r in R[1:]).most_common(40))
