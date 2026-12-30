"""Scarica il Yeat Tracker (foglio pubblico) e aggiorna Resources/periodi.json.
Scrive anche tracker/novita.md con quello che e' cambiato. Non scarica canzoni e non salva link ai file."""
import collections as C, csv, datetime as D, io, json, os, re, sys, unicodedata as U, urllib.request as W

FOGLIO = 'https://docs.google.com/spreadsheets/d/1FUzAZyTCgFTVxQ--qbCAS2bUk4dsAw6ASxwjURPHbyI'
PERIODI, STATO, NOVITA, STORICO = 'Resources/periodi.json', 'tracker/stato.json', 'tracker/novita.md', 'tracker/storico.json'
RECENTI = 'tracker/novita.json'  # lo legge l'app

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

def produttori(cell):
    # "(prod. A, B & C)": puo' contenere altre parentesi, quindi si chiude quella giusta.
    m = re.search(r'\(\s*(?:co-?)?prod(?:uced by|\.)?\s*(?:by )?', cell, re.I)
    if not m: return ''
    n, i = 1, m.end()
    while i < len(cell) and n: n += {'(': 1, ')': -1}.get(cell[i], 0); i += 1
    t = re.sub(r'\s+', ' ', cell[m.end():i - (0 if n else 1)]).strip()
    return '' if re.fullmatch(r'[?\s]*', t) else t

# Solo post pubblici (video, storie, social): mai i siti dove stanno i file.
SOCIAL = re.compile(r'https?://(?:www\.|m\.|mobile\.)?(?:youtube\.com|youtu\.be|instagram\.com|twitter\.com|x\.com|tiktok\.com|vm\.tiktok\.com|streamable\.com|twitch\.tv)/[^\s"\'<>)\]]+', re.I)
SUONO = {'calmo': r'\b(slow(?:er)?|melodic|mellow|chill|calm|acoustic|guitar|ambient|soft|sad|r&b|rnb|ballad|emotional|dreamy|relaxed|laid.?back|sing(?:s|ing))\b',
         'forte': r'\b(rage|aggressive|distorted|hard(?:er|est)?|heavy|scream\w*|yell\w*|energetic|high.energy|hyper|chaotic|industrial|crazy|insane|loud|metal|dubstep)\b',
         'bassi': r'\b(bass|808s?|sub)\b'}
def post(t):
    m = SOCIAL.search(t or '')
    return re.sub(r'^http:', 'https:', m[0].rstrip('.,;')) if m else ''
def appunti(t):
    t = re.sub(r'https?://\S+', '', t or '')
    t = re.sub(r'[ \t]+', ' ', re.sub(r'\s*\n\s*', '\n', t)).strip()
    return t if len(t) <= 420 else t[:420].rsplit(' ', 1)[0] + '…'

BASE = {'2093 (P2)': '2093', '2093 (P3)': '2093', 'LYFESTYLE DIGITAL DELUXE': 'LYFESTYLE', 'ADL (Deluxe)': 'ADL'}
def disco(era, tipo, note):
    """(disco, numero) per le tracce dei suoi dischi; altrimenti (gruppo, 0)."""
    note = U.normalize('NFKC', note); era = era.strip()
    m = re.search(r'[Tt]rack (\d+) (?:on|from|off) ([^\n.,]{0,60})', note)
    # Anche singoli e versioni aggiornate, se la nota dice che sono nel disco di quel periodo.
    suo = m and era and key(m[2]).startswith(key(BASE.get(era, era)))
    if m and era and ' by ' not in m[2] and 'SIGNED' not in m[2] and (suo or tipo in ('Album Track', 'Mixtape Track', 'EP Track') and not re.match(r'the ', m[2])):
        n = int(m[1]) + (100 if 'Love' in m[2] else 0) + (200 if era in BASE else 0)
        return BASE.get(era, era), n
    if tipo == 'Single': return 'Singoli', 0
    if tipo in ('Feature', 'Production'): return 'Collaborazioni', 0
    return 'SoundCloud e altro', 0

