# UNR #rr (Sottotesto): punto della situazione, 31 dicembre 2026

App iPhone personale, SwiftUI iOS 16+, xcodegen. Repo pubblico `siniking0/Sottotesto`. Ramo di lavoro **v11.5**, versione **11.5 (29)**. `main` = ultima pubblicata piu' i dati online.

## Regole fisse
- Si aggiunge sempre alla 11.5, niente versione nuova: sale solo il numero di build (project.yml, due posti). Prima di cambi grossi si copia il ramo (`base-*`, `copia-*`).
- Si pubblica su `main` solo dopo l'ok sul telefono. Le correzioni ai dati vanno online, senza reinstallare.
- Installazione con Sideloadly sopra l'app, stesso Apple ID, **mai eliminare l'app**. Bundle id `it.sottotesto.player`, non si cambia.
- Nel repo pubblico: niente testi delle canzoni, niente foto di Yeat, niente collegamenti ai file. Nell'app niente tasti o automatismi per scaricare i leak.
- File IPA con nome diverso a ogni build. Risposte in italiano, brevi, parole semplici: spesso si parla a voce.

## Come si compila
- Push su `v11.5` -> "Crea IPA" (.github/workflows/build.yml) e "Schermate" (anteprima.yml: gli argomenti di prova sono in `for s in ...`, i casi in App.swift `preview()`). Un push nuovo ferma quello prima.
- Consegna: in prova-ipa.yml si mettono RUN, COMMIT e nome file -> IPA nella release di prova `V11.1-prova`.
- `strumenti/lavoro/st.sh <sha>` stato, `aspetta.sh <sha>` attesa ed errori, `foto.py <log> <png>` schermate dal log.
- ONNX Runtime 1.20.0 arriva da NuGet con `strumenti/libreria.sh`. Le reti stanno nella release `modelli` (sillabe-1.onnx, voce-2.onnx).
- Codemagic: collegato, `codemagic.yaml` pronto. Prima build lanciata a mano dal ramo main il 31/12, esito non visto. Da controllare la scheda Webhooks: finora non parte da sola ai push.

## Fatto nella 11.5
Vedi `versioni/V11.5.md`. Ultime cose, build 28 e 29:
- **Testi a tempo dalla voce**: `Tempo.swift` (giro, file, schede), `TempoEngine.swift` (audio, mel, Viterbi, separazione), `Rete/` (C verso ONNX Runtime). Esame su 14 canzoni gia' a tempo: 96% delle righe entro 1 s. Quota di righe buone: testo giusto da 0,49, sbagliato fino a 0,17; soglia 0,45. Le prove in Python sono in `strumenti/lavoro/`.
- La 28 si chiudeva per la memoria (oltre 2 GB nella separazione). Nella 29 pezzi da 64 frame, una rete alla volta: 415 MB nel simulatore.
- Giro veloce per tutte; quelle con la voce coperta a parte; pausa se il telefono scalda o l'app non e' davanti.
- Album dal lettore, Home con anno e canzoni ufficiali, copertine mancanti (`SongCovers.swift` + `online/copertine.json` da `strumenti/copertine.py`), Viaggio con pagine degli anni e due ordini di data.

## Da fare
1. Esito della 29 sul telefono: Birthday va a tempo? l'app resta aperta? scalda? Poi il giro su tutte.
2. Con l'ok: 11.5 su `main`.
3. Canzoni senza testo: circa 450 sul PC. L'allineamento non le risolve, serve un testo.
4. SideStore, in corso: installato da iloader; LocalDevVPN non trovata sull'App Store, si usa WireGuard con SideStore.conf; login fermo sull'errore CFNetwork -1004. Appena spento "On-device Anisette": da riprovare il login. Fino al 7 gennaio basta l'installazione con Sideloadly.
5. Rimandati: riga intera del tracker dalle News; Viaggio con la roccia (prototipo tenuto da parte, non nell'app).
