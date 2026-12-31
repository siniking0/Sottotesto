# Idee per la 11.5: resoconto

Ramo `idee-claude-code`, copiato da `v11.5` (commit `0a9680c`) il 31 dicembre 2026.

## A che punto è

**Il codice non è ancora stato compilato e le schermate non ci sono ancora.** Per tutte e due le cose servono i Mac di GitHub, e il ramo non è ancora stato caricato lì. Prima di fidarsi di una modifica bisogna che il ramo compili e che venga provata sul telefono.

- `main` e `v11.5` non sono stati toccati. Niente è stato unito.
- Bundle id e numero di versione sono uguali.
- Quattro subagenti hanno studiato l'app: interfaccia, prestazioni, testi a tempo, funzioni nuove. Un controllore rilegge le modifiche, e gli errori che ha trovato finora sono stati corretti.
- Tutte le idee funzionano offline. Nessuna scarica qualcosa di nuovo.

"Rischio" vuol dire: quanto è facile che rompa qualcosa che oggi funziona.

## Idee già scritte, dalla più utile

### 1. Il testo resta sulla canzone giusta
- **Cosa:** Modifica testo, Cerca il testo, Aggiungi a una playlist e Versioni restano sulla canzone che avevi aperto.
- **Perché:** oggi, se la canzone cambia mentre l'editor è aperto, "Salva" scrive sopra al testo di quella nuova.
- **Come:** la canzone si fissa quando apri il foglio. Scegliendo una versione dal lettore, l'elenco che ascoltavi resta.
- **Offline:** sì. **Rischio:** basso. **Commit:** `d02d8b7`, `389e429`

### 2. L'editor non butta via quello che scrivi
- **Cosa:** chiede conferma prima di chiudere, e "Torna al testo di prima" dopo Incolla o Cerca online.
- **Perché:** oggi basta aprire e chiudere "Apri i siti" per perdere le righe scritte.
- **Come:** confronta il testo con quello di partenza e tiene da parte i passaggi. Un testo tolto da te non torna da solo.
- **Offline:** sì. **Rischio:** basso. **Commit:** `e576b8b`, `23c8911`

### 3. Le playlist non perdono canzoni
- **Cosa:** playlist, cuori, segni, testi e scelte seguono la canzone se il file cambia.
- **Perché:** oggi, dopo "Pulisci doppioni" o importando un file più grande della stessa canzone, quella canzone sparisce dalle playlist.
- **Come:** quando il file viene sostituito, spostato o tolto, si aggiorna anche il suo nome dentro playlist e scelte.
- **Offline:** sì. **Rischio:** medio, tocca l'importazione. **Commit:** `c59d971`, `7cc8c66`, `9ccf25d`, `c1003f3`
- **Anche:** i minuti ascoltati seguono la canzone, e un testo scritto da te non viene sostituito dalla ricerca online.

### 4. Copia di sicurezza più completa
- **Cosa:** entrano anche il tipo scelto per ogni playlist, la riga del testo nel lettore, Ripeti, gli esiti dei testi a tempo e il ritocco dei tempi. La copia automatica parte anche se l'app resta aperta per giorni.
- **Perché:** oggi queste scelte si perdono, e la copia di ogni giorno parte solo quando l'app si avvia da zero.
- **Come:** più voci nella copia. Le copie vecchie si aprono ancora.
- **Offline:** sì. **Rischio:** basso. **Commit:** `c9c311f`, `6f563f1`, `90bef11`, `c1003f3`

### 5. Riprendi da dove eri
- **Cosa:** riaprendo l'app trovi l'ultima canzone in pausa, dal minuto in cui eri, con tutto il suo elenco e le canzoni messe in coda.
- **Perché:** oggi, se iOS chiude l'app, la barra in basso è vuota e la coda è persa.
- **Come:** l'app ricorda il minuto. All'apertura non fa partire niente.
- **Offline:** sì. **Rischio:** medio, tocca il punto da cui parte ogni canzone. **Commit:** `4890a92`, `278c26e`, `d596a80`, `cdf76fd`
- **Da provare:** aprire l'app mentre suona un'altra app, che deve continuare; il play del widget ad app chiusa.

