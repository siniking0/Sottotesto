# Canzoni finte (un tono) con testi inventati, solo per le schermate di prova.
import math, os, struct, subprocess, sys, wave
out = sys.argv[1]
# Titoli e durate del tracker, audio finto: servono a provare periodi, dischi e crediti.
albums = {
    "2 Alivë": [("Poppin", 167), ("Outsidë", 230), ("Rollin", 216), ("Jump", 192), ("Luh gëek", 175), ("Kant dië", 161)],
    "2093": [("keep pushin [V2]", 166), ("Psycho CEO [V3]", 225), ("Breathe", 170)],
    "LYFESTYLE": [("STFU", 104), ("SPEEDBALL", 137), ("NEW HIGH", 161)],
    "Altre": [("Demo inventata", 70), ("Yeat - Live Dis Lyfe (BASS BOOSTED)", 137), ("Bozza senza testo", 65)],
}
lines = ["Questa e' una riga di prova", "Il testo scorre insieme alla musica", "La riga giusta si accende",
         "Tocchi una frase e parte da li'", "Niente siti da aprire", "Niente pubblicita' ogni cinque minuti",
         "Solo la canzone e le parole", "E il colore lo scegli tu"] * 3
for n, (album, songs) in enumerate(albums.items()):
    os.makedirs(f"{out}/{album}", exist_ok=True)
    for k, (t, sec) in enumerate(songs):
        rate = 8000
        w = wave.open("t.wav", "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes(b"".join(struct.pack("<h", int(2000 * math.sin(i * 0.2))) for i in range(sec * rate))); w.close()
        base = f"{out}/{album}/{t}"
        subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "t.wav", base + ".m4a"], check=True)
        if "senza" in t: continue
        with open(base + ".lrc", "w") as f:
            for i, l in enumerate(lines):
                f.write((f"[00:{(i*3)%60:02d}.00] " if i * 3 < 60 else f"[01:{(i*3)%60:02d}.00] ") + l + "\n")

# Cartella collegata di prova: una canzone nuova e una copia di una che c'e' gia'.
import shutil
c = os.path.join(os.path.dirname(out.rstrip("/")), "Library/Caches/UNR"); os.makedirs(c, exist_ok=True)
shutil.copy(f"{out}/2093/Breathe.m4a", c + "/copia.m4a")
w = wave.open("t.wav", "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000)
w.writeframes(b"".join(struct.pack("<h", int(2000 * math.sin(i * 0.3))) for i in range(156 * 8000))); w.close()
subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "t.wav", c + "/1093 [V3].m4a"], check=True)

# Cartella preparata dal PC.
def nota(p, sec, f):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    w = wave.open("t.wav", "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000)
    w.writeframes(b"".join(struct.pack("<h", int(2000 * math.sin(i * f))) for i in range(sec * 8000))); w.close()
    subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "t.wav", p], check=True)
U = out + "/UNR Released/"
nota(U + "2 Alivë/01 Poppin.m4a", 167, .11); nota(U + "2 Alivë/13 Taliban.m4a", 178, .12); nota(U + "DANGEROUS SUMMER/02 LOCO [V1] (CD).m4a", 152, .13)
nota(U + "SoundCloud e altro/US.m4a", 156, .14); nota(U + "SoundCloud e altro/corona virus.m4a", 205, .15); nota(U + "Collaborazioni/Kankan - Attack.m4a", 148, .16); nota(U + "Da controllare/z06.m4a", 172, .17)
open(U + "_sigle.txt", "w").write("DANGEROUS SUMMER/02 LOCO [V1] (CD).m4a|CD\\nSoundCloud e altro/US.m4a|SC\\n2 Alivë/01 Poppin.m4a|\\n")
open(U + "_released.txt", "w").write("Jump.m4a\nRollin.m4a\n")
