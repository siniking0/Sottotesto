# Canzoni finte (un tono) con testi inventati, solo per le schermate di prova.
import math, os, struct, subprocess, sys, wave
out = sys.argv[1]
albums = {
    "Album di prova A": ["Notte in centro", "Luci basse", "Ultimo piano", "Senza rete"],
    "Album di prova B": ["Giri a vuoto", "Fuori orario", "Asfalto"],
    "Altre": ["Demo 07", "Bozza senza testo"],
}
lines = ["Questa e' una riga di prova", "Il testo scorre insieme alla musica", "La riga giusta si accende",
         "Tocchi una frase e parte da li'", "Niente siti da aprire", "Niente pubblicita' ogni cinque minuti",
         "Solo la canzone e le parole", "E il colore lo scegli tu"] * 3
for n, (album, songs) in enumerate(albums.items()):
    os.makedirs(f"{out}/{album}", exist_ok=True)
    for k, t in enumerate(songs):
        sec, rate = 95 + 11 * k + 7 * n, 8000
        w = wave.open("t.wav", "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes(b"".join(struct.pack("<h", int(2000 * math.sin(i * 0.2))) for i in range(sec * rate))); w.close()
        base = f"{out}/{album}/{t}"
        subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "t.wav", base + ".m4a"], check=True)
        if "senza" in t: continue
        with open(base + ".lrc", "w") as f:
            for i, l in enumerate(lines):
                f.write((f"[00:{(i*3)%60:02d}.00] " if i * 3 < 60 else f"[01:{(i*3)%60:02d}.00] ") + l + "\n")
