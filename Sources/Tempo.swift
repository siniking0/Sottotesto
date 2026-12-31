import SwiftUI

/// Le due reti che servono: si scaricano una volta e restano sul telefono.
enum TempoFiles {
    static let list = [("sillabe-1.onnx", 131_652_171), ("voce-1.onnx", 66_762_775)]
    static var folder: URL {
        var d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Reti", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? d.setResourceValues(v)
        return d
    }
    static func url(_ n: String) -> URL { folder.appendingPathComponent(n) }
    static func has(_ x: (String, Int)) -> Bool { ((try? FileManager.default.attributesOfItem(atPath: url(x.0).path))?[.size] as? Int) == x.1 }
    static var ready: Bool { list.allSatisfy(has) }

    static func download(_ tell: @escaping @MainActor (Double) -> Void) async throws {
        let all = Double(list.map(\.1).reduce(0, +))
        var before = 0.0
        for x in list {
            if !has(x) {
                let from = URL(string: "https://github.com/siniking0/Sottotesto/releases/download/modelli/" + x.0)!
                let base = before
                let w = Watcher { n in Task { @MainActor in tell((base + Double(n)) / all) } }
                let (tmp, r) = try await URLSession.shared.download(from: from, delegate: w)
                guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                try? FileManager.default.removeItem(at: url(x.0))
                try FileManager.default.moveItem(at: tmp, to: url(x.0))
                guard has(x) else { try? FileManager.default.removeItem(at: url(x.0)); throw URLError(.cannotDecodeContentData) }
            }
            before += Double(x.1)
            await tell(before / all)
        }
    }

    private final class Watcher: NSObject, URLSessionTaskDelegate {
        let tell: (Int64) -> Void
        private var seen: NSKeyValueObservation?
        init(_ t: @escaping (Int64) -> Void) { tell = t }
        func urlSession(_ s: URLSession, didCreateTask t: URLSessionTask) {
            seen = t.observe(\.countOfBytesReceived) { [tell] t, _ in tell(t.countOfBytesReceived) }
        }
    }
}

/// Mette a tempo i testi della raccolta, una canzone alla volta. Le parole non cambiano: cambia solo quando si accendono.
@MainActor
final class TempoHunt: ObservableObject {
    static let shared = TempoHunt()
    /// In testa ai testi messi a tempo qui.
    nonisolated static let tag = "[re:tempo dalla voce]"

    enum Result: String { case done, fine, wrong }

    @Published private(set) var running = false
    @Published private(set) var loading: Double?
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    @Published private(set) var tally: [Result: Int] = [:]
    @Published private(set) var title = ""
    @Published private(set) var stage = ""
    @Published private(set) var note = ""
    @Published private(set) var busyID: String?
    /// Canzone -> com'e' andata. Si azzera quando il testo cambia.
    @Published private(set) var results = UserDefaults.standard.dictionary(forKey: "testiTempo") as? [String: String] ?? [:]
    private var task: Task<Void, Never>?
    private var engine: TempoEngine?
    weak var player: Player?

    func result(_ s: Song) -> Result? { results[s.id].flatMap { Result(rawValue: $0) } }
    func reset(_ id: String) { if results.removeValue(forKey: id) != nil { save() } }
    private func save() { UserDefaults.standard.set(results, forKey: "testiTempo") }

    /// Prima quelle senza tempi, poi il controllo di quelle che i tempi li hanno gia'.
    func pending(_ library: Library, check: Bool) -> [Song] {
        library.songs.filter { $0.lyrics == (check ? 2 : 1) && results[$0.id] == nil }
    }
    func failed(_ library: Library) -> [Song] { library.songs.filter { $0.lyrics > 0 && results[$0.id] == Result.wrong.rawValue } }

