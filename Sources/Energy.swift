import AVFoundation
import SwiftUI

/// Com'e' fatta una canzone, misurata dall'audio sul telefono: niente internet.
struct Feel: Codable, Sendable {
    var loud = 0.0    // volume medio, in dB
    var bass = 0.0    // quanta parte sta nei bassi
    var push = 0.0    // forza dei colpi
    var bright = 0.0  // quanto graffia in alto
    var bpm = 0.0     // 0 se non si capisce

    /// Ascolta 40 secondi dal centro della canzone.
    static func read(_ url: URL) -> Feel? {
        guard let f = try? AVAudioFile(forReading: url) else { return nil }
        let rate = f.processingFormat.sampleRate, want = min(f.length, AVAudioFramePosition(rate * 40))
        guard rate > 7000, want > AVAudioFramePosition(rate * 8) else { return nil }
        f.framePosition = max(0, (f.length - want) / 3)
        guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 32768) else { return nil }
        let hop = max(64, Int(rate / 86)), two = f.processingFormat.channelCount > 1
        let k = Float(1 - exp(-2 * Double.pi * 150 / rate))
        var low: Float = 0, last: Float = 0, n = 0, left = want
        var e: Float = 0, l: Float = 0, h: Float = 0
        var full: [Double] = [], bassy: [Double] = [], high: [Double] = []
        while left > 0 {
            do { try f.read(into: b, frameCount: AVAudioFrameCount(min(left, 32768))) } catch { break }
            guard b.frameLength > 0, let c = b.floatChannelData else { break }
            left -= AVAudioFramePosition(b.frameLength)
            for i in 0..<Int(b.frameLength) {
                let x = two ? (c[0][i] + c[1][i]) * 0.5 : c[0][i]
                low += k * (x - low)
                let d = x - last
                last = x
                e += x * x; l += low * low; h += d * d
                n += 1
                if n == hop {
                    let q = Float(hop)
                    full.append(Double(e / q)); bassy.append(Double(l / q)); high.append(Double(h / q))
                    e = 0; l = 0; h = 0; n = 0
                }
            }
        }
        guard full.count > 500 else { return nil }
        func rise(_ v: [Double], _ i: Int) -> Double { max(0, log10(v[i] + 1e-6) - log10(v[i - 1] + 1e-6)) }
        let hits = (1..<full.count).map { rise(bassy, $0) + 0.7 * rise(full, $0) + 0.3 * rise(high, $0) }
        let mean = full.reduce(0, +) / Double(full.count)
        guard mean > 1e-8 else { return nil }
        let push = hits.reduce(0, +) / Double(hits.count)
        return Feel(loud: 10 * log10(mean), bass: bassy.reduce(0, +) / Double(full.count) / mean, push: push,
                    bright: high.reduce(0, +) / Double(full.count) / mean, bpm: push < 0.02 ? 0 : tempo(hits.map { $0 - push }, rate / Double(hop)))
    }

    /// Il ritmo che si ripete meglio, tra 70 e 185 battiti.
    private static func tempo(_ o: [Double], _ fps: Double) -> Double {
        var best = -Double.infinity, out = 0.0
        for bpm in stride(from: 70.0, through: 185.0, by: 1) {
            var s = 0.0
            for (m, w) in [(1.0, 1.0), (2.0, 0.6), (4.0, 0.4)] {
                let lag = 60 / bpm * fps * m, i = Int(lag), t = lag - Double(i), end = o.count - i - 1
                guard end > 100 else { continue }
                var a = 0.0, b = 0.0
                for j in 0..<end { a += o[j] * o[j + i]; b += o[j] * o[j + i + 1] }
                s += w * ((1 - t) * a + t * b) / Double(end)
            }
            let far = log2(bpm / 135) / 0.55
            s *= exp(-0.5 * far * far)
            if s > best { best = s; out = bpm }
        }
        return out
    }
}