# Tracce ufficiali che il tracker segna fuori dal disco, di solito perche' uscite prima come singolo.
POSTO = {('stillcountin', '2 Alivë'): 20, ('talk', 'Lyfë'): 8, ('getbusy', 'Up 2 Më'): 6, ('imyeat', 'DANGEROUS SUMMER'): 7,
         ('lyfeparty', 'LYFESTYLE'): 21, ('fatebonus', 'LYFESTYLE'): 22, ('fate', 'LYFESTYLE'): 22}

def al_loro_posto(cat):
    for v in cat:
        if not v['r']: continue
        for (k, d), n in POSTO.items():
            if k in v['k'] and v['x'] == 'SoundCloud e altro' and not v['st']: v['x'], v['tr'] = d, n
        # La "dub" del 2021 e' una versione vecchia: nel disco normale non c'e', sta solo nella deluxe.
        if 'dub' in v['k'] and v['x'] == '2 Alivë': v['x'], v['tr'], v['st'] = 'SoundCloud e altro', 0, 'OFF'
        # 5BRAZY REMIX e' uscita come singolo a parte: non conta nell'album.
        if '5brazyremix' in v['k']: v['x'], v['tr'] = 'Singoli', 0
        # 2093 (P2): la deluxe uscita il giorno dopo, con due canzoni in piu'. Ha la sua voce.
        if v['x'] == '2093' and v['n'] == 20240217: v['x'], v['tr'] = '2093 (P2)', 24

def da_catalogo(cat, ufficiale):
    """Canzoni ufficiali che nel tracker non risultano uscite: si prendono dal catalogo."""
    out = []
    for k, t, x, tr, e, d, n in (('aswespeak', 'As We Speak', '2093 (P2)', 23, '2093', '17 feb 2024', 20240217),
                                 ('adliscomin', '[ADL IS COMING]', 'DANGEROUS SUMMER', 6, 'DANGEROUS SUMMER', '1 ago 2025', 20250801)):
        z = next((z for q in ufficiale for z in ufficiale[q] if (q == k or key(z['t'].strip('[]')) == k) and z['al'].startswith(x.split(' (')[0])), None)
        if z and not any(v['r'] and v.get('x') == x and k in v['k'] for v in cat):
            out.append(dict(k=[k], a=[t], v='', e=e, s=z['s'], d=d, n=n, r=True, x=x, tr=tr, st=''))
    return out

