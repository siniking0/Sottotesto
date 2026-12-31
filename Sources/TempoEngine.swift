import Accelerate
import AVFoundation
import OnnxRuntimeBindings

/// Mette a tempo un testo ascoltando la canzone: tutto sul telefono, niente viene inviato.
/// Una rete riconosce le sillabe cantate; il testo scritto si aggancia riga per riga a quello che si sente.
/// Se la base copre la voce, una seconda rete toglie la base e si riprova.
final class TempoEngine {
    struct Failure: LocalizedError { let text: String; var errorDescription: String? { text } }
    struct Row { var start: Double, end: Double, score: Double }
    struct Outcome { var rows: [Row?]; var good: Double; var separated: Bool }

    /// Quota di righe sentite bene. Misurata su canzoni vere: testo giusto da 0,49 in su, testo di un'altra canzone fino a 0,17.
    static let enough = 0.45

    private let env: ORTEnv
    private let ears: ORTSession
    private let voicePath: String
    private var splitter: Splitter?
    private var ids: [String: Int] = [:]
    private var twins: [Int: [Int]] = [:]
    private var longest = 1
    private var blank = 1024

    init(syllables: String, voice: String) throws {
        env = try ORTEnv(loggingLevel: .error)
        let o = try ORTSessionOptions()
        try o.setIntraOpNumThreads(2)
        try o.setGraphOptimizationLevel(.all)
        ears = try ORTSession(env: env, modelPath: syllables, sessionOptions: o)
        voicePath = voice
        guard let u = Bundle.main.url(forResource: "sillabe", withExtension: "txt"), let s = try? String(contentsOf: u, encoding: .utf8) else { throw Failure(text: "Manca l'elenco delle sillabe") }
        var same: [String: [Int]] = [:]
        for l in s.split(separator: "\n") {
            let p = l.split(separator: " ")
            guard p.count == 2, let n = Int(p[1]) else { continue }
            let t = String(p[0])
            ids[t] = n
            blank = max(blank, n)
            longest = max(longest, t.count)
            same[t.lowercased(), default: []].append(n)
        }
        for g in same.values { for n in g { twins[n] = g } }
    }

    func align(_ url: URL, lines: [String], force: Bool = false, stop: () -> Bool = { Task.isCancelled }, stage: (Bool) -> Void = { _ in }) throws -> Outcome {
        let song = try Sound.read(url)
        guard song[0].count > 44100 * 5 else { throw Failure(text: "Canzone troppo corta") }
        let first = try place(lines, in: hear(Sound.mono16(song), stop: stop))
        var best = Outcome(rows: first, good: TempoEngine.quality(first), separated: false)
        guard force || best.good < 0.55, song[0].count < 44100 * 480 else { return best }
        stage(true)
        if splitter == nil { splitter = try Splitter(env: env, path: voicePath) }
        let voice = try splitter!.voice(song, stop: stop)
        let second = try place(lines, in: hear(Sound.mono16(voice), stop: stop))
        let q = TempoEngine.quality(second)
        if force || q > best.good { best = Outcome(rows: second, good: q, separated: true) }
        return best
    }

    static func quality(_ r: [Row?]) -> Double {
        let x = r.compactMap { $0 }
        return x.isEmpty ? 0 : Double(x.filter { $0.score > -6 }.count) / Double(x.count)
    }

    // MARK: Ascolto

    struct Heard { var p: [Float]; var frames: Int; var width: Int }

