# Lavoro di stanotte: idee nuove per UNR

Sinisa non c'è. Non fare domande: scegli tu la via più prudente e scrivilo nel resoconto. Parla e scrivi in italiano, parole semplici.

## Regole che non cambiano
- Lavora solo dentro questa cartella e solo sul ramo `idee-notte`. Mai toccare `main`, `v11.5`, `v11.5-auto`. Mai push forzati, mai cancellare rami.
- Non aprire, leggere o cambiare altri file del computer. Non installare programmi.
- L'app deve funzionare tutta offline. `it.sottotesto.player` non cambia mai. Non cambiare il numero di build.
- Il progetto è pubblico: niente testi di canzoni, niente foto di Yeat, niente collegamenti a file musicali. Nell'app niente tasti o automatismi per scaricare musica.
- Niente che possa far perdere canzoni, playlist, testi o preferiti.
- Su Windows non si compila per iPhone: non provarci. Scrivi codice semplice, per iOS 16 in su, con lo stile che c'è già.

## Il limite
Una guardia ferma tutto quando resta il 3% della settimana. Non aggirarla e non cambiare i file in `.claude`. Il limite è quasi finito: lavora a pezzi piccoli e fai un commit dopo ogni idea finita, così non si perde niente.

## Passo 1: le idee
Leggi `resoconto.md` se c'è, e i nomi dei file in `Sources`. Poi lancia **due** subagenti insieme, che leggono soltanto:
1. **Ascolto e testi**: idee su lettore, testi a tempo, auto, versioni della stessa canzone.
2. **Scoperta e aspetto**: idee su Home, album, ere, ricordi di ascolto, gesti, vetro.

Ognuno porta 5 idee creative ma utili, mai viste in altri lettori, in meno di 300 parole: cosa fa, perché piace, file da toccare, rischio.

Ci sono già, quindi non riproporle: barra che si scorre col dito, carta di vetro tenendo premuto un album, note del tracker, album mai usciti, ricerca negli album, stessa frase tra le versioni, widget Scegli, Ere e Testo grande, foto come indizio del periodo.
Già pensate e mai fatte, si possono scegliere: testo di famiglia, bozza a orecchio, disco com'era, storia della canzone, solo la voce, scaletta a minuti, luce sui bassi.

Scrivi subito le 10 idee in `idee-notte.md`, dalla migliore alla peggiore, e fai un commit.

## Passo 2: le prime due
Scrivi il codice delle due idee migliori a rischio basso, una alla volta. Poche righe, file nuovi dove si può. Rileggi il tuo codice cercando errori, poi un commit per ognuna.

## Passo 3: fine
In `idee-notte.md` aggiungi: cosa è fatto, cosa no, cosa va provato sul telefono. Scrivi chiaro che non è stato compilato. Commit. Poi un solo `git push origin idee-notte`. Se chiede l'accesso o non va, lascia stare: i commit restano qui.
Poi fermati. Non cominciare altro.