def main():
    vecchio = json.load(open(PERIODI)); eras = {e for g in vecchio['groups'] for e in g['eras']}
    tabs = schede(); print('Schede:', len(tabs))
    crediti = json.load(open('tracker/crediti.json')) if os.path.exists('tracker/crediti.json') else {}
    uscita = []
    ufficiale, conta, diversi, mancanti = {}, C.Counter(), [], []
    for z in (json.load(open('tracker/catalogo.json')) if os.path.exists('tracker/catalogo.json') else []): ufficiale.setdefault(z['k'], []).append(z)
    cat, info, dove, ignoti, trovate = [], [], [], C.Counter(), set()
    piu, suoni = [], []
    lette, gid = [], dict(tabs)
    for nome in ('Unreleased', 'Released'):
        if nome not in gid: sys.exit(f'Scheda {nome} non trovata: elenco non aggiornato.')
        righe = list(csv.reader(io.StringIO(scarica(f'{FOGLIO}/export?format=csv&gid={gid[nome]}'))))
        for n, r in enumerate(righe[:6]):
            h = [re.sub(r'\s+', ' ', c.split('(')[0]).strip().lower() for c in r]
            if 'name' in h: lette.append((nome, h, righe[n + 1:], n + 2)); break
        print(nome, len(righe), h)
    for nome, h, righe, inizio in lette:
        rel = nome == 'Released'
        def col(*opz): return next((h.index(o) for o in opz if o in h), None)
        ie, inome = col('rec. era', 'era'), col('name')
        il, idt = col('track length', 'length'), col('date', 'release date') if rel else col('file date')
        if None in (ie, il, idt): sys.exit(f'Colonne cambiate in {nome}: {h}')
        trovate.add(rel)
        ileak, iav, iq = (None, None, None) if rel else (col('leak date'), col('available length'), col('quality'))
        for riga_n, r in enumerate(righe, inizio):
            g = lambda i: r[i] if i is not None and i < len(r) else ''
            e, c = g(ie).strip(), g(inome)
            if not c.strip(): continue
            if e not in eras:
                if e and len(e) < 60 and '\n' not in e: ignoti[e] += 1
                continue
            n, v = names(c); ks = list(dict.fromkeys(k for k in map(key, n) if k))
            if not ks: continue
            d, o = date(g(idt))
            voce = dict(k=ks, a=list(dict.fromkeys(n))[:4], v=v, e=e, s=sec(g(il)), d=d, n=o, r=rel)
            if produttori(c): voce['p'] = produttori(c)
            if rel:
                voce['x'], voce['tr'] = disco(g(h.index('rel. era')), g(h.index('type')).strip(), g(h.index('notes')))
                w = next((crediti[z][k] for z in ([voce['x']] if voce['x'] in crediti else crediti) for k in ks if k in crediti[z]), None)
                if w: voce['w'] = w
                # Dove si trova: '' solo se e' nel catalogo ufficiale, altrimenti una sigla. NV: il tracker la da' in streaming, il catalogo no.
                dove_sta = g(h.index('streaming')).strip()
                uguali = [z for k in ks for z in ufficiale.get(k, [])]
                nel_catalogo = any(voce['s'] and abs(z['s'] - voce['s']) <= 3 for z in uguali)
                voce['st'] = '' if nel_catalogo and dove_sta not in ('Physical Release', 'Digital') else {'Yes': 'NV', 'SoundCloud': 'SC', 'YouTube': 'YT', 'Physical Release': 'CD', 'Digital': 'DG', 'Lost': 'PERSA'}.get(dove_sta, 'OFF')
                conta[dove_sta or '-', 'nel catalogo' if nel_catalogo else 'no'] += 1
                if nel_catalogo and dove_sta != 'Yes': diversi.append((voce['a'][0], dove_sta))
                if dove_sta == 'Yes' and not nel_catalogo: mancanti.append((voce['a'][0], voce['x'], voce['s'], [z['s'] for z in uguali][:3]))
            cat.append(voce); uscita.append((g(h.index('rel. era')).strip(), g(h.index('type')).strip()) if rel else ('', ''))
            info.append((date(g(ileak))[1], g(iav).strip(), g(iq).strip()))
            if 'notes' in h:
                for tipo, parole in SUONO.items():
                    m = re.search(parole, g(h.index('notes')), re.I)
                    if m: suoni.append(f"SUONO {tipo} | {n[0]} | {v} | {e} | ...{g(h.index('notes'))[max(0, m.start() - 45):m.end() + 45]!r}")
            piu.append((appunti(g(h.index('notes'))) if 'notes' in h else '', '' if rel else post(' '.join([g(col('link')), g(col('notes'))])), '' if rel else date(g(col('first preview')))[0]))