    private func hear(_ x: [Float], stop: () -> Bool) throws -> Heard {
        let f = Sound.mel(x), n = f.count / 80
        var out = Heard(p: [], frames: 0, width: blank + 1)
        // Pezzi da 30 secondi con 4 di margine, cosi' le parole a cavallo non si perdono.
        let piece = 3000, side = 400
        var i = 0
        while i < n {
            if stop() { throw CancellationError() }
            try autoreleasepool {
                let a = max(0, i - side), b = min(n, i + piece + side), t = b - a
                var chunk = [Float](repeating: 0, count: 80 * t)
                for k in 0..<t { for m in 0..<80 { chunk[m * t + k] = f[(a + k) * 80 + m] } }
                var len = Int64(t)
                let v = try ORTValue(tensorData: NSMutableData(bytes: &chunk, length: chunk.count * 4), elementType: .float, shape: [1, 80, NSNumber(value: t)])
                let l = try ORTValue(tensorData: NSMutableData(bytes: &len, length: 8), elementType: .int64, shape: [1])
                let r = try ears.run(withInputs: ["audio_signal": v, "length": l], outputNames: ["logprobs"], runOptions: nil)
                guard let o = r["logprobs"] else { throw Failure(text: "Ascolto non riuscito") }
                let d = try o.tensorData() as Data
                let w = out.width, rows = d.count / 4 / w
                let from = (i - a) / 8, want = (min(n, i + piece) - i + 7) / 8, to = min(rows, from + want)
                guard to > from else { return }
                d.withUnsafeBytes { p in out.p.append(contentsOf: p.bindMemory(to: Float.self)[(from * w)..<(to * w)]) }
                out.frames += to - from
            }
            i += piece
        }
        return out
    }

    // MARK: Aggancio

    private static let digits = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]

    static func words(_ line: String) -> [String] {
        let s = line.replacingOccurrences(of: "\\[[^\\]]*\\]", with: " ", options: .regularExpression).lowercased().decomposedStringWithCanonicalMapping
        var out: [String] = [], now = ""
        func close() { if !now.isEmpty { out.append(now); now = "" } }
        for c in s.unicodeScalars {
            switch c {
            case "a"..."z": now.unicodeScalars.append(c)
            case "'", "\u{2019}": now += "'"
            case "0"..."9": close(); out.append(digits[Int(c.value) - 48])
            case "\u{300}"..."\u{36F}": break
            default: close()
            }
        }
        close()
        return out
    }

    private func pieces(_ word: String) -> [Int] {
        let t = Array("\u{2581}" + word)
        var r: [Int] = [], i = 0
        while i < t.count {
            var n = min(longest, t.count - i), hit = false
            while n > 0 {
                if let k = ids[String(t[i..<(i + n)])] { r.append(k); i += n; hit = true; break }
                n -= 1
            }
            if !hit { i += 1 }
        }
        return r
    }

    /// Viterbi: ogni sillaba al suo posto, in ordine. Tra una riga e l'altra puo' esserci voce che nel testo non c'e'.
    private func place(_ lines: [String], in h: Heard) throws -> [Row?] {
        var tok: [Int] = [], own: [Int] = []
        for (r, l) in lines.enumerated() { for w in TempoEngine.words(l) { for k in pieces(w) { tok.append(k); own.append(r) } } }
        let n = tok.count, T = h.frames, K = 2 * n + 1
        guard n > 0, T > n else { return lines.map { _ in nil } }
        // Per ogni sillaba usata, la probabilita' senza badare alle maiuscole.
        let used = Array(Set(tok)), slot = Dictionary(uniqueKeysWithValues: used.enumerated().map { ($1, $0) }), U = used.count
        var e = [Float](repeating: 0, count: T * U), blk = [Float](repeating: 0, count: T), free = blk
        h.p.withUnsafeBufferPointer { p in
            for t in 0..<T {
                let row = p.baseAddress! + t * h.width
                var top: Float = 0, at: vDSP_Length = 0
                vDSP_maxvi(row, 1, &top, &at, vDSP_Length(h.width))
                blk[t] = row[blank]
                free[t] = Int(at) == blank ? 0 : -2.2
                for (j, k) in used.enumerated() {
                    let g = twins[k] ?? [k]
                    if g.count == 1 { e[t * U + j] = row[k] } else {
                        let m = g.map { row[$0] }.max()!
                        e[t * U + j] = m + log(g.reduce(Float(0)) { $0 + exp(row[$1] - m) })
                    }
                }
            }
        }
        let col = tok.map { slot[$0]! }
        var open = [Bool](repeating: false, count: n + 1), twin = [Bool](repeating: false, count: n)
        open[0] = true; open[n] = true
        for i in 1..<max(1, n) { if own[i] != own[i - 1] { open[i] = true }; twin[i] = tok[i] == tok[i - 1] }
        let low = -1e9
        var D = [Double](repeating: low, count: K), N = D, back = [UInt8](repeating: 0, count: T * K)
        for t in 0..<T {
            if t % 200 == 0, Task.isCancelled { throw CancellationError() }
            for k in 0..<K {
                var m = t == 0 ? (k == 0 ? 0 : low) : D[k], b: UInt8 = 0
                if t == 0 { if k == 1 { m = 0; b = 1 } } else {
                    if k > 0, D[k - 1] > m { m = D[k - 1]; b = 1 }
                    if k > 1, k % 2 == 1, !twin[k / 2], D[k - 2] > m { m = D[k - 2]; b = 2 }
                }
                let s = k % 2 == 1 ? e[t * U + col[k / 2]] : (open[k / 2] ? max(blk[t], free[t]) : blk[t])
                N[k] = m + Double(s)
                back[t * K + k] = b
            }
            swap(&D, &N)
        }
        var k = D[K - 1] >= D[K - 2] ? K - 1 : K - 2
        var a = [Int](repeating: -1, count: lines.count), z = a, sum = [Double](repeating: 0, count: lines.count), num = a.map { _ in 0 }
        for t in stride(from: T - 1, through: 0, by: -1) {
            if k % 2 == 1 {
                let r = own[k / 2]
                if z[r] < 0 { z[r] = t }
                a[r] = t; sum[r] += Double(e[t * U + col[k / 2]]); num[r] += 1
            }
            k = max(0, k - Int(back[t * K + k]))
        }
        return lines.indices.map { r in a[r] < 0 ? nil : Row(start: Double(a[r]) * 0.08, end: Double(z[r] + 1) * 0.08, score: sum[r] / Double(max(1, num[r]))) }
    }
}