/// Che aria deve avere una playlist. Si capisce dal nome, oppure si sceglie.
enum Mood: String, CaseIterable, Identifiable {
    case wild, push, bass, calm, alike
    var id: String { rawValue }
    var label: String { self == .wild ? "Esagerate" : self == .push ? "Spinta forte" : self == .bass ? "Bassi" : self == .calm ? "Tranquille" : "Simili a queste" }
    var icon: String { self == .wild ? "flame.fill" : self == .push ? "bolt.fill" : self == .bass ? "speaker.wave.3.fill" : self == .calm ? "moon.fill" : "square.on.square" }

    static func of(_ name: String) -> Mood {
        let n = TextTools.key(name)
        func has(_ w: [String]) -> Bool { w.contains { n.contains($0) } }
        if has(["esagerat", "rage", "mosh", "massimo", "devast", "follia", "pazz", "cattiv"]) { return .wild }
        if has(["palestra", "gym", "sport", "partita", "calcio", "moto", "discoteca", "concerto", "doccia", "sveglia", "workout", "allenamento", "allena", "corsa", "correre", "running", "energia", "carica", "festa", "party", "hype", "spinta", "pesi", "boxe"]) { return .push }
        if has(["bassi", "bass", "808", "cassa", "stereo", "subwoofer"]) { return .bass }
        if has(["macchina", "auto", "guida", "drive", "viaggio", "mare", "tramonto", "alba", "casa", "leggere", "lavoro", "soft", "lente", "slow", "pianger", "malincon", "relax", "calma", "notte", "night", "sonno", "dormire", "chill", "studio", "studiare", "triste", "sad", "pioggia", "tranquill"]) { return .calm }
        return .alike
    }
}

@MainActor
final class Energy: ObservableObject {
    static let shared = Energy()
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    private(set) var feels: [String: Feel] = [:]
    private var bad: Set<String> = []
    private var task: Task<Void, Never>?
    private struct Saved: Codable { var feels: [String: Feel]; var bad: Set<String> }
    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("energia.json")

    init() {
        if let d = try? Data(contentsOf: Energy.file), let s = try? JSONDecoder().decode(Saved.self, from: d) { feels = s.feels; bad = s.bad }
        done = feels.count
    }

    var working: Bool { task != nil }

    private static var mustWait: Bool {
        let p = ProcessInfo.processInfo
        return p.isLowPowerModeEnabled || p.thermalState == .serious || p.thermalState == .critical || TempoHunt.shared.running
    }

    /// Misura quelle che mancano, una alla volta, senza disturbare la musica. Resta tutto salvato.
    func start(_ songs: [Song]) {
        guard task == nil else { return }
        // In ordine sparso: i consigli hanno senso anche prima di aver finito.
        let todo = songs.filter { $0.duration > 40 && feels[Library.moveKey($0)] == nil && !bad.contains(Library.moveKey($0)) }.shuffled()
        total = feels.count + todo.count
        done = feels.count
        guard !todo.isEmpty else { return }
        task = Task { [weak self] in
            for (n, s) in todo.enumerated() {
                // Aspetta se il telefono e' caldo, in risparmio energetico, o gia' occupato con i testi a tempo.
                while Energy.mustWait { try? await Task.sleep(nanoseconds: 5_000_000_000) }
                let url = s.url
                let f = await Task.detached(priority: .utility) { Feel.read(url) }.value
                guard let self else { return }
                if let f { self.feels[Library.moveKey(s)] = f } else { self.bad.insert(Library.moveKey(s)) }
                if n % 20 == 19 { self.done = self.feels.count }
                if n % 50 == 49 { self.save() }
            }
            guard let self else { return }
            self.task = nil
            self.done = self.feels.count
            self.save()
        }
    }

    private func save() { if let d = try? JSONEncoder().encode(Saved(feels: feels, bad: bad)) { try? d.write(to: Energy.file, options: .atomic) } }

    // MARK: Quello che insegni tu