### 6. Sillabe divise come le ha imparate la rete
- **Cosa:** la messa a tempo cerca le sillabe che la rete conosce davvero.
- **Perché:** oggi circa una parola su cinque è spezzata in un altro modo. "forever" si cercava come `for+ever`, la rete usa `f+ore+ver`.
- **Prova:** con la rete vera, sull'audio di prova del repo, il punteggio medio passa da -1,83 a -0,22 (0 è perfetto). È parlato, non rap: l'effetto sulle tue canzoni è da misurare.
- **Anche:** "I" da sola e "I'm" si cercano come le scrive la rete. Su una frase di prova letta al computer il punteggio passa da -0,65 a -0,01.
- **Come:** si usa la stessa regola della rete. Le canzoni segnate "voce coperta" o "da rivedere" si riprovano una volta.
- **Offline:** sì. **Rischio:** medio: la soglia 0,45 va ricontrollata sulle 14 canzoni d'esame prima del giro su tutte. **Commit:** `7c46ac6`, `a5df8c6`

### 7. Testi a tempo: gli esiti dicono il vero
- **Cosa:** un errore tecnico, un testo cambiato durante l'ascolto o l'app chiusa in pausa non segnano più la canzone.
- **Perché:** oggi finiscono in "Da rivedere" o in "voce coperta" anche canzoni sane.
- **Come:** quelle non ascoltate fino in fondo restano da fare. Una canzone rovinata va in fondo e non blocca le altre. Se le prime tre danno tutte errore, il giro si ferma e lo dice.
- **Offline:** sì. **Rischio:** basso. **Commit:** `48b8529`, `b35f78b`, `6adf841`, `1e9f8dc`

### 8. Nessuna riga sparisce mettendo a tempo
- **Cosa:** restano anche le righe in altri alfabeti. Quelle che non si sentono si accendono tra le vicine.
- **Perché:** oggi le righe non latine spariscono dal testo, e una prima riga muta si accende subito anche se la voce parte dopo 20 secondi.
- **Offline:** sì. **Rischio:** basso. **Commit:** `0c4ae5e`, `6adf841`
- **Da sapere:** se in un testo a tempo qualche riga non ha il tempo, l'app non lo riscrive e ti chiede di sistemarla.

### 9. La traduzione resta della sua canzone
- **Cosa:** una traduzione arrivata tardi non tocca un'altra canzone, e mettendo a tempo un testo non si perde.
- **Come:** si salva in base alle parole. Le traduzioni vecchie si leggono ancora.
- **Offline:** sì, e serve ritradurre meno. **Rischio:** basso. **Commit:** `870cdd0`

### 10. Timer di spegnimento
- **Cosa:** una luna in alto a sinistra nel lettore: 15, 30, 45, 60 minuti o "A fine canzone". Negli ultimi 10 secondi il volume scende.
- **Offline:** sì. **Rischio:** basso. **Commit:** `6fa6f88`
- **Da provare:** 15 minuti a schermo bloccato.

### 11. Testo in anticipo o in ritardo
- **Cosa:** nel menu dell'onda, sopra al testo, sposti i tempi di 0,2 secondi alla volta, per quella canzone.
- **Perché:** oggi bisogna riscrivere i numeri a mano.
- **Offline:** sì. **Rischio:** basso, il testo salvato non cambia. **Commit:** `db417d8`, `415d4b7`

### 12. Ricerca per produttore, anno ed errori
- **Cosa:** nella lente della Home puoi scrivere un produttore, "2022", tutti e due insieme, o un titolo con un errore.
- **Come:** quello che si trova oggi viene ancora per primo. Gli errori si perdonano solo se non esce niente.
- **Offline:** sì. **Rischio:** basso. **Commit:** `bd49078`
- **Limite:** nel tracker molte canzoni non hanno la data, e cercando l'anno non escono.

### 13. Meno batteria, meno scatti
- **Cosa:** gli ascolti si salvano ogni minuto invece che ogni 15 secondi; versioni, menu delle righe e copertina di chi suona si calcolano una volta sola.
- **Perché:** oggi l'app riscrive tutta la storia degli ascolti mentre suona, e rifà conti pesanti a ogni disegno degli elenchi.
- **Offline:** sì. **Rischio:** basso. **Commit:** `e4b129a`, `92802dc`, `f7d659d`, `3307297`
- **Da sapere:** se l'app si chiude male si può perdere fino a un minuto di conteggio, prima erano 15 secondi. I guadagni sono stime, non misure.