/// Lettura dell'audio e caratteristiche per le reti.
enum Sound {
    /// Stereo a 44100.
    static func read(_ url: URL) throws -> [[Float]] {
        let f = try AVAudioFile(forReading: url)
        guard let out = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2), let c = AVAudioConverter(from: f.processingFormat, to: out),
              let inb = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 65536), let outb = AVAudioPCMBuffer(pcmFormat: out, frameCapacity: 65536) else { throw TempoEngine.Failure(text: "Audio non leggibile") }
        var r: [[Float]] = [[], []]
        for i in 0..<2 { r[i].reserveCapacity(Int(Double(f.length) * 44100 / f.processingFormat.sampleRate) + 4096) }
        var over = false
        while true {
            var err: NSError?
            let s = c.convert(to: outb, error: &err) { _, st in
                if over || f.framePosition >= f.length { over = true; st.pointee = .endOfStream; return nil }
                do { try f.read(into: inb) } catch { over = true }
                if inb.frameLength == 0 { over = true }
                st.pointee = over ? .endOfStream : .haveData
                return over ? nil : inb
            }
            if outb.frameLength > 0, let p = outb.floatChannelData {
                for i in 0..<2 { r[i].append(contentsOf: UnsafeBufferPointer(start: p[i], count: Int(outb.frameLength))) }
            }
            if s == .endOfStream || s == .error || (s == .inputRanDry && over) { break }
        }
        return r
    }

    /// Mono a 16000.
    static func mono16(_ x: [[Float]]) throws -> [Float] {
        guard let a = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1), let b = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
              let c = AVAudioConverter(from: a, to: b), let inb = AVAudioPCMBuffer(pcmFormat: a, frameCapacity: 65536), let outb = AVAudioPCMBuffer(pcmFormat: b, frameCapacity: 32768) else { throw TempoEngine.Failure(text: "Audio non leggibile") }
        let n = x[0].count
        var at = 0, r: [Float] = []
        r.reserveCapacity(n * 160 / 441 + 1000)
        while true {
            var err: NSError?
            let s = c.convert(to: outb, error: &err) { _, st in
                guard at < n else { st.pointee = .endOfStream; return nil }
                let k = min(65536, n - at)
                let p = inb.floatChannelData![0]
                for i in 0..<k { p[i] = (x[0][at + i] + x[1][at + i]) / 2 }
                inb.frameLength = AVAudioFrameCount(k); at += k
                st.pointee = .haveData
                return inb
            }
            if outb.frameLength > 0 { r.append(contentsOf: UnsafeBufferPointer(start: outb.floatChannelData![0], count: Int(outb.frameLength))) }
            if s == .endOfStream || s == .error || (s == .inputRanDry && at >= n) { break }
        }
        return r
    }

    /// 80 bande ogni 10 ms, come durante l'addestramento della rete. Ogni banda ha media 0 e scarto 1 su tutta la canzone.
    static func mel(_ x: [Float]) -> [Float] {
        let n = x.count, frames = (n + 80) / 160
        guard n > 512, let fft = Spectrum(512) else { return [] }
        let win = (0..<400).map { Float(pow(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / 399), 0.85)) }
        func m(_ f: Double) -> Double { 1127 * log(1 + f / 700) }
        let lo = m(20), step = (m(8000) - lo) / 81
        var bank: [(Int, [Float])] = []
        for b in 0..<80 {
            let l = lo + Double(b) * step, c = l + step, r = c + step
            var first = -1, w: [Float] = []
            for i in 0..<256 {
                let v = m(Double(i) * 16000 / 512)
                guard v > l, v < r else { continue }
                if first < 0 { first = i }
                w.append(Float(v <= c ? (v - l) / (c - l) : (r - v) / (r - c)))
            }
            bank.append((max(0, first), w))
        }
        var out = [Float](repeating: 0, count: frames * 80), buf = [Float](repeating: 0, count: 512), pow2 = [Float](repeating: 0, count: 257)
        var re = pow2, im = pow2
        for t in 0..<frames {
            let from = t * 160 - 120
            for i in 0..<400 {
                var k = from + i
                while k < 0 || k >= n { k = k < 0 ? -k - 1 : 2 * n - 1 - k }
                buf[i] = x[k] * 32768
            }
            var mean: Float = 0
            vDSP_meanv(buf, 1, &mean, 400)
            for i in 0..<400 { buf[i] -= mean }
            for i in stride(from: 399, to: 0, by: -1) { buf[i] -= 0.97 * buf[i - 1] }
            buf[0] -= 0.97 * buf[0]
            for i in 0..<400 { buf[i] *= win[i] }
            for i in 400..<512 { buf[i] = 0 }
            fft.forward(buf, &re, &im)
            for i in 0..<257 { pow2[i] = re[i] * re[i] + im[i] * im[i] }
            for b in 0..<80 {
                var s: Float = 0
                let (f, w) = bank[b]
                for i in 0..<w.count { s += w[i] * pow2[f + i] }
                out[t * 80 + b] = log(max(s, 1.1920929e-07))
            }
        }
        for b in 0..<80 {
            var s = 0.0, q = 0.0
            for t in 0..<frames { let v = Double(out[t * 80 + b]); s += v; q += v * v }
            let a = s / Double(frames), d = sqrt(max(0, q / Double(frames) - a * a)) + 1e-5
            for t in 0..<frames { out[t * 80 + b] = Float((Double(out[t * 80 + b]) - a) / d) }
        }
        return out
    }
}