    /// canzone -> "push", "calm", "bass"; "no-push" e simili quando un consiglio non c'entra.
    @Published private(set) var marks: [String: [String]] = UserDefaults.standard.dictionary(forKey: "segni") as? [String: [String]] ?? [:] {
        didSet { UserDefaults.standard.set(marks, forKey: "segni") }
    }
    /// Il file e' stato sostituito: i segni seguono la canzone.
    func replace(_ old: String, with new: String) {
        guard old != new, let m = marks[old] else { return }
        var all = marks
        all[old] = nil
        if all[new] == nil { all[new] = m }
        marks = all
    }

    func reloadMarks() { marks = UserDefaults.standard.dictionary(forKey: "segni") as? [String: [String]] ?? [:] }

    func has(_ m: Mood, _ s: Song) -> Bool { marks[Library.moveKey(s)]?.contains(m.rawValue) ?? false }

    /// Cosa ne dicono i fan: titoli per tipo, dall'elenco online. Qui dentro come chiavi dei file.
    private var said: [Mood: Set<String>] = [:]
    private var saidFor = ""
    private func crowd(_ k: String, _ m: Mood) -> Bool { said[m]?.contains(k) ?? false }

    func know(_ songs: [Song], _ aria: [String: [String]]?) {
        let stamp = "\(songs.count)|\(aria?.values.map { $0.count }.reduce(0, +) ?? 0)"
        guard stamp != saidFor else { return }
        saidFor = stamp
        said = [:]
        for (m, titles) in aria ?? [:] {
            guard let mood = Mood(rawValue: m) else { continue }
            let t = Set(titles.map { Families.key($0) }).subtracting([""])
            said[mood] = Set(songs.filter { t.contains(Families.key($0.title)) || t.contains(Families.key($0.names?.first ?? "")) }.map { Library.moveKey($0) })
        }
    }

    /// Spinta e tranquilla si escludono; i bassi stanno con tutte e due.
    func mark(_ m: Mood, _ s: Song) {
        let k = Library.moveKey(s)
        var l = marks[k] ?? []
        if l.contains(m.rawValue) { l.removeAll { $0 == m.rawValue } } else {
            if m != .bass { l.removeAll { ["push", "calm", "wild"].contains($0) } }
            l.removeAll { $0 == "no-" + m.rawValue }
            l.append(m.rawValue)
        }
        marks[k] = l.isEmpty ? nil : l
    }

    /// Un consiglio sbagliato: non torna piu' in quel tipo di playlist, e l'app ne tiene conto.
    func refuse(_ m: Mood, _ s: Song) {
        let k = Library.moveKey(s)
        var l = marks[k] ?? []
        l.removeAll { $0 == m.rawValue }
        if !l.contains("no-" + m.rawValue) { l.append("no-" + m.rawValue) }
        marks[k] = l
    }

    /// Il posto di ogni canzone rispetto alle altre della tua raccolta, da 0 a 1.
    private struct Place {
        var push = 0.0, bass = 0.0, loud = 0.0, bpm = 0.0, bright = 0.0
        /// Spinta e bassi dopo quello che hai insegnato tu.
        var force = 0.0, deep = 0.0
        var row: [Double] { [push - 0.5, bass - 0.5, loud - 0.5, bpm - 0.5, bright - 0.5, 0.5] }
    }