# Solo la riga di quella canzone: l'indirizzo normale su iPhone apre il foglio dall'inizio. La colonna dei link resta fuori.
            fine = chr(64 + max(1, min(26, (h.index('link') if 'link' in h else len(h)))))
            dove.append(f'{FOGLIO}/gviz/tq?tqx=out:html&gid={gid[nome]}&headers=0&range=A{riga_n}:{fine}{riga_n}')
    for v in da_catalogo(cat, ufficiale):
        cat.append(v); uscita.append(('', '')); info.append((0, '', '')); dove.append(f'{FOGLIO}/edit'); piu.append(('', '', ''))
    print('CATALOGO', dict(conta)); print('IN CATALOGO MA NON PER IL TRACKER', diversi); print('IN STREAMING PER IL TRACKER, NON TROVATE', len(mancanti), mancanti[:60])
    ident = lambda s: (s['k'][0], s['v'], s['e'], s['r'])
    prima, ora = C.Counter(map(ident, vecchio['songs'])), C.Counter(map(ident, cat))
    comuni = sum((prima & ora).values())
    print('Voci prima', len(vecchio['songs']), 'ora', len(cat), 'in comune', comuni, 'periodi non usati', ignoti.most_common(20))
    print('Solo prima:', list((prima - ora))[:15]); print('Solo ora:', list((ora - prima))[:15])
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

    # Altre edizioni di una traccia (CD, vinile, mix aggiornati) stanno nello stesso disco.
    tracce = {}
    for v in cat:
        if v.get('tr') and v['tr'] < 200:
            for k in v['k']: tracce.setdefault((v['x'], k), v['tr'])
    for v, er in zip(cat, uscita):
        if v['r'] and not v['tr'] and er[1] in ('Other', 'Updated Mix', 'Album Track', 'EP Track', 'Mixtape Track', 'Single'):
            d = BASE.get(er[0], er[0]); n = next((tracce[d, k] for k in v['k'] if (d, k) in tracce), 0)
            if n: v['x'], v['tr'] = d, n
            # Bonus delle edizioni su CD e digitali: nel loro disco, senza numero.
            elif v['st'] in ('CD', 'DG') and any(x == d for x, _ in tracce): v['x'] = d
    if os.environ.get('SUONI'): print('\n'.join(suoni))
    al_loro_posto(cat)
    # Dischi: solo quelli con tracce numerate, dal piu' recente. La data e' quella della maggior parte delle tracce.
    dischi = {}
    for v in cat:
        if v.get('tr') and v['n']: dischi.setdefault(v['x'], []).append(v)
    elenco = []
    for nome, L in dischi.items():
        (d, n), _ = C.Counter((v['d'], v['n']) for v in L if v['tr'] < 200).most_common(1)[0] if any(v['tr'] < 200 for v in L) else C.Counter((v['d'], v['n']) for v in L).most_common(1)[0]
        elenco.append(dict(name=nome, date=d, order=n)); print('DISCO', nome, d, len({v['tr'] for v in L}), sorted({v['tr'] for v in L})[-3:], 'autori', sum('w' in v for v in L))
    elenco.sort(key=lambda x: -x['order'])
    if cat != vecchio['songs'] or elenco != vecchio.get('discs'):
        vecchio['discs'] = elenco; vecchio['songs'] = cat; vecchio['version'] += 1
        json.dump(vecchio, open(PERIODI, 'w'), ensure_ascii=False, separators=(',', ':'))
    os.makedirs('tracker', exist_ok=True)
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
    # Ultimi 30 giorni per la pagina Novita' dell'app. Il link porta alla riga del tracker, non al file.
    da, a = (int((oggi + D.timedelta(days=k)).strftime('%Y%m%d')) for k in (-30, 1))
    # w: il post pubblico dove si sente l'anteprima, solo per gli snippet. o: appunti. n: altri nomi. a: prima anteprima.
    intera = lambda av: av.lower() in ('og file', 'full', 'tagged')
    rec = [dict(t=s['a'][0], v=s['v'], e=s['e'], s=s['s'], d=s['d'], p=s.get('p', ''), l=l, av=av, q=q, k=s['k'], u=u,
                n=s['a'][1:], o=o, a=a1, w='' if intera(av) else w)
           for s, (l, av, q), u, (o, w, a1) in zip(cat, info, dove, piu) if da <= l <= a and q.lower() != 'not available']
    json.dump(sorted(rec, key=lambda x: -x['l']), open(RECENTI, 'w'), ensure_ascii=False, indent=0)
    print('Anteprime con post', sum(bool(x['w']) for x in rec), 'su', sum(not intera(x['av']) for x in rec), C.Counter(re.sub(r'^https://([^/]+).*', r'\1', x['w']) for x in rec))
    print('Recenti', len(rec), 'con produttore', sum('p' in s for s in cat), 'su', len(cat), [s['p'] for s in cat if 'p' in s][5:2000:170]); print(rec[:2])
    out = ['# Novita\' dal tracker', '', f"Ultimo controllo: {oggi}. Elenco versione {vecchio['version']}, {len(cat)} voci.", '']
    limite = int((oggi - D.timedelta(days=7)).strftime('%Y%m%d')); tetto = int((oggi + D.timedelta(days=1)).strftime('%Y%m%d'))
    leak = sorted(((l, s, av, q) for s, (l, av, q) in zip(cat, info) if limite <= l <= tetto and q.lower() != 'not available'), key=lambda z: -z[0])
    out += ['## Diventate ascoltabili negli ultimi 7 giorni', '']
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
