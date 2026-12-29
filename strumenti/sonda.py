import json, re, time, random, sys, urllib.request as W, urllib.parse as P
def get(u):
    try:
        with W.urlopen(W.Request(u, headers={'User-Agent': 'UNR/1.0 (uso personale; https://github.com/siniking0/Sottotesto)'}), timeout=30) as f: return f.read().decode('utf-8', 'replace')
    except Exception as e: return 'ERR ' + repr(e)[:120]
d = json.loads(get('https://api.lrcmux.dev/openapi.json')); 
for p, v in d['paths'].items(): print(p, list(v), [(x['name'], x.get('required')) for m in v.values() if isinstance(m, dict) for x in m.get('parameters', [])])
S = [s for s in json.load(open('Resources/periodi.json'))['songs'] if s['s'] and not s['r']]; random.seed(4); R = [s for s in json.load(open('Resources/periodi.json'))['songs'] if s.get('tr')]; T = random.sample(S, 34) + random.sample(R, 6); a = b = c = 0
for s in T:
    q = P.urlencode(dict(q='Yeat ' + s['a'][-1])); x = get('https://lrclib.net/api/search?' + q); ok = False
    try: ok = any(abs((r.get('duration') or 0) - s['s']) <= 12 and (r.get('plainLyrics') or r.get('syncedLyrics')) and 'yeat' in (r.get('artistName') or '').lower() for r in json.loads(x))
    except Exception: pass
    y = get('https://api.lrcmux.dev/get?' + P.urlencode(dict(artist='Yeat', title=s['a'][-1], duration=int(s['s'])))); m = not y.startswith('ERR') and 'yrics' in y
    a += ok; b += m; c += m and not ok
    if m or T.index(s) < 6: print(s['a'][-1], ok, y[:160].replace('\n', ' '))
    time.sleep(.6)
print('LRCLIB', a, 'LRCMUX', b, 'solo LRCMUX', c, 'su', len(T))
