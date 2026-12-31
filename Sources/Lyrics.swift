import Foundation
import CryptoKit

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let time: Double?
    let text: String
}

struct LyricsDoc: Equatable {
    var lines: [LyricLine] = []
    var isSynced: Bool = false
    var raw: String = ""
    /// Righe scritte senza tempo dentro un testo a tempo: il lettore non sa quando mostrarle.
    var loose = 0
    var isEmpty: Bool { lines.isEmpty }

    /// In testa ai testi presi da un'altra versione della stessa canzone. Non si vede tra le righe.
    static let otherTag = "[re:altra versione]"
    static func isOther(_ raw: String) -> Bool { raw.hasPrefix(otherTag) }

    private static let stamp = try! NSRegularExpression(pattern: "\\[(\\d{1,3}):(\\d{2})(?:[.:](\\d{1,3}))?\\]")
    private static let idTag = try! NSRegularExpression(pattern: "^\\[(ar|al|ti|au|by|offset|re|ve|length|la):.*\\]$", options: [.caseInsensitive])

    static func parse(_ text: String) -> LyricsDoc {
        let clean = text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{0}", with: "")
        guard !clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return LyricsDoc() }

        var timed: [(Double, String)] = []
        var plain: [String] = []
        var loose = 0
        for sub in clean.components(separatedBy: "\n") {
            let line = sub.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            let full = NSRange(location: 0, length: ns.length)
            if idTag.firstMatch(in: line, range: full) != nil { continue }

            // Una riga può avere più tempi in testa: [00:10.00][01:20.00] testo
            var end = 0
            var times: [Double] = []
            for m in stamp.matches(in: line, range: full) {
                // Tra un tempo e l'altro ci puo' essere uno spazio.
                let gap = ns.substring(with: NSRange(location: end, length: m.range.location - end))
                if !gap.trimmingCharacters(in: .whitespaces).isEmpty { break }
                let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let sec = Double(ns.substring(with: m.range(at: 2))) ?? 0
                var frac = 0.0
                if m.range(at: 3).location != NSNotFound {
                    frac = Double("0." + ns.substring(with: m.range(at: 3))) ?? 0
                }
                times.append(min * 60 + sec + frac)
                end = m.range.location + m.range.length
            }
            var body = ns.substring(from: end).trimmingCharacters(in: .whitespaces)
            // Tempi parola per parola, <00:10.50>: non sono parole.
            if body.contains("<") {
                body = body.replacingOccurrences(of: "<\\d{1,3}:\\d{2}(?:[.:]\\d{1,3})?>", with: "", options: .regularExpression)
                    .replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            }
            // I titoletti tra quadre, tipo [Chorus], non contano.
            if times.isEmpty, body.replacingOccurrences(of: "\\[[^\\]]*\\]", with: "", options: .regularExpression).contains(where: { $0.isLetter || $0.isNumber }) { loose += 1 }
            for t in times { timed.append((t, body)) }
            plain.append(body)
        }

        if timed.count >= 2 {
            let sorted = timed.enumerated().sorted {
                $0.element.0 == $1.element.0 ? $0.offset < $1.offset : $0.element.0 < $1.element.0
            }
            let lines = sorted.enumerated().map { LyricLine(id: $0.offset, time: $0.element.element.0, text: $0.element.element.1) }
            return LyricsDoc(lines: lines, isSynced: true, raw: clean, loose: loose)
        }
        let lines = plain.enumerated().map { LyricLine(id: $0.offset, time: nil, text: $0.element) }
        return LyricsDoc(lines: lines, isSynced: false, raw: clean)
    }

    /// Lo stesso testo con i tempi spostati.
    func shifted(_ s: Double) -> LyricsDoc {
        guard s != 0, isSynced else { return self }
        var d = self
        d.lines = lines.map { LyricLine(id: $0.id, time: $0.time.map { max(0, $0 + s) }, text: $0.text) }
        return d
    }

    func index(at time: Double) -> Int? {
        guard isSynced else { return nil }
        var low = 0
        var high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if (lines[mid].time ?? 0) <= time + 0.15 { low = mid + 1 } else { high = mid }
        }
        return low > 0 ? low - 1 : nil
    }

    /// Impronta del testo senza tempi e punteggiatura: serve a trovare i doppioni.
    var fingerprint: String {
        let words = lines.map { TextTools.key($0.text) }.joined()
        guard words.count > 80 else { return "" }
        let digest = SHA256.hash(data: Data(words.utf8))
        return digest.prefix(10).map { String(format: "%02x", $0) }.joined()
    }
}

enum TextTools {
    /// Titolo confrontabile: senza accenti, parentesi, "prod." e simboli.
    static func key(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
            .map { String($0) }.joined()
    }

    static func cleanTitle(_ s: String) -> String {
        var t = s
        for p in ["\\[[^\\]]*\\]", "\\([^)]*\\)?", "(?i)\\bprod\\b.*$", "(?i)\\b(ft|feat)\\b.*$", "(?i)^\\W*yeat\\s*[-\\u2013\\u2014]\\s*", "(?i)\\bv\\d+\\b"] {
            t = t.replacingOccurrences(of: p, with: " ", options: .regularExpression)
        }
        t = t.replacingOccurrences(of: "^[^\\p{L}\\p{N}]+", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " -.!"))
    }

    static func time(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        let i = Int(s)
        return String(format: "%d:%02d", i / 60, i % 60)
    }
}

/// Ritocco a mano dei tempi di una canzone, in secondi. Il testo salvato non cambia.
enum Nudge {
    private static let key = "tempoMio"
    static func of(_ id: String) -> Double { (UserDefaults.standard.dictionary(forKey: key) as? [String: Double])?[id] ?? 0 }
    static func set(_ id: String, _ v: Double) {
        var d = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        guard d[id] != nil || abs(v) >= 0.01 else { return }
        d[id] = abs(v) < 0.01 ? nil : min(10, max(-10, v))
        UserDefaults.standard.set(d, forKey: key)
    }
}

