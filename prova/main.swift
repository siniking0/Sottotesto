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
