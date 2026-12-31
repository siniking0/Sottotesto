"""Copertine delle canzoni pubblicate su SoundCloud e YouTube: indirizzo dell'immagine che la pagina pubblica mostra a tutti.
Solo dalla scheda Released del tracker. L'app le scarica sul telefono; qui non si salva nessuna immagine."""
import csv, hashlib, io, json, os, re, time, urllib.parse as P, urllib.request as W
import aggiorna as A

FILE = 'online/copertine.json'
PAGINA = re.compile(r'https?://(?:www\.|m\.|on\.)?(?:soundcloud\.com/[^\s"\'<>)\]]+|youtube\.com/watch\?[^\s"\'<>)\]]+|youtu\.be/[^\s"\'<>)\]]+)', re.I)

def immagine(u):
    casa = 'https://soundcloud.com/oembed' if 'soundcloud' in u else 'https://www.youtube.com/oembed'
    try: return json.loads(A.scarica(casa + '?format=json&url=' + P.quote(u, safe=''))).get('thumbnail_url') or ''
    except Exception as e: return '' if getattr(e, 'code', 0) in (400, 401, 403, 404) else None

def main():
    prima = {x['p']: x for x in json.load(open(FILE))['canzoni']} if os.path.exists(FILE) else {}
    gid = dict(A.schede()); out, conta = [], [0, 0, 0]
    righe = list(csv.reader(io.StringIO(A.scarica(f"{A.FOGLIO}/export?format=csv&gid={gid['Released']}"))))
    n = next(i for i, r in enumerate(righe[:6]) if any(c.strip().lower().startswith('name') for c in r))
    h = [re.sub(r'\s+', ' ', c.split('(')[0]).strip().lower() for c in righe[n]]
    print(h)
    for r in righe[n + 1:]:
        nome = r[h.index('name')] if len(r) > h.index('name') else ''
        if not nome.strip(): continue
        m = next((PAGINA.search(r[i]) for i, c in enumerate(h) if c.startswith('link') and i < len(r) and PAGINA.search(r[i])), None)
        if not m: conta[0] += 1; continue
        # Il collegamento non si salva: alcune pagine sono private. Basta un'impronta per non richiederle ogni giorno.
        q = m[0].rstrip('.,;'); p = hashlib.sha256(q.encode()).hexdigest()[:12]; u = prima.get(p, {}).get('u')
        if not u:
            u = immagine(q); time.sleep(0.25)
        if 'placeholder' in (u or ''): u = ''  # la pagina non ha una copertina sua
        if u: conta[1] += 1; out.append(dict(t=list(dict.fromkeys(A.names(nome)[0]))[:4], s=next((A.sec(c) for c in r if A.sec(c)), 0), u=re.sub(r'-(?:large|t\d+x\d+)\.', '-t500x500.', u), p=p))
        else: conta[2] += 1
    print('senza pagina', conta[0], 'trovate', conta[1], 'pagina non piu\' presente', conta[2])
    if len(out) >= 0.7 * len(prima): json.dump(dict(canzoni=out), open(FILE, 'w'), ensure_ascii=False, separators=(',', ':'))
main()