/// Testi aggiunti a mano o trovati online. I file audio non vengono modificati.
enum LyricsStore {
    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Testi", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func file(_ id: String) -> URL {
        let name = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(name + ".txt")
    }

    static func saved(_ id: String) -> String? { try? String(contentsOf: file(id), encoding: .utf8) }

    static func save(_ text: String, for id: String) throws {
        try text.write(to: file(id), atomically: true, encoding: .utf8)
    }

    static func remove(_ id: String) { try? FileManager.default.removeItem(at: file(id)); try? FileManager.default.removeItem(at: before(id)) }

    /// Il testo com'era prima di essere messo a tempo.
    private static func before(_ id: String) -> URL { file(id).deletingPathExtension().appendingPathExtension("prima") }
    static func keep(_ text: String, for id: String) { if !text.hasPrefix(TempoHunt.tag) { try? text.write(to: before(id), atomically: true, encoding: .utf8) } }
    static func kept(_ id: String) -> String? { try? String(contentsOf: before(id), encoding: .utf8) }

    /// Ordine: testo salvato nell'app, file .lrc accanto alla canzone, testo dentro la canzone.
    static func load(id: String, url: URL) async -> LyricsDoc {
        if let s = saved(id) { return LyricsDoc.parse(s) }
        let lrc = url.deletingPathExtension().appendingPathExtension("lrc")
        if let s = try? String(contentsOf: lrc, encoding: .utf8) {
            let d = LyricsDoc.parse(s)
            if !d.isEmpty { return d }
        }
        if let s = await TagReader.lyrics(url) { return LyricsDoc.parse(s) }
        return LyricsDoc()
    }
}

enum OnlineLyrics {
    struct Record: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    /// Una scheda precisa di LRCLIB.
    static func record(_ id: Int) async throws -> String {
        var r = URLRequest(url: URL(string: "https://lrclib.net/api/get/\(id)")!)
        r.setValue("Sottotesto/1.0 (uso personale)", forHTTPHeaderField: "User-Agent")
        r.timeoutInterval = 20
        let (d, _) = try await URLSession.shared.data(for: r)
        let x = try JSONDecoder().decode(Record.self, from: d)
        return x.syncedLyrics ?? x.plainLyrics ?? ""
    }

    /// LRCLIB: archivio libero. Prova anche i titoli alternativi del tracker.
    /// Con "otherVersion", se non c'e' altro, prende il testo di una versione di durata diversa: senza tempi e segnalato.
    static func find(title: String, artist: String, duration: Double, other: [String] = [], otherVersion: Bool = false) async throws -> String? {
        var titles: [String] = []
        for t in [title] + other {
            // "Kankan - Zaza": conta anche solo il titolo.
            for v in [t] + (t.range(of: " - ", options: .backwards).map { [String(t[$0.upperBound...])] } ?? []) {
                let c = TextTools.cleanTitle(v)
                if !TextTools.key(c).isEmpty, !titles.contains(where: { TextTools.key($0) == TextTools.key(c) }) { titles.append(c) }
            }
        }
        let want = Set(titles.map { TextTools.key($0) })
        var best: (score: Double, text: String)?
        for t in titles.prefix(4) {
            for wide in [false, true] {
                if let f = try await search(t, want: want, artist: artist, duration: duration, wide: wide, otherVersion: otherVersion), f.score > (best?.score ?? 0) { best = f }
                if let b = best, b.score > 150 { return b.text }
                // La seconda domanda serve solo se la prima non ha dato niente di buono.
                if let b = best, b.score > 60 { break }
            }
        }
        return best?.text
    }

    /// Il testo a tempo si usa solo se la durata coincide.
    private static func search(_ t: String, want: Set<String>, artist: String, duration: Double, wide: Bool, otherVersion: Bool) async throws -> (score: Double, text: String)? {
        let a = artist.isEmpty ? "Yeat" : artist
        let plainTitle = t.folding(options: .diacriticInsensitive, locale: nil)
        var c = URLComponents(string: "https://lrclib.net/api/search")!
        c.queryItems = wide ? [URLQueryItem(name: "track_name", value: plainTitle), URLQueryItem(name: "artist_name", value: "Yeat")] : [URLQueryItem(name: "q", value: a + " " + plainTitle)]
        var r = URLRequest(url: c.url!)
        r.setValue("Sottotesto/1.0 (uso personale)", forHTTPHeaderField: "User-Agent")
        r.timeoutInterval = 20
        let (data, answer) = try await URLSession.shared.data(for: r)
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let list = try JSONDecoder().decode([Record].self, from: data)
        let who = TextTools.key(a)
        var best: (score: Double, text: String)?
        for x in list {
            guard want.contains(TextTools.key(TextTools.cleanTitle(x.trackName ?? ""))) else { continue }
            let by = TextTools.key(x.artistName ?? "")
            guard !by.isEmpty, by.contains(who) || who.contains(by) || by.contains("yeat") else { continue }
            let d = abs((x.duration ?? 0) - duration)
            var score = 0.0
            var text = ""
            if let s = x.syncedLyrics, !s.isEmpty, d <= 2.5 { score = 200 - d; text = s }
            else if let p = x.plainLyrics, !p.isEmpty, d <= 12 { score = 100 - d; text = p }
            else if otherVersion, duration >= 60, let p = x.plainLyrics, !p.isEmpty { score = max(1, 50 - d / 4); text = LyricsDoc.otherTag + "\n" + p }
            if score > (best?.score ?? 0) { best = (score, text) }
        }
        return best
    }
}
