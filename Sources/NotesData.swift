import Foundation

/// Le note del tracker, lette dal foglio pubblico direttamente dal telefono.
struct TrackRow: Codable, Sendable {
    var k: [String]   // titoli confrontabili
    var v: String     // versione
    var e: String     // periodo
    var r: Bool       // uscita
    var s: Double     // durata
    var t: String     // nota
}

enum NotesData {
    /// Un CSV con virgolette e a capo dentro le caselle.
    static func cells(_ d: Data) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], cell: [UInt8] = []
        var quoted = false, i = 0
        let b = [UInt8](d)
        func end() { row.append(String(decoding: cell, as: UTF8.self)); cell.removeAll(keepingCapacity: true) }
        while i < b.count {
            let c = b[i]
            if quoted {
                if c == 34 { if i + 1 < b.count, b[i + 1] == 34 { cell.append(34); i += 1 } else { quoted = false } } else { cell.append(c) }
            } else if c == 34 { quoted = true } else if c == 44 { end() } else if c == 10 { end(); rows.append(row); row = [] } else if c != 13 { cell.append(c) }
            i += 1
        }
        if !cell.isEmpty || !row.isEmpty { end(); rows.append(row) }
        return rows
    }

    private static func sub(_ s: String, _ p: String, _ w: String = "") -> String { s.replacingOccurrences(of: p, with: w, options: .regularExpression) }

    static func rows(_ d: Data, released: Bool) -> [TrackRow] {
        let all = cells(d)
        guard let h = all.prefix(6).firstIndex(where: { $0.map(head).contains("name") }) else { return [] }
        let names = all[h].map(head)
        func col(_ o: String...) -> Int? { o.lazy.compactMap { names.firstIndex(of: $0) }.first }
        guard let n = col("name"), let note = col("notes"), let era = col("rec. era", "era"), let len = col("track length", "length") else { return [] }
        return all[(h + 1)...].compactMap { r in
            func g(_ i: Int) -> String { i < r.count ? r[i].trimmingCharacters(in: .whitespacesAndNewlines) : "" }
            let lines = g(n).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard let first = lines.first, !g(note).isEmpty else { return nil }
            let plain = sub(first, "\\[[^\\]]*\\]").trimmingCharacters(in: .whitespaces)
            var t = [plain]
            if let x = plain.range(of: " - ") { t.append(String(plain[x.upperBound...])) }
            for l in lines.dropFirst() where l.hasPrefix("(") && l.range(of: "^\\((feat|prod|ref|with|\\?\\?\\?)", options: .regularExpression) == nil {
                t += l.trimmingCharacters(in: CharacterSet(charactersIn: "()")).components(separatedBy: ",")
            }
            var keys: [String] = []
            for k in t.map({ Periods.key($0) }) where !k.isEmpty && !keys.contains(k) { keys.append(k) }
            guard !keys.isEmpty else { return nil }
            let v = first.range(of: "\\[V\\d+\\]", options: .regularExpression).map { String(first[$0].dropFirst().dropLast()) } ?? ""
            let p = sub(g(len), "[^0-9:]").components(separatedBy: ":").compactMap { Double($0) }
            return TrackRow(k: keys, v: v, e: g(era), r: released, s: p.count == 2 ? p[0] * 60 + p[1] : 0, t: g(note))
        }
    }

    private static func head(_ c: String) -> String {
        sub(c.components(separatedBy: "(")[0], "\\s+", " ").trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Solo la storia della canzone: via le frasi su leak e vendite, i collegamenti e i nomi dei file.
    static func story(_ t: String) -> (file: String?, text: String) {
        var file: String?
        var out: [String] = []
        for l in t.components(separatedBy: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where !l.isEmpty {
            if l.range(of: "^[^:.]{0,40}(Filename|OG File|Metadata)[^:]{0,20}:", options: .regularExpression) != nil {
                if file == nil, l.hasPrefix("OG Filename"), let c = l.firstIndex(of: ":") { file = String(l[l.index(after: c)...]).trimmingCharacters(in: .whitespaces) }
                continue
            }
            // Dopo il punto deve venire una maiuscola: "Vol. 1" non si spezza.
            let marked = sub(l, "([.!?][\"”)]?)\\s+(?=[\"“(]?\\p{Lu})", "$1\n")
            let good = marked.components(separatedBy: "\n").filter {
                $0.range(of: "(?i)\\bleak(s|ed|ing|er|ers)?\\b|https?://|private ?b(ought|uy)|group ?b(ought|uy)|for sale|\\bsold\\b|UnreleasedSounds|Telegram|Discord|\\bsnippets?\\b.*\\bsurfaced", options: .regularExpression) == nil
            }
            if !good.isEmpty { out.append(good.joined(separator: " ")) }
        }
        return (file, out.joined(separator: "\n"))
    }

    /// La riga giusta: stessa durata, poi uscita o inedita, disco, versione, periodo.
    static func pick(_ rows: [TrackRow], seconds: Double, released: Bool, version: String?, disc: String?, era: String?) -> TrackRow? {
        func rank(_ x: TrackRow) -> [Double] {
            [x.r == released ? 0 : 1, disc.map { released && x.t.contains($0) ? 0 : 1 } ?? 0, version == nil || x.v == version ? 0 : 1, era == nil || x.e == era ? 0 : 1, abs(x.s - seconds)]
        }
        return rows.filter { $0.s > 0 && abs($0.s - seconds) <= 2.5 }.min { rank($0).lexicographicallyPrecedes(rank($1)) }
    }
}