    func start(_ library: Library, _ songs: [Song]) {
        guard !running, !songs.isEmpty else { return }
        running = true; done = 0; total = songs.count; tally = [:]; note = ""; title = ""; stage = ""
        UserDefaults.standard.set(true, forKey: "tempoAcceso")
        task = Task {
            await work(songs, library)
            engine = nil
            running = false; loading = nil; busyID = nil
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    /// Riprende da sola solo se l'avevi avviata tu e non l'hai fermata.
    func auto(_ library: Library) {
        guard UserDefaults.standard.bool(forKey: "tempoAcceso"), TempoFiles.ready, !library.busy else { return }
        let l = pending(library, check: false) + (UserDefaults.standard.bool(forKey: "tempoTutte") ? pending(library, check: true) : [])
        start(library, l)
    }

    func stop() { UserDefaults.standard.set(false, forKey: "tempoAcceso"); task?.cancel() }

    private func work(_ songs: [Song], _ library: Library) async {
        do {
            if !TempoFiles.ready {
                loading = 0
                try await TempoFiles.download { [weak self] in self?.loading = $0 }
                loading = nil
            }
            if engine == nil {
                let a = TempoFiles.url(TempoFiles.list[0].0).path, b = TempoFiles.url(TempoFiles.list[1].0).path
                engine = try await Task.detached(priority: .userInitiated) { try TempoEngine(syllables: a, voice: b) }.value
            }
        } catch {
            note = Task.isCancelled ? "Fermata." : "Non riesco a scaricare quello che serve. Controlla la rete e riprova."
            return
        }
        var left = songs
        while !left.isEmpty {
            if Task.isCancelled { note = "Fermata. Riprende da qui."; return }
            // iOS chiude le app che lavorano troppo in secondo piano: si aspetta che torni davanti.
            while UIApplication.shared.applicationState != .active || ProcessInfo.processInfo.thermalState == .critical {
                stage = "In pausa"
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if Task.isCancelled { note = "Fermata. Riprende da qui."; return }
            }
            if ProcessInfo.processInfo.thermalState == .serious { stage = "Il telefono è caldo: vado piano"; try? await Task.sleep(nanoseconds: 20_000_000_000) }
            UIApplication.shared.isIdleTimerDisabled = true
            // Quella che stai ascoltando passa davanti.
            let i = left.firstIndex { $0.id == player?.current?.id } ?? 0
            let s = left.remove(at: i)
            title = s.title; stage = "Ascolto"; busyID = s.id
            do {
                let r = try await one(s, library)
                results[s.id] = r.rawValue
                tally[r, default: 0] += 1
                save()
            } catch {
                if Task.isCancelled { note = "Fermata. Riprende da qui."; return }
                results[s.id] = Result.wrong.rawValue
                tally[.wrong, default: 0] += 1
                save()
            }
            done += 1
        }
        title = ""
        note = songs.count == 1 ? sentence(tally.first?.key ?? .wrong)
            : "Finita: \(tally[.done] ?? 0) messe a tempo, \(tally[.fine] ?? 0) già giuste, \(tally[.wrong] ?? 0) non riuscite."
    }

    func sentence(_ r: Result) -> String {
        switch r {
        case .done: return "Fatto: il testo segue la voce."
        case .fine: return "Il testo era già a tempo."
        case .wrong: return "Non riuscito: il testo non corrisponde a quello che si sente. Non l'ho cambiato."
        }
    }

    private func one(_ s: Song, _ library: Library) async throws -> Result {
        guard let e = engine else { return .wrong }
        let doc = await LyricsStore.load(id: s.id, url: s.url)
        let old = doc.raw.hasPrefix(TempoHunt.tag) ? doc : doc.shifted(player?.shift(s.id) ?? 0)
        let lines = old.lines.filter { !TempoEngine.words($0.text).isEmpty }
        guard lines.count >= 2 else { return .wrong }
        let flag = Flag(), texts = lines.map(\.text), url = s.url
        let out = try await withTaskCancellationHandler {
            try await Task.detached(priority: .utility) {
                try e.align(url, lines: texts, stop: { flag.on }) { [weak self] _ in Task { @MainActor in self?.stage = "La base copre la voce: la separo" } }
            }.value
        } onCancel: { flag.on = true }
        try Task.checkCancellation()
        guard out.good >= TempoEngine.enough else { return .wrong }
        let rows = TempoHunt.times(out.rows)
        if old.isSynced, TempoHunt.close(lines.map { $0.time ?? 0 }, rows) { return .fine }
        // I tempi che c'erano si cambiano solo se si e' sentito bene.
        if old.isSynced, out.good < 0.55 { return .fine }
        guard let now = library.songs.first(where: { $0.id == s.id }), await LyricsStore.load(id: s.id, url: s.url).raw == doc.raw else { return .wrong }
        LyricsStore.keep(doc.raw, for: s.id)
        try library.setLyrics(TempoHunt.write(texts, rows, out.rows), for: now)
        if player?.current?.id == s.id { player?.reloadLyrics() }
        return .done
    }

    private final class Flag: @unchecked Sendable { var on = false }

    /// La riga si accende un attimo prima della voce, come nei testi a tempo gia' pronti. Le righe che non si sentono stanno in mezzo alle vicine.
    nonisolated static func times(_ r: [TempoEngine.Row?]) -> [Double] {
        var t = r.map { x in x.map { max(0, $0.start - 0.3) } }
        for i in t.indices where t[i] == nil {
            let a = i > 0 ? t[i - 1]! : 0
            t[i] = t[i...].compactMap { $0 }.first.map { min($0, a + 0.5) } ?? a + 0.5
        }
        var out = t.map { $0! }
        for i in out.indices.dropFirst() { out[i] = max(out[i], out[i - 1] + 0.05) }
        return out
    }

    /// Tre righe su quattro entro un secondo: i tempi che c'erano vanno bene.
    nonisolated static func close(_ a: [Double], _ b: [Double]) -> Bool {
        Double(zip(a, b).filter { abs($0 - $1) <= 1 }.count) >= Double(b.count) * 0.75
    }

    nonisolated static func write(_ lines: [String], _ t: [Double], _ r: [TempoEngine.Row?]) -> String {
        func stamp(_ s: Double) -> String { let c = Int((s * 100).rounded()); return String(format: "[%02d:%02d.%02d]", c / 6000, c / 100 % 60, c % 100) }
        var out = [tag]
        for i in lines.indices {
            out.append(stamp(t[i]) + " " + lines[i])
            // Nelle parti senza voce la riga si spegne.
            if let e = r[i]?.end, i + 1 < t.count, t[i + 1] - e > 7 { out.append(stamp(e + 0.8)) }
        }
        return out.joined(separator: "\n")
    }

    func undo(_ s: Song, _ library: Library) {
        guard let t = LyricsStore.kept(s.id) else { return }
        try? library.setLyrics(t, for: s)
        results[s.id] = Result.fine.rawValue; save()
        player?.reloadLyrics()
        note = "Rimesso com'era."
    }

    #if DEBUG
    /// Prova vera sul simulatore: parlato libero con sopra una base finta.
    func selfTest(_ library: Library) async -> String {
        let text: [String] = ["God, as a direct consequence of the sin which man thus punished", "had given her a lovely child", "whose place was on that same dishonored bosom", "to connect her parent for ever with the race and descent of mortals", "and to be finally a blessed soul in heaven", "After early nightfall the yellow lamps would light up", "here and there the squalid quarter of the brothels", "God, as a direct consequence of the sin which man thus punished", "had given her a lovely child"]
        let want = [4.4, 8.32, 10.32, 13.2, 17.6, 27.2, 30.08, 36.72, 40.64]
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tempo.m4a")
        let log = u.deletingLastPathComponent().appendingPathComponent("esito.txt")
        var told = ""
        func tell(_ x: String) { told += x + "\n"; try? told.write(to: log, atomically: true, encoding: .utf8) }
        do {
            try await TempoFiles.download { _ in }
            tell("scaricate")
            let a = TempoFiles.url(TempoFiles.list[0].0).path, b = TempoFiles.url(TempoFiles.list[1].0).path
            tell(try await Task.detached { () throws -> String in
                let e = try TempoEngine(syllables: a, voice: b)
                func gap(_ r: [TempoEngine.Row?]) -> String { String(format: "%.2f", zip(r, want).map { abs(($0?.start ?? 99) - $1) }.max() ?? 99) }
                let t0 = Date(), x = try e.align(u, lines: text), t1 = Date()
                let y = try e.align(u, lines: text, force: true), t2 = Date()
                let bad = try e.align(u, lines: ["I just pulled up in a brand new car", "all my money coming in today", "she told me that she never wanna leave", "we been running through the city every night", "hundred thousand on my wrist and it is cold"])
                let d = LyricsDoc.parse(TempoHunt.write(text, TempoHunt.times(x.rows), x.rows))
                return String(format: "diretto: buone %.2f scarto ", x.good) + gap(x.rows) + String(format: " in %.0fs\nseparata: buone %.2f scarto ", t1.timeIntervalSince(t0), y.good) + gap(y.rows) + String(format: " in %.0fs\ntesto sbagliato: buone %.2f", t2.timeIntervalSince(t1), bad.good) + "\nrighe \(d.lines.count) a tempo \(d.isSynced) vuote \(d.lines.filter { $0.text.isEmpty }.count)"
            }.value)
            // Tutto il giro, come dal pulsante.
            if let s = library.songs.first(where: { $0.id.hasSuffix("tempo.m4a") }) {
                try library.setLyrics(text.joined(separator: "\n"), for: s)
                func go() async { start(library, library.songs.filter { $0.id == s.id }); while running { try? await Task.sleep(nanoseconds: 300_000_000) } }
                await go()
                let d = await LyricsStore.load(id: s.id, url: s.url)
                tell("giro: \(note) stato \(library.songs.first { $0.id == s.id }?.lyrics ?? -1) prima riga \(d.lines.first?.time ?? -1)")
                reset(s.id); await go(); tell("di nuovo: \(note)")
                try library.setLyrics(d.raw.replacingOccurrences(of: TempoHunt.tag + "\n", with: "").replacingOccurrences(of: "[00:", with: "[01:"), for: s)
                await go(); let k = await LyricsStore.load(id: s.id, url: s.url)
                tell("tempi sbagliati: \(note) prima riga \(k.lines.first?.time ?? -1)")
            }
        } catch { tell("errore: \(error)") }
        tell("FINE")
        return told
    }
    #endif
}

struct TempoCard: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var hunt = TempoHunt.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let p = hunt.loading {
                ProgressView(value: p)
                Text("Scarico quello che serve, solo la prima volta: \(Int(p * 198)) di 198 MB").font(.footnote).foregroundStyle(.secondary)
                Button("Ferma") { hunt.stop() }.frame(minHeight: 44)
            } else if hunt.running {
                ProgressView(value: Double(hunt.done), total: Double(max(hunt.total, 1)))
                Text("\(hunt.done) di \(hunt.total)").font(.subheadline.monospacedDigit())
                Text(hunt.title).font(.footnote).lineLimit(1)
                Text(hunt.stage).font(.footnote).foregroundStyle(.secondary)
                Text("Messe a tempo \(hunt.tally[.done] ?? 0), già giuste \(hunt.tally[.fine] ?? 0), non riuscite \(hunt.tally[.wrong] ?? 0)").font(.footnote).foregroundStyle(.secondary)
                Button("Ferma") { hunt.stop() }.frame(minHeight: 44)
            } else {
                let a = hunt.pending(library, check: false), b = hunt.pending(library, check: true)
                Button { hunt.start(library, a) } label: { Text("Metti a tempo (\(a.count))").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(a.isEmpty || library.busy)
                Button { UserDefaults.standard.set(true, forKey: "tempoTutte"); hunt.start(library, a + b) } label: { Text("Controlla anche quelle già a tempo (\(b.count))").frame(maxWidth: .infinity) }
                    .glassButton().disabled(b.isEmpty || library.busy)
            }
            if !hunt.note.isEmpty { Text(hunt.note).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 6)
    }
}

/// Nel riquadro del testo: solo questa canzone.
struct TempoButton: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @ObservedObject private var hunt = TempoHunt.shared

    var body: some View {
        if let s = player.current {
            if hunt.busyID == s.id || (hunt.running && hunt.loading != nil) { ProgressView().frame(width: 40, height: 44) } else {
                Menu {
                    Button { hunt.start(library, [s]) } label: { Label("Metti a tempo con la voce", systemImage: "waveform") }.disabled(hunt.running)
                    if player.lyrics.raw.hasPrefix(TempoHunt.tag), LyricsStore.kept(s.id) != nil {
                        Button { hunt.undo(s, library) } label: { Label("Rimetti com'era", systemImage: "arrow.uturn.backward") }
                    }
                } label: { Image(systemName: "waveform").frame(width: 40, height: 44) }.accessibilityLabel("Tempo del testo")
            }
        }
    }
}