    private func places() -> [String: Place] {
        var out: [String: Place] = [:]
        func rank(_ l: [(String, Double)], _ to: WritableKeyPath<Place, Double>) {
            let l = l.sorted { $0.1 < $1.1 }
            for (i, x) in l.enumerated() { out[x.0, default: Place()][keyPath: to] = Double(i) / Double(max(1, l.count - 1)) }
        }
        rank(feels.map { ($0.key, $0.value.push) }, \.push); rank(feels.map { ($0.key, $0.value.bass) }, \.bass)
        rank(feels.map { ($0.key, $0.value.loud) }, \.loud); rank(feels.map { ($0.key, $0.value.bpm) }, \.bpm)
        rank(feels.map { ($0.key, $0.value.bright) }, \.bright)
        // Prima i fan (elenco online), poi i tuoi segni, che valgono quattro volte tanto. Se non sei d'accordo vinci tu.
        // Di partenza contano soprattutto volume e quanto graffia: i BPM da soli ingannano, la trap a 140 puo' suonare lenta.
        var strong: [([Double], Double, Double)] = [], low: [([Double], Double, Double)] = []
        for (k, x) in out where marks[k] == nil {
            if let y = crowd(k, .wild) ? 0.5 : crowd(k, .push) ? 0.35 : crowd(k, .calm) ? -0.45 : nil as Double? { strong.append((x.row, y, 1)) }
            if crowd(k, .bass) { low.append((x.row, 0.45, 1)) } else if crowd(k, .calm) { low.append((x.row, -0.1, 0.5)) }
        }
        for (k, l) in marks {
            guard let r = out[k]?.row else { continue }
            if l.contains("wild") { strong.append((r, 0.5, 4)) } else if l.contains("push") || l.contains("no-calm") { strong.append((r, 0.4, 4)) }
            if l.contains("calm") || l.contains("no-push") { strong.append((r, -0.45, 4)) }
            if l.contains("bass") { low.append((r, 0.45, 4)) }
            if l.contains("no-bass") { low.append((r, -0.45, 4)) }
        }
        let a = Energy.learn([0.15, 0, 0.45, 0.15, 0.25, 0], strong), b = Energy.learn([0.1, 0.75, 0.15, 0, 0, 0], low)
        func dot(_ x: [Double], _ y: [Double]) -> Double { zip(x, y).reduce(0) { $0 + $1.0 * $1.1 } }
        rank(out.map { ($0.key, dot($0.value.row, a)) }, \.force)
        rank(out.map { ($0.key, dot($0.value.row, b)) }, \.deep)
        // Quelle segnate da te non si discutono.
        for (k, l) in marks where out[k] != nil {
            let now = out[k]?.force ?? 0
            if l.contains("wild") { out[k]?.force = 1 } else if l.contains("push") { out[k]?.force = max(0.85, now) } else if l.contains("calm") { out[k]?.force = 0 }
            if l.contains("bass") { out[k]?.deep = 1 }
        }
        return out
    }

    /// Sposta i pesi di partenza quel che basta per dare ragione ai tuoi esempi.
    private static func learn(_ start: [Double], _ seen: [([Double], Double, Double)]) -> [Double] {
        guard !seen.isEmpty else { return start }
        let n = start.count
        var m = (0..<n).map { r in (0..<n).map { $0 == r ? 0.6 : 0 } + [0.0] }
        for (z, y, w) in seen {
            let miss = y - zip(z, start).reduce(0) { $0 + $1.0 * $1.1 }
            for r in 0..<n { for c in 0..<n { m[r][c] += w * z[r] * z[c] }; m[r][n] += w * miss * z[r] }
        }
        for p in 0..<n {
            for r in 0..<n where r != p {
                let q = m[r][p] / m[p][p]
                for c in p...n { m[r][c] -= q * m[p][c] }
            }
        }
        return (0..<n).map { start[$0] + m[$0][n] / m[$0][$0] }
    }

    /// Sotto questo numero un confronto non vuol dire niente.
    static let enough = 80