/// Trasformata reale di lunghezza N (anche 3 per una potenza di 2), con la scala gia' sistemata.
final class Spectrum {
    let n: Int, h: Int
    private let f: vDSP_DFT_Setup, b: vDSP_DFT_Setup
    private var ar: [Float], ai: [Float], br: [Float], bi: [Float]
    private var gain: Float = 1

    init?(_ n: Int) {
        guard let f = vDSP_DFT_zrop_CreateSetup(nil, vDSP_Length(n), .FORWARD), let b = vDSP_DFT_zrop_CreateSetup(nil, vDSP_Length(n), .INVERSE) else { return nil }
        self.n = n; h = n / 2; self.f = f; self.b = b
        ar = .init(repeating: 0, count: n / 2); ai = ar; br = ar; bi = ar
        // La scala dell'inversa si ricava da un impulso.
        let one = [Float](repeating: 1, count: h + 1), zero = [Float](repeating: 0, count: h + 1)
        var y = [Float](repeating: 0, count: n)
        inverse(one, zero, &y)
        gain = 1 / y[0]
    }
    deinit { vDSP_DFT_DestroySetup(f); vDSP_DFT_DestroySetup(b) }

    func forward(_ x: [Float], _ re: inout [Float], _ im: inout [Float]) {
        for i in 0..<h { ar[i] = x[2 * i]; ai[i] = x[2 * i + 1] }
        vDSP_DFT_Execute(f, ar, ai, &br, &bi)
        for i in 1..<h { re[i] = br[i] * 0.5; im[i] = bi[i] * 0.5 }
        re[0] = br[0] * 0.5; im[0] = 0; re[h] = bi[0] * 0.5; im[h] = 0
    }

