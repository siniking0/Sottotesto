# UNR #rr

Lettore musicale per iPhone (iOS 16 o successivo), senza pubblicita'. Mostra sotto la canzone il testo salvato nel file, a tempo o semplice.

## Creare l'IPA dal PC, senza Mac

1. Crea un repository su github.com e carica tutto il contenuto di questa cartella, compresa `.github`.
2. Apri la pagina **Releases**: ogni versione (V1, V2, V3...) ha le sue note e il suo file, per esempio `UNR-V5.ipa`.
3. Scarica l'ultima.
4. Installala con Sideloadly o AltStore. Con un Apple ID gratuito va rinnovata ogni 7 giorni.

Per aggiornare l'app reinstallala sopra quella esistente: se la elimini, elimini anche la musica copiata dentro.

## Mettere la musica

Nell'app: **Gestione > Importa cartella**. Oppure copia le cartelle in **File > iPhone > UNR #rr** e tocca **Aggiorna la raccolta**.

## Pubblicare una versione nuova

Metti il numero in `project.yml` (V6 = `6.0`, in tutti e due i punti) e scrivi le note in `versioni/V6.md` con Aggiunto, Modificato e Tolto. Per una correzione piccola si usa una patch: `6.1`, con le note in `versioni/V6.1.md`. Appena la compilazione riesce, la versione compare da sola nelle Releases.
