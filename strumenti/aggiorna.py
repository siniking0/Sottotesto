"""Scarica il Yeat Tracker (foglio pubblico) e aggiorna Resources/periodi.json.
Scrive anche tracker/novita.md con quello che e' cambiato. Non scarica canzoni e non salva link ai file."""
import collections as C, csv, datetime as D, io, json, os, re, sys, unicodedata as U, urllib.request as W

FOGLIO = 'https://docs.google.com/spreadsheets/d/1FUzAZyTCgFTVxQ--qbCAS2bUk4dsAw6ASxwjURPHbyI'
PERIODI, STATO, NOVITA, STORICO = 'Resources/periodi.json', 'tracker/stato.json', 'tracker/novita.md', 'tracker/storico.json'

def scarica(u):
    r = W.Request(u, headers={'User-Agent': 'Mozilla/5.0 (UNR, uso personale)'})
    with W.urlopen(r, timeout=90) as f: return f.read().decode('utf-8')

def schede():
    h = scarica(FOGLIO + '/htmlview')
    s = re.findall(r'items\.push\(\{name: "((?:[^"\\]|\\.)*)".*?gid: "(\d+)"', h)
    return [(json.loads('"' + re.sub(r'\\x(..)', r'\\u00\1', n) + '"'), g) for n, g in s]

# ---- lettura delle righe: stesse regole usate per creare la prima versione dell'elenco
def key(t):
    t = ''.join(c for c in U.normalize('NFD', t.lower()) if not U.combining(c))
    t = re.sub(r'\b(tha|the|da)\b', ' ', t)
    return re.sub(r'[^a-z0-9]', '', re.sub(r'ing\b', 'in', t))
M = {m: i + 1 for i, m in enumerate('jan feb mar apr may jun jul aug sep oct nov dec'.split())}
IT = 'gen feb mar apr mag giu lug ago set ott nov dic'.split()
def date(s):
    s = s.split('\n')[0].strip()
    m = re.match(r'^([A-Z][a-z]{2})[a-z]* ([\d\-?]+)[^,]*,? (\d{4})', s)
    if m and m[1].lower() in M:
        mo = M[m[1].lower()]; day = m[2] if re.match(r'\d+(-\d+)?$', m[2]) else ''
        return (day + ' ' + IT[mo - 1] + ' ' + m[3]).strip(), int(m[3]) * 10000 + mo * 100 + (int(day.split('-')[0]) if day else 0)
    m = re.search(r'(20\d\d)', s)
    if not m: return '', 0
    mo = re.search(r'\b([A-Z][a-z]{2})', s); mo = M.get(mo[1].lower(), 0) if mo else 0
    return ((IT[mo - 1] + ' ') if mo else '') + m[1], int(m[1]) * 10000 + mo * 100
def sec(s):
    m = re.match(r'^(\d+):(\d\d)$', s.strip()); return int(m[1]) * 60 + int(m[2]) if m else 0
def names(cell):
    L = [l.strip() for l in cell.split('\n') if l.strip()]
    v = re.search(r'\[(V\d+)\]', L[0]); f = re.sub(r'\[[^\]]*\]', '', L[0]); f = re.sub(r'^[^\w#$?&(]+', '', f).strip(); out = []
    if ' - ' in f: out.append(f.split(' - ', 1)[1].strip())
    out.append(f)
    for l in L[1:]:
        if l.startswith('(') and not re.match(r'\((feat|prod|ref|with|\?\?\?)', l): out += [x.strip() for x in re.split(r',\s*', l.strip('()')) if x.strip()]
    return out, (v[1] if v else '')