### 14. Meno calore
- **Cosa:** la misura della spinta e il giro dei testi aspettano se il telefono è caldo o in Risparmio energetico.
- **Offline:** sì. **Rischio:** basso. **Commit:** `bd0640f`, `ee662f7`
- **Da sapere:** una canzone chiesta da te va avanti anche in Risparmio energetico.

### 15. Il Viaggio ricorda dove sei
- **Cosa:** anche toccando una canzone dentro un anno, "Riprendi il viaggio" riparte da lì.
- **Offline:** sì. **Rischio:** basso. **Commit:** `53f3dc7`
- **Da sapere:** toccando una canzone nel Viaggio il casuale si spegne, come già fa "Parti da qui".

### 16. File LRC e scorrimento del testo
- **Cosa:** si leggono più tipi di file LRC. L'editor avvisa delle righe senza tempo. Dopo lo scorrimento a mano si torna alla riga giusta.
- **Offline:** sì. **Rischio:** basso. **Commit:** `277567f`, `2a6d3ed`, `58a4cb8`

### 17. Colori di COCOON e 4L leggibili
- **Cosa:** con "Dall'era" lo sfondo si scurisce quanto basta per leggere le scritte bianche.
- **Perché:** il contrasto dei tasti con COCOON era 1,1; calcolato con la modifica è 4,2.
- **Offline:** sì. **Rischio:** basso. **Commit:** `01ad595`
- **Da sapere:** si scuriscono un po' anche Alivë e LYFESTYLE. I pulsanti pieni vanno guardati in una schermata.

## Idee non scritte, dalla più utile

| Idea | Perché | Offline | Rischio | Perché non adesso |
|---|---|---|---|---|
| Liberare la memoria quando l'app va dietro durante i testi a tempo, e tenere la voce in mono | Meno chiusure: a 4 minuti l'audio passerebbe da 169 a 127 MB (conto, non misura) | sì | medio | Tocca la parte che faceva chiudere la 28: meglio una build a parte |
| Numeri detti a parole e cori tra parentesi nei testi a tempo | Oggi "100" si cerca come "one zero zero" | sì | medio | Cambia i punteggi: prima va misurata la numero 6 da sola |
| Riga che si accende troppo presto dopo uno stacco | Può agganciare una parola uguale prima della pausa | sì | medio | Come sopra |
| Volume uniforme tra canzoni | Inediti e ufficiali hanno volumi diversi | sì | medio | Va giudicato a orecchio sulla tua raccolta |
| La mia versione: scegli tu quale mostrare negli elenchi | Oggi decide l'app | sì | basso | Buona candidata per il prossimo giro |
| Cerca una frase nel testo | Spesso ricordi una frase, non il titolo | sì | medio | La prima volta deve aprire tutti i testi |
| Etichette per VoiceOver, tasti da 44 punti, caratteri grandi | Alcuni tasti non dicono se sono accesi | sì | basso o medio | Buona candidata per il prossimo giro |
| Errori visibili e conferme prima di scollegare la cartella | Oggi un file rovinato viene saltato in silenzio | sì | basso | Buona candidata per il prossimo giro |
| Nota personale, elenchi automatici, ascolti per mese | Usano dati che l'app ha già | sì | basso | Gli ascolti ci sono solo dal 29 dicembre: utili tra un mese |
| Foto delle ere: poche in memoria | Oggi restano tutte caricate | sì | medio | Da provare su iOS 16 e 17 |
| Comandi Rapidi | Per esempio: colleghi l'auto e parte una playlist | sì | medio | Non è certo che compaiano con Sideloadly |

**Scartate:** equalizzatore e dissolvenza (andrebbe riscritto il motore audio), velocità (testo e widget fuori tempo), voto a stelle (ci sono già cuori e segni).

## Schermate

Le fa il workflow "Schermate" su questo ramo, senza rete: canzoni e testi sono inventati, e non ci sono foto né copertine. Finiscono in `resoconto/prima` (il codice della V11.5) e `resoconto/dopo` (questo ramo). **Non sono ancora state fatte.**