    /// Le piu' adatte tra quelle che non ci sono gia', con un po' di cambio a ogni richiesta.
    func pick(_ mood: Mood, inside: [Song], from all: [Song], families: [String: String], count: Int = 5) -> [Song] {
        guard feels.count >= Energy.enough else { return [] }
        let p = places(), taken = Set(inside.compactMap { families[$0.id] }), ids = Set(inside.map { $0.id })
        let mine = inside.compactMap { p[Library.moveKey($0)] }
        guard mood != .alike || !mine.isEmpty else { return [] }
        func mean(_ k: KeyPath<Place, Double>) -> Double { mine.map { $0[keyPath: k] }.reduce(0, +) / Double(max(1, mine.count)) }
        let m = Place(push: mean(\.push), bass: mean(\.bass), loud: mean(\.loud), bpm: mean(\.bpm))
        func score(_ x: Place) -> Double {
            switch mood {
            case .push, .wild: return x.force
            case .bass: return x.deep
            case .calm: return 1 - x.force
            case .alike: return 1 - (abs(x.push - m.push) + abs(x.bass - m.bass) + abs(x.loud - m.loud) + abs(x.bpm - m.bpm)) / 4
            }
        }
        // Forti e calme non possono mai incontrarsi: si pesca solo agli estremi della raccolta.
        func fits(_ x: Place) -> Bool {
            switch mood {
            case .push: return forces.above(x.force)
            case .wild: return x.force > 0.9
            case .bass: return x.deep > 0.7
            case .calm: return forces.below(x.force)
            case .alike: return true
            }
        }
        let forces = Edges(p.values.map { $0.force })
        // Quelle indicate da te o dai fan per questo tipo entrano sempre e partono avanti; quelle indicate per il tipo opposto mai.
        func bonus(_ k: String) -> Double? {
            let l = marks[k] ?? []
            let against = mood == .calm ? ["push", "wild"] : mood == .alike ? [] : ["calm"]
            if l.contains(where: { against.contains($0) }) { return -9 }
            if l.contains(mood.rawValue) { return 0.6 }
            guard l.isEmpty else { return nil }
            if mood != .bass, against.contains(where: { crowd(k, Mood(rawValue: $0) ?? .alike) }) { return -9 }
            return crowd(k, mood) || mood == .push && crowd(k, .wild) ? 0.3 : nil
        }
        // Una su otto al massimo, cosi' restano solo quelle che c'entrano davvero.
        let pool = max(count, min(mood == .wild ? 20 : 40, p.count / (mood == .wild ? 14 : 8)))
        var seen = Set<String>(), best: [Song] = []
        var ranked: [(Song, Double)] = []
        for s in all {
            let k = Library.moveKey(s)
            guard let x = p[k] else { continue }
            let b = bonus(k)
            if b == -9 || (b == nil && !fits(x)) { continue }
            ranked.append((s, score(x) + (b ?? 0)))
        }
        ranked.sort { $0.1 > $1.1 }
        let out = "no-" + mood.rawValue
        for (s, _) in ranked where !ids.contains(s.id) && !(marks[Library.moveKey(s)]?.contains(out) ?? false) {
            let f = families[s.id] ?? s.id
            if taken.contains(f) || !seen.insert(f).inserted { continue }
            best.append(s)
            if best.count == pool { break }
        }
        let chosen = Set(best.shuffled().prefix(count).map { $0.id })
        return best.filter { chosen.contains($0.id) }
    }

    private struct Edges {
        let low: Double, high: Double
        init(_ v: [Double]) { let s = v.sorted(); low = s.isEmpty ? 0 : s[s.count * 3 / 10]; high = s.isEmpty ? 1 : s[min(s.count - 1, s.count * 7 / 10)] }
        func above(_ x: Double) -> Bool { x >= high }
        func below(_ x: Double) -> Bool { x <= low }
    }

    /// BPM e spinta da 0 a 100 rispetto alla tua raccolta, per far vedere il perche' del consiglio.
    func words(_ songs: [Song]) -> [String: String] {
        let p = places()
        return Dictionary(songs.compactMap { s in
            let k = Library.moveKey(s)
            guard let f = feels[k], let x = p[k] else { return nil }
            let mine = has(.push, s) || has(.calm, s) || has(.bass, s) || has(.wild, s)
            let fans = !mine && said.values.contains { $0.contains(k) }
            return (s.id, "spinta \(Int((x.force * 100).rounded())) · bassi \(Int((x.deep * 100).rounded()))" + (mine ? " · segnata da te" : fans ? " · detta dai fan" : f.bpm > 0 ? " · \(Int(f.bpm)) BPM" : ""))
        }, uniquingKeysWith: { a, _ in a })
    }