def main():
    vecchio = json.load(open(PERIODI)); eras = {e for g in vecchio['groups'] for e in g['eras']}
    tabs = schede(); print('Schede:', tabs)
    cat, info, ignoti, trovate = [], [], C.Counter(), set()
    lette = []
    for nome, gid in tabs:
        righe = list(csv.reader(io.StringIO(scarica(f'{FOGLIO}/export?format=csv&gid={gid}'))))
        for i, r in enumerate(righe[:6]):
            h = [c.split('\n')[0].split('(')[0].strip().lower() for c in r]
            if 'era' in h and ('file date' in h or 'release date' in h): lette.append((nome, h, righe[i + 1:])); break
        else: h = [c[:25] for c in (righe[0] if righe else [])]
        print(' -', nome, len(righe), h)
    # Prima le inedite, poi le pubblicate.
    lette.sort(key=lambda t: 'file date' not in t[1])
    for nome, h, righe in lette:
        rel = 'file date' not in h
        if rel in trovate: print('   scheda in piu\', saltata:', nome); continue
        trovate.add(rel)
        def col(*opz): return next((h.index(o) for o in opz if o in h), None)
        ie, il, idt = h.index('era'), col('track length', 'length'), col('release date' if rel else 'file date')
        inome = col('name', 'song name', 'title', 'track name'); inome = (2 if rel else 1) if inome is None else inome
        ileak, iav, iq = col('leak date'), col('available length'), col('quality')
        for r in righe:
            g = lambda i: r[i] if i is not None and i < len(r) else ''
            e, c = g(ie).strip(), g(inome)
            if not c.strip(): continue
            if e not in eras:
                if e and len(e) < 60 and '\n' not in e: ignoti[e] += 1
                continue
            n, v = names(c); ks = list(dict.fromkeys(k for k in map(key, n) if k))
            if not ks: continue
            d, o = date(g(idt))
            cat.append(dict(k=ks, a=list(dict.fromkeys(n))[:4], v=v, e=e, s=sec(g(il)), d=d, n=o, r=rel))
            info.append((date(g(ileak))[1], g(iav).strip(), g(iq).strip()))
    ident = lambda s: (s['k'][0], s['v'], s['e'], s['r'])
    prima, ora = C.Counter(map(ident, vecchio['songs'])), C.Counter(map(ident, cat))
    comuni = sum((prima & ora).values())
    print('Voci prima', len(vecchio['songs']), 'ora', len(cat), 'in comune', comuni, 'periodi non usati', ignoti.most_common(20))
    # Se il foglio e' rotto, vuoto o con colonne spostate non si tocca niente.
    if trovate != {False, True} or comuni < 0.9 * len(vecchio['songs']): sys.exit('Il tracker sembra cambiato: elenco non aggiornato.')

    stato = json.load(open(STATO)) if os.path.exists(STATO) else None
    nuovo, eventi, visti = {}, [], C.Counter()
    for s, (leak, av, q) in zip(cat, info):
        i = '|'.join(map(str, ident(s))); visti[i] += 1; i += f'#{visti[i]}'
        nuovo[i] = [av, q, leak]
        t = f"{s['a'][0]}{' [' + s['v'] + ']' if s['v'] else ''} ({s['e']})"
        x = dict(t=t, d=s['d'], s=s['s'], av=av, q=q, r=s['r'])
        if stato is None: continue
        if i not in stato['righe']: eventi.append(dict(x, tipo='nuova'))
        elif stato['righe'][i][:2] != [av, q]: eventi.append(dict(x, tipo='cambiata', prima=' '.join(stato['righe'][i][:2]).strip()))
    nuovi_periodi = sorted(e for e in ignoti if stato is not None and e not in stato['ignoti'])

    if cat != vecchio['songs']:
        vecchio['songs'] = cat; vecchio['version'] += 1
        json.dump(vecchio, open(PERIODI, 'w'), ensure_ascii=False, separators=(',', ':'))
    oggi = D.datetime.now(D.timezone.utc).date()
    storico = json.load(open(STORICO)) if os.path.exists(STORICO) else {}
    if eventi or nuovi_periodi:
        g = storico.setdefault(str(oggi), dict(eventi=[], periodi=[])); g['eventi'] += eventi; g['periodi'] += nuovi_periodi
    storico = dict(sorted(storico.items(), reverse=True)[:30])
    json.dump(storico, open(STORICO, 'w'), ensure_ascii=False, indent=0)
    json.dump(dict(righe=nuovo, ignoti=sorted(ignoti)), open(STATO, 'w'), ensure_ascii=False, indent=0)

    def riga(x):
        dur = f"{x['s'] // 60}:{x['s'] % 60:02d}" if x['s'] else ''
        return '- ' + ' · '.join(p for p in [x['t'], ('uscita ' if x['r'] else 'creata ') + x['d'] if x['d'] else '', dur, x['av'], x['q'], 'prima: ' + x['prima'] if x.get('prima') else ''] if p)
    out = ['# Novita\' dal tracker', '', f"Ultimo controllo: {oggi}. Elenco versione {vecchio['version']}, {len(cat)} voci.", '']
    limite = int((oggi - D.timedelta(days=7)).strftime('%Y%m%d')); tetto = int((oggi + D.timedelta(days=1)).strftime('%Y%m%d'))
    leak = sorted(((l, s, av, q) for s, (l, av, q) in zip(cat, info) if limite <= l <= tetto), key=lambda z: -z[0])
    out += ['## Segnate come disponibili negli ultimi 7 giorni', '']
    out += [riga(dict(t=f"{s['a'][0]}{' [' + s['v'] + ']' if s['v'] else ''} ({s['e']})", d=s['d'], s=s['s'], av=av, q=q, r=s['r'])) for l, s, av, q in leak] or ['Nessuna.']
    for giorno, g in storico.items():
        out += ['', f'## Cambiamenti del {giorno}', '']
        for tipo, titolo in (('nuova', 'Voci nuove'), ('cambiata', 'Voci cambiate')):
            L = [x for x in g['eventi'] if x['tipo'] == tipo]
            if L: out += [f'### {titolo}: {len(L)}', ''] + [riga(x) for x in L[:80]] + ([f'- e altre {len(L) - 80}'] if len(L) > 80 else []) + ['']
        if g['periodi']: out += ['### Periodi nuovi, da assegnare a un gruppo', ''] + ['- ' + e for e in g['periodi']]
    open(NOVITA, 'w').write('\n'.join(out).rstrip() + '\n')
    print('\n'.join(out[:40]))

if __name__ == '__main__': main()
