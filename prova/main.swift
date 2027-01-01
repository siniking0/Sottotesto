import Foundation
func u(_ s: String) -> URL { URL(fileURLWithPath: "prova/" + s) }
func h(_ s: String) -> String { AudioData.span(u(s)).flatMap { AudioData.hash(u(s), $0) } ?? "nil-" + s }
print("AUDIO mp3 uguali", h("a1.mp3") == h("a2.mp3"), "m4a uguali", h("b1.m4a") == h("b2.m4a"), "wav uguali", h("d1.wav") == h("d2.wav"), "diversi", h("a1.mp3") != h("c1.mp3"))
let p = Periods.parse(try! Data(contentsOf: URL(fileURLWithPath: "Resources/periodi.json")))!
var ok = 0, dates = 0, none = 0, n = 0
let start = Date()
// Ogni 5 voci del tracker: titolo sporcato come nei file veri, album sconosciuto.
for i in stride(from: 0, to: p.entries.count, by: 5) {
    let e = p.entries[i]
    guard e.s > 0 else { continue }
    n += 1
    let r = p.place(title: "Yeat - " + e.a[e.a.count - 1] + " (prod. xyz) [Unreleased]", file: "x", duration: e.s + 0.4, album: "boh")
    let want = p.groups.first { $0.eras.contains(e.e) }!.name
    if r == nil { none += 1 } else if r!.period == want { ok += 1; if (r!.date ?? "") == e.d { dates += 1 } }
}
print("PERIODI giusti", ok, "date", dates, "nessuno", none, "su", n, "secondi", Date().timeIntervalSince(start))
let k = p.place(title: "✨ Gravëlroad [V2]", file: "x", duration: 162.3, album: "LYFESTYLE [V2]")
print("ALBUM NOTO", k?.period ?? "-", k?.era ?? "-", "IGNOTO", p.place(title: "Titolo inventato zzz", file: "x", duration: 111, album: "boh")?.period ?? "nil")

// Stessa frase in un'altra versione.
func r(_ l: [(Double, String)]) -> [Match.Row] { l.map { .init(t: $0.0, s: $0.1) } }
let v1 = r([(10, "apro la porta piano"), (14, "vedo la luce fuori"), (18, "torno a casa"), (22, "torno a casa ancora"), (40, "seconda strofa qui"), (44, "piove sopra il tetto"), (48, "torno a casa"), (52, "torno a casa ancora")])
let v2 = r([(5, "Apro la porta, piano"), (9, "vedo la luce fuori"), (13, "Torno a casa"), (17, "torno a casa ancora"), (30, "piove sopra il tetto!"), (34, "torno a casa"), (38, "torno a casa ancora"), (60, "finale nuovo")])
func near(_ a: Double?, _ b: Double) -> Bool { abs((a ?? -99) - b) < 0.01 }
let good = [near(Match.point(15, from: v1, length: 60, to: v2, other: 70), 10), near(Match.point(49, from: v1, length: 60, to: v2, other: 70), 35),
            near(Match.point(19, from: v1, length: 60, to: v2, other: 70), 14), Match.point(41, from: v1, length: 60, to: v2, other: 70) == nil,
            near(Match.point(41, from: v1, length: 60, to: v2, other: 60.5), 41), near(Match.point(8, from: v1, length: 60, to: v2, other: 70), 3),
            near(Match.point(30, from: [], length: 60, to: v2, other: 60), 30), Match.point(30, from: [], length: 60, to: v2, other: 90) == nil]
print("STESSA FRASE", good)
if good.contains(false) { exit(1) }

// Note del tracker: righe inventate, con virgolette e a capo nelle caselle.
let foglio = "Titolo,,,\n\"Rec. Era\n(x)\",Name,\"Notes (Join)\",Track Length\nLyfëstyle [V1],\"Prova Uno [V2]\n(feat. X)\n(Altro nome, Terzo)\",\"OG Filename: prova uno_1\nTrack 1 on Luh Leakyz Vol. 1. Said \"\"ciao\"\" live. This leaked in May. Done, ok.\",2:44\n4L,Vuota,,1:00\n"
let rr = NotesData.rows(Data(foglio.utf8), released: true), st = NotesData.story(rr.first?.t ?? "")
let notes = [rr.count == 1, rr.first?.k == ["provauno", "altronome", "terzo"], rr.first?.v == "V2", rr.first?.s == 164, rr.first?.e == "Lyfëstyle [V1]", st.file == "prova uno_1",
             st.text == "Track 1 on Luh Leakyz Vol. 1. Said \"ciao\" live. Done, ok.",
             NotesData.pick(rr, seconds: 165, released: true, version: nil, disc: "Luh Leakyz Vol. 1", era: nil) != nil, NotesData.pick(rr, seconds: 120, released: true, version: nil, disc: nil, era: nil) == nil]
print("NOTE", notes, st.text)
if notes.contains(false) { exit(1) }
