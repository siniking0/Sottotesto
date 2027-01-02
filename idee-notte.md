# Idee nuove per UNR

Ramo `idee-notte`. Dalla migliore alla peggiore. "Rischio" vuol dire: quanto è facile che rompa qualcosa che oggi funziona.

| # | Idea | Cosa fa | Perché piace | File | Rischio |
|---|---|---|---|---|---|
| 1 | Riparti dalla frase | Dopo una chiamata o una pausa lunga, si riparte dall'inizio della riga cantata (solo con testo a tempo) | Non rientri a metà parola | `Player.swift` | basso |
| 2 | Buonanotte a fine frase | Il timer scaduto aspetta la fine della riga, poi si ferma | La musica non si tronca a metà barra | `Player.swift` | basso |
| 3 | Scaletta a minuti | Scrivi "18 minuti" e prepara canzoni intere che finiscono quasi a quel tempo | Il tragitto finisce insieme all'ultima canzone | nuovo `Scaletta.swift`, `Home.swift` | basso |
| 4 | Storia della canzone | Primo ascolto, giorni in cui è tornata, versioni in ordine di data | Capisci come è cambiata e quando ti ha preso | nuovo `Storia.swift`, `Stats.swift`, `Versions.swift` | basso, date o testi possono mancare |
| 5 | Rifai quel giorno | Una scheda rimette in fila le canzoni ascoltate in un giorno preciso | È un ricordo tuo | nuovo `ThatDay.swift`, `Home.swift`, `Stats.swift` | basso |
| 6 | Cielo dell'era | Nella pagina dell'era ogni canzone è una stella, accesa se l'hai ascoltata | Esplorare diventa completare una costellazione | nuovo `EraSky.swift`, `Home.swift` | basso |
| 7 | Vetro appannato | Le canzoni che non senti da settimane hanno la copertina appannata: strofini e parte | Ritrovarle diventa un gesto | nuovo `Fog.swift`, `Home.swift`, `Stats.swift` | basso |
| 8 | Duello alla cieca | Passi tra due versioni nello stesso punto senza nomi, scegli, poi scopri | Capisci quale preferisci davvero | nuovo `Duello.swift`, `Versions.swift` | medio: copertina e blocco schermo possono svelarla |
| 9 | Luce sui bassi | Il lettore si illumina un poco sui colpi di basso | La schermata si muove con la canzone | `PlayerView.swift`, `Energy.swift` | medio: batteria e scatti |
| 10 | Pizzica le ere | Stringendo due dita in Home le ere diventano montagne, alte quanto le hai ascoltate | Vedi i tuoi gusti in un colpo | nuovo `EraPeaks.swift`, `Home.swift` | medio: il gesto può disturbare lo scorrimento |

Le idee 4, 5 e 7 rendono di più tra qualche settimana, quando ci saranno più ascolti registrati.

## Cosa è fatto

**Il codice non è stato compilato né provato:** su Windows non si può.

1. **Riparti dalla frase** (`Sources/Player.swift`). Premendo play dopo più di 30 secondi di pausa, o dopo una chiamata che fa ripartire la musica, torni all'inizio della riga. Non succede se hai spostato tu il punto, se il testo non è a tempo, se la riga è iniziata da più di 10 secondi o se intanto l'app è stata chiusa.
2. **Buonanotte a fine frase** (`Sources/Player.swift`). Se il timer scade mentre si canta, la musica arriva fino alla riga dopo (al massimo 12 secondi in più). Il volume scende negli ultimi 10 secondi, come prima. Senza testo a tempo fa come prima.

## Cosa non è fatto

Le idee dalla 3 alla 10.

## Da provare sul telefono

- Che il ramo compili.
- Pausa di un minuto a metà di una riga, poi play: dall'app, dal blocco schermo e dal widget.
- Una chiamata mentre suona, e una pausa seguita da uno spostamento a mano: nel secondo caso deve restare dove l'hai messo.
- Timer di 15 minuti a schermo bloccato, con e senza testo a tempo.
- Nei secondi in più il contatore accanto alla luna risale: guarda se dà fastidio.
- Con il volume che scende, la fine della riga si sente poco: dimmi se preferisci una sfumata più corta.

## Scelte fatte da sole

- Le due idee scelte sono le prime due: poche righe, rischio basso, nessun dato salvato in più.
- La firma dei commit è `Claude`, come i commit già presenti: git su questo computer non ha un nome, e non ho cambiato le impostazioni.
- I commit hanno `[skip ci]`, come quello delle istruzioni: caricando il ramo GitHub non compila da solo.
- La guardia sul limite si attiva all'avvio di Claude Code, e la sessione era partita su un altro ramo: l'ho lanciata a mano tra un passo e l'altro e non ha mai fermato niente.