    #if DEBUG
    /// Prova vera: tre canzoni fatte al momento, una forte, una media e una calma.
    func selfTest() async -> String {
        func make(_ bpm: Double, _ amp: Double, _ n: String) -> URL? {
            let rate = 44100.0, u = FileManager.default.temporaryDirectory.appendingPathComponent(n + ".caf")
            guard let fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1), let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 44100 * 45), let c = b.floatChannelData else { return nil }
            b.frameLength = 44100 * 45
            for i in 0..<Int(b.frameLength) {
                let t = Double(i) / rate, at = bpm > 0 ? t.truncatingRemainder(dividingBy: 60 / bpm) : 9
                c[0][i] = Float(0.05 * sin(2 * .pi * 220 * t) + (at < 0.25 ? amp * sin(2 * .pi * 55 * at) * exp(-at * 14) : 0))
            }
            guard let f = try? AVAudioFile(forWriting: u, settings: fmt.settings), (try? f.write(from: b)) != nil else { return nil }
            return u
        }
        guard let a = make(150, 0.8, "forte"), let b = make(96, 0.35, "media"), let c = make(0, 0, "calma"),
              let x = Feel.read(a), let y = Feel.read(b), let z = Feel.read(c) else { return "energia: ERRORE, audio non letto" }
        let ok = abs(x.bpm - 150) <= 2 && abs(y.bpm - 96) <= 2 && z.bpm == 0 && x.push > y.push && y.push > z.push && x.loud > y.loud
            && Mood.of("Chill") == .calm && Mood.of("Palestra") == .push && Mood.of("Notte") == .calm && Mood.of("Boh") == .alike
        // 300 canzoni finte: Palestra e Chill non devono avere niente in comune, e con poche misure non si consiglia niente.
        let keep = feels
        defer { feels = keep; done = keep.count }
        let all = (0..<300).map { Song(id: "p/\($0).mp3", title: "P\($0)", artist: "", album: "", duration: 100, size: $0, modified: 0, lyrics: 0, fingerprint: "") }
        func give(_ n: Int) { feels = [:]; for i in 0..<n { let r = Double((i * 7919) % 300) / 300; feels[Library.moveKey(all[i])] = Feel(loud: -20 + 12 * r, bass: 1 - r, push: 0.2 * r, bright: 0, bpm: 80 + 90 * r) } }
        give(30)
        let early = pick(.push, inside: [], from: all, families: [:]).count + pick(.calm, inside: [], from: all, families: [:]).count
        var ups = Set<String>(), downs = Set<String>(), slow = 999.0, fast = 0.0
        for n in [80, 150, 300] {
            give(n)
            for _ in 0..<15 {
                let a = pick(.push, inside: [], from: all, families: [:]), b = pick(.calm, inside: [], from: all, families: [:])
                if a.count != 5 || b.count != 5 { return "energia: ERRORE, consigli \(a.count) \(b.count)" }
                ups.formUnion(a.map { $0.id }); downs.formUnion(b.map { $0.id })
                slow = min(slow, a.compactMap { feels[Library.moveKey($0)]?.bpm }.min() ?? 0); fast = max(fast, b.compactMap { feels[Library.moveKey($0)]?.bpm }.max() ?? 999)
            }
        }
        // Una raccolta dove la partenza sbaglia: tre esempi per tipo devono bastare a migliorare parecchio.
        let old = marks
        let heard = said
        defer { said = heard }
        said = [:]
        defer { marks = old }
        marks = [:]
        feels = [:]
        var truth: [String: Bool] = [:]
        for i in 0..<300 {
            let a = Double((i * 7919) % 300) / 300, b = Double((i * 4513 + 77) % 300) / 300, c = Double((i * 2693 + 31) % 300) / 300
            feels[Library.moveKey(all[i])] = Feel(loud: -20 + 12 * b, bass: c, push: 0.2 * a, bright: Double((i * 6151 + 5) % 300) / 300, bpm: 80 + 90 * c)
            truth[all[i].id] = a > 0.5
        }
        func right() -> Int { var n = 0; for _ in 0..<20 { n += pick(.push, inside: [], from: all, families: [:]).filter { truth[$0.id] == true }.count }; return n }
        let before = right()
        for s in all.filter({ (feels[Library.moveKey($0)]?.push ?? 0) > 0.17 }).prefix(6) { mark(.push, s) }
        for s in all.filter({ (feels[Library.moveKey($0)]?.push ?? 1) < 0.03 }).prefix(6) { mark(.calm, s) }
        let after = right()
        let one = all[0]
        mark(.push, one); if !has(.push, one) { mark(.push, one) }
        mark(.calm, one)
        let turned = has(.calm, one) && !has(.push, one)
        refuse(.bass, one)
        var gone = true
        for _ in 0..<20 where pick(.bass, inside: [], from: all, families: [:]).contains(where: { $0.id == one.id }) { gone = false }
        // I fan danno la partenza, ma se tu dici il contrario vinci tu.
        marks = [:]
        said = [.wild: Set(all.prefix(12).map { Library.moveKey($0) }), .calm: Set(all[20..<32].map { Library.moveKey($0) })]
        let wild = pick(.wild, inside: [], from: all, families: [:]), calm20 = (0..<20).flatMap { _ in pick(.calm, inside: [], from: all, families: [:]) }
        mark(.calm, all[0])
        var mineWins = has(.calm, all[0]) && !wild.isEmpty && !calm20.contains { crowd(Library.moveKey($0), .wild) }
        for _ in 0..<20 where pick(.wild, inside: [], from: all, families: [:]).contains(where: { $0.id == all[0].id }) { mineWins = false }
        if !mineWins || Mood.of("Esagerate") != .wild { return "energia: ERRORE, fan" }
        if after < 85 || after <= before || !turned || !gone { return "energia: ERRORE, non impara \(before) \(after) \(turned) \(gone)" }
        if early != 0 || !ups.isDisjoint(with: downs) || slow <= fast { return "energia: ERRORE, palestra e chill uguali \(early) \(ups.intersection(downs).count) \(slow) \(fast)" }
        return "palestra da \(Int(slow)) BPM in su, chill fino a \(Int(fast)), in comune 0\nimpara: giuste \(before) su 100 prima, \(after) dopo\nenergia: " + (ok ? "ok" : "ERRORE") + " bpm \(Int(x.bpm)) \(Int(y.bpm)) \(Int(z.bpm))"
    }
    /// Valori finti per la schermata di prova.
    func sample(_ songs: [Song]) { for i in 0..<120 { feels["finta\(i)"] = Feel(loud: Double(-22 + i % 13), bass: Double(i % 9) / 9, push: Double(i % 11) / 50, bright: 0, bpm: Double(85 + i * 7 % 90)) }; for (i, s) in songs.enumerated() { feels[Library.moveKey(s)] = Feel(loud: Double(-20 + i % 9), bass: Double(i % 5) / 5, push: Double(i % 7) / 30, bright: 0, bpm: Double(110 + i * 4 % 50)) }; done = feels.count }
    #endif
}

