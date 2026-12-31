import SwiftUI

/// Le due reti che servono: si scaricano una volta e restano sul telefono.
enum TempoFiles {
    static let list = [("sillabe-1.onnx", 131_652_171), ("voce-2.onnx", 66_762_773)]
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
        try? FileManager.default.removeItem(at: url("voce-1.onnx"))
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

    enum Result: String { case done, fine, wrong, hard }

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
    private var line: [(song: Song, deep: Bool)] = []
    private var gate = TempoEngine.Gate()
    private var single = true
    /// Chieste da te una per una: non aspettano il Risparmio energetico.
    private var asked: Set<String> = []
    /// Non riuscite per un errore: vanno in fondo, e il giro da solo le salta. Si riprovano se cambia il file o il testo.
    private var broken = Set(UserDefaults.standard.stringArray(forKey: "tempoRotte") ?? []) {
        didSet { if broken != oldValue { UserDefaults.standard.set(Array(broken), forKey: "tempoRotte") } }
    }
    private var why = ""
    private static let last = "tempoInCorso"

    private init() {
        // L'app si era chiusa a meta' di una canzone: non la riprende da sola.
        let d = UserDefaults.standard
        if let id = d.string(forKey: TempoHunt.last) { results[id] = Result.hard.rawValue; d.removeObject(forKey: TempoHunt.last); save() }
        // Sillabe divise meglio: quelle non riuscite si riprovano una volta.
        if d.integer(forKey: "tempoMetodo") < 2 {
            results = results.filter { $0.value != Result.hard.rawValue && $0.value != Result.wrong.rawValue }
            d.set(2, forKey: "tempoMetodo")
            save()
        }
    }
    weak var player: Player?

    func result(_ s: Song) -> Result? { results[s.id].flatMap { Result(rawValue: $0) } }
    func retry(_ id: String) { broken.remove(id) }
    func reset(_ id: String) { retry(id); if results.removeValue(forKey: id) != nil { save() } }
    private func save() { UserDefaults.standard.set(results, forKey: "testiTempo") }

    /// Prima quelle senza tempi, poi il controllo di quelle che i tempi li hanno gia'.
    func pending(_ library: Library, check: Bool) -> [Song] {
        library.songs.filter { $0.lyrics == (check ? 2 : 1) && results[$0.id] == nil }
    }
    func failed(_ library: Library) -> [Song] { library.songs.filter { $0.lyrics > 0 && results[$0.id] == Result.wrong.rawValue } }
    func hard(_ library: Library) -> [Song] { library.songs.filter { $0.lyrics > 0 && results[$0.id] == Result.hard.rawValue } }
    func waits(_ id: String) -> Bool { line.contains { $0.song.id == id } }

    /// Una canzone sola: passa davanti a tutte, e non fa ripartire il giro da sola alla prossima apertura.
    func one(_ library: Library, _ s: Song) {
        let queued = waits(s.id)
        line.removeAll { $0.song.id == s.id }
        asked.insert(s.id)
        line.insert((s, true), at: 0)
        if running { if !queued { total += 1 }; note = "" } else { begin(library, single: true) }
    }

    func start(_ library: Library, _ songs: [Song], deep: Bool = false) {
        guard !running, !songs.isEmpty else { return }
        line = (songs.filter { !broken.contains($0.id) } + songs.filter { broken.contains($0.id) }).map { ($0, deep) }
        UserDefaults.standard.set(!deep, forKey: "tempoGiro")
        begin(library, single: false)
    }