    func inverse(_ re: [Float], _ im: [Float], _ y: inout [Float]) {
        for i in 1..<h { ar[i] = re[i]; ai[i] = im[i] }
        ar[0] = re[0]; ai[0] = re[h]
        vDSP_DFT_Execute(b, ar, ai, &br, &bi)
        for i in 0..<h { y[2 * i] = br[i] * gain; y[2 * i + 1] = bi[i] * gain }
    }
}

/// Toglie la base e lascia la voce.
final class Splitter {
    private let N = 6144, hop = 1024, F = 3072, T = 256
    private let cpu: ORTSession
    private var fast: ORTSession?
    private(set) var note = "processore"
    private let fft: Spectrum, win: [Float]
    private var checked = false

    init(env: ORTEnv, path: String) throws {
        let o = try ORTSessionOptions()
        try o.setIntraOpNumThreads(Int32(min(4, max(2, ProcessInfo.processInfo.activeProcessorCount - 2))))
        try o.setGraphOptimizationLevel(.all)
        cpu = try ORTSession(env: env, modelPath: path, sessionOptions: o)
        guard let f = Spectrum(6144) else { throw TempoEngine.Failure(text: "Memoria insufficiente") }
        fft = f
        win = (0..<6144).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / 6144)) }
        #if !targetEnvironment(simulator)
        // Il chip dedicato e' piu' veloce. Se una volta l'app si e' chiusa provandolo, non si riprova.
        let d = UserDefaults.standard
        if ORTIsCoreMLExecutionProviderAvailable(), !d.bool(forKey: "chipNo"), !d.bool(forKey: "chipInProva") {
            d.set(true, forKey: "chipInProva")
            if let q = try? ORTSessionOptions(), (try? q.appendCoreMLExecutionProvider(with: ORTCoreMLExecutionProviderOptions())) != nil {
                fast = try? ORTSession(env: env, modelPath: path, sessionOptions: q)
            }
            if fast == nil { d.set(false, forKey: "chipInProva"); d.set(true, forKey: "chipNo") }
        } else if d.bool(forKey: "chipInProva") { d.set(true, forKey: "chipNo"); d.set(false, forKey: "chipInProva") }
        #endif
    }

    private func run(_ s: ORTSession, _ x: inout [Float]) throws -> [Float] {
        let v = try ORTValue(tensorData: NSMutableData(bytes: &x, length: x.count * 4), elementType: .float, shape: [1, 4, 3072, 256])
        guard let o = try s.run(withInputs: ["input": v], outputNames: ["output"], runOptions: nil)["output"] else { throw TempoEngine.Failure(text: "Separazione non riuscita") }
        let d = try o.tensorData() as Data
        return d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    /// Il primo pezzo si fa in tutti e due i modi: il chip resta solo se da' lo stesso risultato in meno tempo.
    private func net(_ x: inout [Float]) throws -> [Float] {
        guard let f = fast else { return try run(cpu, &x) }
        if checked { return try run(f, &x) }
        checked = true
        let a = Date(), slow = try run(cpu, &x), b = Date()
        _ = try? run(f, &x)
        let c = Date(), quick = try? run(f, &x), e = Date()
        UserDefaults.standard.set(false, forKey: "chipInProva")
        var diff = 0.0, all = 1e-9
        if let q = quick, q.count == slow.count { for i in stride(from: 0, to: q.count, by: 7) { diff += Double(abs(q[i] - slow[i])); all += Double(abs(slow[i])) } } else { diff = 1; all = 1 }
        if !(diff / all < 0.05) || e.timeIntervalSince(c) > b.timeIntervalSince(a) * 0.9 { fast = nil; UserDefaults.standard.set(true, forKey: "chipNo") } else { note = "chip" }
        return slow
    }

    func voice(_ x: [[Float]], stop: () -> Bool) throws -> [[Float]] {
        let size = hop * (T - 1), edge = N / 2, step = size - 2 * edge, L = x[0].count
        var out: [[Float]] = [[], []]
        for c in 0..<2 { out[c].reserveCapacity(L + step) }
        var at = 0
        while at < L {
            if stop() { throw CancellationError() }
            try autoreleasepool {
                var inp = [Float](repeating: 0, count: 4 * F * T)
                var re = [Float](repeating: 0, count: N / 2 + 1), im = re, buf = [Float](repeating: 0, count: N)
                for c in 0..<2 {
                    // La canzone parte "edge" campioni dopo; fuori c'e' silenzio, ai bordi del pezzo lo specchio.
                    func s(_ i: Int) -> Float {
                        var k = i
                        if k < 0 { k = -k } else if k >= size { k = 2 * size - 2 - k }
                        let g = at + k - edge
                        return g >= 0 && g < L ? x[c][g] : 0
                    }
                    for t in 0..<T {
                        for i in 0..<N { buf[i] = s(t * hop - edge + i) * win[i] }
                        fft.forward(buf, &re, &im)
                        for k in 3..<F { inp[(2 * c * F + k) * T + t] = re[k]; inp[((2 * c + 1) * F + k) * T + t] = im[k] }
                    }
                }
                let r = try net(&inp)
                guard r.count == inp.count else { throw TempoEngine.Failure(text: "Separazione non riuscita") }
                for c in 0..<2 {
                    var y = [Float](repeating: 0, count: size + N), w = y
                    for t in 0..<T {
                        for k in 0..<F { re[k] = r[(2 * c * F + k) * T + t]; im[k] = r[((2 * c + 1) * F + k) * T + t] }
                        re[F] = 0; im[F] = 0
                        fft.inverse(re, im, &buf)
                        for i in 0..<N { y[t * hop + i] += buf[i] * win[i]; w[t * hop + i] += win[i] * win[i] }
                    }
                    for i in edge..<(edge + step) { let j = i + edge; out[c].append(y[j] / max(w[j], 1e-8)) }
                }
            }
            at += step
        }
        for c in 0..<2 { out[c].removeLast(max(0, out[c].count - L)) }
        return out
    }
}
