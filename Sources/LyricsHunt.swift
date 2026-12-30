import SwiftUI

/// Cerca i testi per tutta la raccolta: quelli che mancano, e quelli a tempo per chi ha solo il testo semplice.
/// Va avanti anche cambiando pagina e riprende da dove era arrivata.
@MainActor
final class LyricsHunt: ObservableObject {
    static let shared = LyricsHunt()

    @Published private(set) var running = false
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    @Published private(set) var timed = 0
    @Published private(set) var plain = 0
    @Published private(set) var note = ""
    private var task: Task<Void, Never>?
    /// Nome del file -> quando l'ho cercata: le non trovate si riprovano dopo una settimana.
    private var tried: [String: Double] = (UserDefaults.standard.dictionary(forKey: "testiCercati") as? [String: Double]) ?? [:]

    func pending(_ library: Library, all: Bool = false) -> [Song] {
        let mine = HandMade.ids, old = Date().timeIntervalSince1970 - 7 * 86400
        return library.songs.filter { s in
            let k = Fixes.key(s.id)
            guard s.lyrics < 2, s.duration > 20 || s.duration == 0, !mine.contains(k) else { return false }
            return all || (tried[k] ?? 0) < old
        }
    }

    func start(_ library: Library, all: Bool = false) {
        guard !running, !library.busy else { return }
        let list = pending(library, all: all)
        guard !list.isEmpty else { note = "Ho già cercato tutto. Le non trovate le riprovo fra una settimana."; return }
        running = true
        done = 0; timed = 0; plain = 0; total = list.count; note = ""
        task = Task { await work(list, library); running = false }
    }

    /// All'apertura parte da sola, se non l'hai fermata tu.
    func auto(_ library: Library) {
        guard !UserDefaults.standard.bool(forKey: "testiFermi"), !pending(library).isEmpty else { return }
        start(library)
    }

    /// Si ferma un momento, senza ricordarselo.
    func pause() { task?.cancel() }

    func stop() { UserDefaults.standard.set(true, forKey: "testiFermi"); task?.cancel() }

    private func work(_ list: [Song], _ library: Library) async {
        // Stessa canzone, stessa durata, un altro file: il testo a tempo c'e' gia' in casa.
        let ready = Dictionary(grouping: library.songs.filter { $0.lyrics == 2 }, by: { TextTools.key(TextTools.cleanTitle($0.title)) })
        var fails = 0
        for s in list {
            if Task.isCancelled { note = "Fermata. Riprende da qui."; break }
            let k = TextTools.key(TextTools.cleanTitle(s.title))
            var text: String?
            if k.count > 1, let twin = ready[k]?.first(where: { $0.id != s.id && abs($0.duration - s.duration) <= 1 }) {
                text = await LyricsStore.load(id: twin.id, url: twin.url).raw
            }
            var asked = false
            if (text ?? "").isEmpty {
                do {
                    asked = true
                    text = try await OnlineLyrics.find(title: s.title, artist: s.artist, duration: s.duration, other: s.names ?? [], otherVersion: s.lyrics == 0)
                    fails = 0
                } catch {
                    if Task.isCancelled { note = "Fermata. Riprende da qui."; break }
                    fails += 1
                    if fails >= 4 { note = "La connessione non va. Riprende da qui quando torna."; break }
                    try? await Task.sleep(nanoseconds: 8_000_000_000)
                    continue
                }
            }
            tried[Fixes.key(s.id)] = Date().timeIntervalSince1970
            if let t = text, let now = library.songs.first(where: { $0.id == s.id }), !HandMade.ids.contains(Fixes.key(s.id)) {
                let sync = LyricsDoc.parse(t).isSynced
                // Un testo semplice si cambia solo con uno a tempo.
                if sync || now.lyrics == 0, (try? library.setLyrics(t, for: now)) != nil { if sync { timed += 1 } else { plain += 1 } }
            }
            done += 1
            if done % 10 == 0 { save() }
            if asked { try? await Task.sleep(nanoseconds: 400_000_000) }
        }
        save()
        if note.isEmpty { note = "Finita: \(timed) testi a tempo e \(plain) semplici aggiunti." }
    }

    private func save() { UserDefaults.standard.set(tried, forKey: "testiCercati") }

    #if DEBUG
    /// Prova vera su LRCLIB: mostra solo se il testo c'e' e quante righe ha.
    func check(_ list: [(String, Double)]) async {
        var out: [String] = []
        for (t, d) in list {
            do {
                let x = try await OnlineLyrics.find(title: t, artist: "", duration: d, otherVersion: true)
                let p = LyricsDoc.parse(x ?? "")
                out.append(t + ": " + (p.isEmpty ? "no" : "\(p.isSynced ? "a tempo" : LyricsDoc.isOther(p.raw) ? "altra versione" : "semplice"), \(p.lines.count) righe"))
            } catch { out.append(t + ": errore") }
            note = out.joined(separator: "\n")
        }
    }
    #endif
}

struct LyricsHuntCard: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var hunt = LyricsHunt.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if hunt.running {
                ProgressView(value: Double(hunt.done), total: Double(max(hunt.total, 1)))
                Text("\(hunt.done) di \(hunt.total)").font(.subheadline.monospacedDigit())
                Text("Trovati: \(hunt.timed) a tempo, \(hunt.plain) semplici").font(.footnote).foregroundStyle(.secondary)
                Button("Ferma") { hunt.stop() }.frame(minHeight: 44)
            } else {
                let n = hunt.pending(library).count, all = hunt.pending(library, all: true).count
                Button { UserDefaults.standard.set(false, forKey: "testiFermi"); hunt.start(library, all: n == 0) } label: {
                    Text(n == 0 ? "Riprova tutte (\(all))" : "Cerca i testi (\(n))").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(all == 0 || library.busy)
            }
            if !hunt.note.isEmpty { Text(hunt.note).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 6)
    }
}