/// Segna che tipo di canzone e'. Si trova tenendo premuta una canzone, ovunque, o la barra di quella che suona.
struct MarkMenu: View {
    @ObservedObject private var energy = Energy.shared
    let song: Song
    var body: some View {
        Menu {
            ForEach([Mood.wild, .push, .calm, .bass]) { m in
                Button { UISelectionFeedbackGenerator().selectionChanged(); energy.mark(m, song) } label: {
                    Label(m == .wild ? "Esagerata" : m == .calm ? "Tranquilla" : m == .bass ? "Bassi forti" : "Spinta forte", systemImage: energy.has(m, song) ? "checkmark" : m.icon)
                }
            }
        } label: { Label("Che tipo è", systemImage: "waveform") }
    }
}

/// In fondo a una playlist: le canzoni che ci starebbero bene.
struct SuggestedSongs: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @ObservedObject private var energy = Energy.shared
    let playlist: Playlists.Item
    let songs: [Song]
    @AppStorage private var chosen: String
    @State private var list: [Song] = []
    @State private var why: [String: String] = [:]
    /// Quante canzoni erano misurate quando ho scelto.
    @State private var with = 0

    init(playlist: Playlists.Item, songs: [Song]) {
        self.playlist = playlist
        self.songs = songs
        _chosen = AppStorage(wrappedValue: "", "aria-" + playlist.id)
    }

    private var mood: Mood { Mood(rawValue: chosen) ?? Mood.of(playlist.name) }

    var body: some View {
        Group {
            HStack(spacing: 10) {
                Text("Ci starebbero bene").font(.title3.bold())
                Spacer(minLength: 4)
                Menu {
                    Picker("Che canzoni", selection: Binding(get: { mood }, set: { chosen = $0.rawValue; again() })) {
                        ForEach(Mood.allCases) { m in Label(m.label, systemImage: m.icon).tag(m) }
                    }
                } label: { Label(mood.label, systemImage: mood.icon).font(.subheadline.weight(.semibold)) }
                Button { again() } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 44) }.buttonStyle(.borderless).accessibilityLabel("Altre canzoni")
            }
            .padding(.top, 14)
            if energy.working {
                Text("Sto ascoltando la tua raccolta: \(energy.done) canzoni su \(energy.total). I consigli migliorano man mano. Si fa una volta sola.").font(.caption).foregroundStyle(.secondary)
            }
            if list.isEmpty && !energy.working {
                Text(energy.done < Energy.enough ? "Servono almeno \(Energy.enough) canzoni nella raccolta." : mood == .alike ? "Aggiungi qualche canzone, oppure scegli che aria deve avere." : "Nessuna canzone da consigliare.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .listRowBackground(Color.clear).listRowSeparator(.hidden)
        ForEach(list) { s in
            HStack(spacing: 8) {
                Button { player.play(s, in: list) } label: {
                    HStack(spacing: 12) {
                        SongThumb(song: s)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.title).lineLimit(1)
                            Text([why[s.id] ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button { add(s) } label: { Image(systemName: "plus.circle.fill").font(.title2).frame(width: 44, height: 44) }
                    .buttonStyle(.borderless).accessibilityLabel("Aggiungi " + s.title)
            }
            .glassCard()
            .contextMenu {
                MarkMenu(song: s)
                if mood != .alike { Button(role: .destructive) { energy.refuse(mood, s); swap(s) } label: { Label("Qui non c'entra", systemImage: "hand.thumbsdown") } }
            }
        }
        if !list.isEmpty {
            Text(taught == 0 ? "Se un consiglio è sbagliato, tieni premuta la canzone e segna che tipo è: l'app impara." : taught == 1 ? "Sta imparando da 1 canzone segnata da te." : "Sta imparando da \(taught) canzoni segnate da te.")
                .font(.caption).foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        Color.clear.frame(height: 1).listRowBackground(Color.clear).listRowSeparator(.hidden)
            .onAppear { energy.start(library.songs); if list.isEmpty { again() } }
            // Man mano che ne misura altre si rifa' la scelta, fino alla fine.
            .onChange(of: energy.marks) { _ in again() }
            .onChange(of: energy.done) { n in if list.isEmpty || n >= with * 2 || (!energy.working && n > with) { again() } }
    }

    private func again() {
        energy.know(library.songs, library.fixes.aria)
        with = energy.done
        list = energy.pick(mood, inside: songs, from: library.songs, families: library.families.of)
        why = energy.words(list)
    }

    private var taught: Int { energy.marks.count }

    private func add(_ s: Song) {
        if !Playlists.shared.contains(s, in: playlist.id) { Playlists.shared.toggle(s, in: playlist.id) }
        swap(s)
    }

    private func swap(_ s: Song) {
        list.removeAll { $0.id == s.id }
        // Al suo posto ne arriva un'altra.
        if let n = energy.pick(mood, inside: songs + [s] + list, from: library.songs, families: library.families.of, count: 1).first { list.append(n); why = energy.words(list) }
    }
}