    private func begin(_ library: Library, single one: Bool) {
        single = one
        running = true; done = 0; total = line.count; tally = [:]; note = ""; title = ""; stage = ""
        gate = TempoEngine.Gate()
        task = Task {
            await work(library)
            engine = nil; line = []; asked = []
            UserDefaults.standard.removeObject(forKey: TempoHunt.last)
            running = false; loading = nil; busyID = nil
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    /// Riprende da sola solo il giro veloce, se l'avevi avviato tu e non l'hai fermato.
    func auto(_ library: Library) {
        guard UserDefaults.standard.bool(forKey: "tempoGiro"), !ProcessInfo.processInfo.isLowPowerModeEnabled, TempoFiles.ready, !library.busy else { return }
        let all = pending(library, check: false) + (UserDefaults.standard.bool(forKey: "tempoTutte") ? pending(library, check: true) : [])
        start(library, all.filter { !broken.contains($0.id) })
    }

    func stop() { UserDefaults.standard.set(false, forKey: "tempoGiro"); gate.stopped = true; task?.cancel() }

    /// Si ferma senza dimenticare il giro, e aspetta che il lavoro in corso sia finito.
    func pause() async -> Bool {
        gate.stopped = true
        task?.cancel()
        for _ in 0..<120 where running { try? await Task.sleep(nanoseconds: 250_000_000) }
        return !running
    }

    func reload() { results = UserDefaults.standard.dictionary(forKey: "testiTempo") as? [String: String] ?? [:] }

    /// Il file ha cambiato posto: l'esito lo segue.
    func follow(_ a: String, _ b: String) { if let r = results.removeValue(forKey: a) { results[b] = r; save() } }

    /// Il telefono caldo o l'app dietro: si aspetta, anche a meta' canzone.
    private var mustWait: String? {
        if UIApplication.shared.applicationState != .active { return "In pausa" }
        // Per una canzone chiesta da te si va avanti lo stesso.
        if !single, asked.isEmpty, ProcessInfo.processInfo.isLowPowerModeEnabled { return "Risparmio energetico: aspetto" }
        let t = ProcessInfo.processInfo.thermalState
        return t == .serious || t == .critical ? "Il telefono è caldo: aspetto che si raffreddi" : nil
    }

    private func work(_ library: Library) async {
        do {
            if !TempoFiles.ready {
                loading = 0
                try await TempoFiles.download { [weak self] in self?.loading = $0 }
                loading = nil
            }
            engine = try TempoEngine(syllables: TempoFiles.url(TempoFiles.list[0].0).path, voice: TempoFiles.url(TempoFiles.list[1].0).path)
        } catch {
            note = Task.isCancelled ? "Fermata." : "Non riesco a scaricare quello che serve. Controlla la rete e riprova."
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        let g = gate
        var before = ""
        let watch = Task { [weak self] in
            while !Task.isCancelled {
                if let self {
                    let w = self.mustWait
                    if let w { if !g.waiting { before = self.stage }; self.stage = w } else if g.waiting { self.stage = before }
                    // In attesa la canzone non ha colpe: se l'app si chiude adesso non diventa "voce coperta".
                    if w != nil, !g.waiting { UserDefaults.standard.removeObject(forKey: TempoHunt.last) }
                    if w == nil, g.waiting, let id = self.busyID { UserDefaults.standard.set(id, forKey: TempoHunt.last) }
                    g.waiting = w != nil
                    // Fermi per il Risparmio energetico: lo schermo si puo' spegnere.
                    UIApplication.shared.isIdleTimerDisabled = w == nil || !ProcessInfo.processInfo.isLowPowerModeEnabled
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        defer { watch.cancel(); g.stopped = true }
        var bad: [String] = [], good = 0, missed = 0
        while !line.isEmpty {
            while g.waiting, !Task.isCancelled { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            if Task.isCancelled { note = "Fermata. Riprende da qui."; return }
            // Quella che stai ascoltando passa davanti, dopo quelle chieste una per una.
            let i = line[0].deep ? 0 : (line.firstIndex { $0.song.id == player?.current?.id } ?? 0)
            let (s, deep) = line.remove(at: i)
            title = s.title; stage = "Ascolto"; busyID = s.id
            UserDefaults.standard.set(s.id, forKey: TempoHunt.last)
            let t = Date()
            var r: Result?
            why = ""
            do { r = try await fit(s, library, deep: deep); bad = [] } catch {
                if Task.isCancelled { note = "Fermata. Riprende da qui."; return }
                bad.append(s.id)
                broken.insert(s.id)
                why = "Non sono riuscito ad ascoltarla. Il testo non è cambiato: riprova."
            }
            UserDefaults.standard.removeObject(forKey: TempoHunt.last)
            busyID = nil
            asked.remove(s.id)
            if let r {
                broken.remove(s.id)
                good += 1
                results[s.id] = r.rawValue
                tally[r, default: 0] += 1
                save()
            } else { missed += 1 }
            done += 1
            // Tre rovinate in testa: la prossima volta si va avanti con le altre.
            if !single, bad.count >= 3, good == 0 { note = "Non riesco ad ascoltare queste canzoni: la prossima volta che apri l'app vado avanti con le altre."; return }
            // Prima andava e poi dieci errori di fila: non e' colpa delle canzoni.
            if !single, bad.count >= 10 { broken.subtract(bad); note = "Qualcosa non va: mi fermo qui e riprendo la prossima volta che apri l'app."; return }
            // Respiro tra una e l'altra: il telefono resta tiepido.
            if !line.isEmpty, !line[0].deep { try? await Task.sleep(nanoseconds: UInt64(min(8, Date().timeIntervalSince(t) * 0.4) * 1e9)) }
            if done == total, single { note = r.map { sentence($0) } ?? why }
        }
        title = ""
        if !single {
            note = "Finita: \(tally[.done] ?? 0) messe a tempo, \(tally[.fine] ?? 0) già giuste, \(tally[.hard] ?? 0) con la voce coperta, \(tally[.wrong] ?? 0) da rivedere." + (missed > 0 ? " Non riuscite: \(missed)." : "")
            UserDefaults.standard.set(false, forKey: "tempoGiro")
        }
    }

    func sentence(_ r: Result) -> String {
        switch r {
        case .done: return "Fatto: il testo segue la voce."
        case .fine: return "Il testo era già a tempo."
        case .wrong: return "Non riuscito: il testo non corrisponde a quello che si sente. Non l'ho cambiato."
        case .hard: return "La base copre la voce."
        }
    }

    /// "nil": non e' stata ascoltata fino in fondo, o intanto il testo e' cambiato. Non si segna niente e si riprova.
    private func fit(_ s: Song, _ library: Library, deep: Bool) async throws -> Result? {
        guard let e = engine else { return nil }
        let doc = await LyricsStore.load(id: s.id, url: s.url)
        let old = player?.timed(doc, s.id) ?? doc
        // Righe senza tempo in un testo a tempo: riscrivendolo si perderebbero. Prima vanno sistemate.
        guard doc.loose == 0 else { why = "Qualche riga non ha il tempo: sistemala con la matita, poi riprova."; return nil }
        // Restano anche le righe che la rete non sa leggere, per esempio in un altro alfabeto. I titoletti tra quadre no.
        func sings(_ t: String) -> Bool {
            !TempoEngine.words(t).isEmpty || t.replacingOccurrences(of: "\\[[^\\]]*\\]", with: "", options: .regularExpression).contains(where: { $0.isLetter })
        }
        let lines = old.lines.filter { sings($0.text) }
        guard lines.filter({ !TempoEngine.words($0.text).isEmpty }).count >= 2 else { return .wrong }
        let g = gate, texts = lines.map(\.text), url = s.url
        let out = try await Task.detached(priority: .utility) {
            try e.align(url, lines: texts, deep: deep, gate: g) { [weak self] p in Task { @MainActor in if !g.waiting { self?.stage = "Separo la voce dalla base: \(Int(p * 100))%" } } }
        }.value
        try Task.checkCancellation()
        guard out.good >= TempoEngine.enough else { return deep ? .wrong : .hard }
        var rows = TempoHunt.times(out.rows)
        if old.isSynced {
            // Si giudica solo sulle righe sentite; le altre tengono il tempo che avevano, se sta tra le vicine.
            let was = lines.map { $0.time ?? 0 }, heard = rows.indices.filter { out.rows[$0] != nil }
            if TempoHunt.close(heard.map { was[$0] }, heard.map { rows[$0] }) { return .fine }
            for i in rows.indices where out.rows[i] == nil {
                let low: Double = i > 0 ? rows[i - 1] + 0.05 : 0
                var high = Double.infinity
                if let next = heard.first(where: { $0 > i }) { high = rows[next] - 0.05 * Double(next - i) }
                guard low <= high else { continue }
                rows[i] = was[i] >= low && was[i] <= high ? was[i] : min(high, max(low, rows[i]))
            }
        }
        // I tempi che c'erano si cambiano solo se si e' sentito bene.
        if old.isSynced, out.good < 0.55 { return .fine }
        guard let now = library.songs.first(where: { $0.id == s.id }), await LyricsStore.load(id: s.id, url: s.url).raw == doc.raw else { why = "Il testo è cambiato mentre ascoltavo: riprova."; return nil }
        LyricsStore.keep(doc.raw, for: s.id)
        try library.setLyrics(TempoHunt.write(texts, rows, out.rows), for: now)
        if player?.current?.id == s.id { player?.reloadLyrics() }
        return .done
    }

    /// La riga si accende un attimo prima della voce, come nei testi a tempo gia' pronti. Le righe che non si sentono stanno in mezzo alle vicine.
    nonisolated static func times(_ r: [TempoEngine.Row?]) -> [Double] {
        var t = r.map { x in x.map { max(0, $0.start - 0.3) } }
        var i = 0
        while i < t.count {
            guard t[i] == nil else { i += 1; continue }
            var j = i
            while j < t.count, t[j] == nil { j += 1 }
            // Da dove finisce la riga prima a dove comincia quella dopo, a distanze uguali.
            let n = Double(j - i), next: Double? = j < t.count ? t[j] : nil
            let a: Double = i > 0 ? min(r[i - 1]!.end, next ?? .infinity) : max(0, (next ?? 0) - 2 * n)
            let b: Double = next ?? a + 2 * n
            for k in i..<j { t[k] = a + (b - a) * Double(k - i) / n }
            i = j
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
    nonisolated static func peak() -> Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Double(i.ledger_phys_footprint_peak) / 1048576
    }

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
                let peak = TempoHunt.peak()
                let bad = try e.align(u, lines: ["I just pulled up in a brand new car", "all my money coming in today", "she told me that she never wanna leave", "we been running through the city every night", "hundred thousand on my wrist and it is cold"])
                let d = LyricsDoc.parse(TempoHunt.write(text, TempoHunt.times(x.rows), x.rows))
                return String(format: "diretto: buone %.2f scarto ", x.good) + gap(x.rows) + String(format: " in %.0fs\nseparata: buone %.2f scarto ", t1.timeIntervalSince(t0), y.good) + gap(y.rows) + String(format: " in %.0fs, memoria massima %.0f MB\ntesto sbagliato: buone %.2f", t2.timeIntervalSince(t1), peak, bad.good) + "\nrighe \(d.lines.count) a tempo \(d.isSynced) vuote \(d.lines.filter { $0.text.isEmpty }.count)"
            }.value)
            // Tutto il giro, come dal pulsante.
            if let s = library.songs.first(where: { $0.id.hasSuffix("tempo.m4a") }) {
                try library.setLyrics(text.joined(separator: "\n"), for: s)
                func go() async { one(library, library.songs.first { $0.id == s.id }!); while running { try? await Task.sleep(nanoseconds: 300_000_000) } }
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
                Text("Messe a tempo \(hunt.tally[.done] ?? 0), già giuste \(hunt.tally[.fine] ?? 0), voce coperta \(hunt.tally[.hard] ?? 0), da rivedere \(hunt.tally[.wrong] ?? 0)").font(.footnote).foregroundStyle(.secondary)
                Button("Ferma") { hunt.stop() }.frame(minHeight: 44)
            } else {
                let a = hunt.pending(library, check: false), b = hunt.pending(library, check: true), c = hunt.hard(library)
                Button { hunt.start(library, a) } label: { Text("Metti a tempo (\(a.count))").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(a.isEmpty || library.busy)
                Button { UserDefaults.standard.set(true, forKey: "tempoTutte"); hunt.start(library, a + b) } label: { Text("Controlla anche quelle già a tempo (\(b.count))").frame(maxWidth: .infinity) }
                    .glassButton().disabled(b.isEmpty || library.busy)
                if !c.isEmpty { Button { hunt.start(library, c, deep: true) } label: { Text("Voce coperta dalla base (\(c.count))").frame(maxWidth: .infinity) }.glassButton().disabled(library.busy) }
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

    private func nudge(_ s: Song, _ v: Double) { Nudge.set(s.id, v); player.reloadLyrics() }

    var body: some View {
        if let s = player.current {
            if hunt.busyID == s.id || hunt.waits(s.id) && hunt.loading != nil { ProgressView().frame(width: 40, height: 44) } else {
                Menu {
                    Button { hunt.one(library, s) } label: { Label("Metti a tempo con la voce", systemImage: "waveform") }
                    if player.lyrics.raw.hasPrefix(TempoHunt.tag), LyricsStore.kept(s.id) != nil {
                        Button { hunt.undo(s, library) } label: { Label("Rimetti com'era", systemImage: "arrow.uturn.backward") }
                    }
                    if player.lyrics.isSynced {
                        let n = Nudge.of(s.id)
                        Section(n == 0 ? "Tempi del testo" : String(format: "Tempi del testo: %+.1f s", n)) {
                            Button { nudge(s, n - 0.2) } label: { Label("Prima di 0,2 secondi", systemImage: "minus") }
                            Button { nudge(s, n + 0.2) } label: { Label("Dopo di 0,2 secondi", systemImage: "plus") }
                            if n != 0 { Button { nudge(s, 0) } label: { Label("Azzera", systemImage: "arrow.counterclockwise") } }
                        }
                    }
                } label: { Image(systemName: "waveform").frame(width: 40, height: 44) }.accessibilityLabel("Tempo del testo")
            }
        }
    }
}
