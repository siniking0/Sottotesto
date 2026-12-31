import Foundation

/// Elenco dei periodi, ricavato dal tracker: nomi alternativi, durata e data di creazione (non del leak).
struct Periods: Sendable {
    struct Entry: Decodable, Sendable {
        let k: [String]    // titoli in forma confrontabile
        let a: [String]    // titoli leggibili
        let v: String      // versione, es. V2
        let e: String      // periodo dettagliato
        let s: Double      // durata
        let d: String      // data scritta
        let n: Int         // data per ordinare
        let r: Bool        // uscita ufficialmente: in quel caso la data è quella di uscita
        var p: String? = nil     // produttori
        var w: [String]? = nil   // autori
        var x: String? = nil     // disco, solo per le pubblicate
        var tr: Int? = nil       // numero di traccia, 0 se non sta in un disco
        var st: String? = nil    // sigla se non e' in streaming ufficiale: SC, YT, CD, DG, OFF, PERSA
    }
    struct DiscInfo: Decodable, Sendable {
        let name: String
        let date: String
        let order: Int
    }
    struct Track: Identifiable, Sendable {
        let id: Int
        let title: String
        let seconds: Double
    }
    struct Disc: Identifiable, Sendable {
        let name: String
        let date: String
        let order: Int
        let tracks: [Track]
        var id: String { name }
    }
    struct Group: Decodable, Sendable {
        let name: String
        let years: String
        let eras: [String]
    }
    private struct Payload: Decodable {
        let version: Int
        let groups: [Group]
        let songs: [Entry]
        var discs: [DiscInfo]? = nil
    }
    struct Place: Sendable {
        var period: String
        var era: String?
        var date: String?
        var order: Int?
        var released: Bool
        var check: String?
        var names: [String]?
        var prod: String? = nil
        var writers: [String]? = nil
    }

    let version: Int
    let groups: [Group]
    let entries: [Entry]
    let discs: [Disc]
    private let index: [String: [Int]]
    private let groupOf: [String: String]
    /// Disco -> titoli usciti solo a pagamento, gia' pronti da confrontare.
    private let paidKeys: [String: Set<String>]

    static let empty = Periods(Payload(version: 0, groups: [], songs: []))
    static let address = URL(string: "https://raw.githubusercontent.com/siniking0/Sottotesto/main/Resources/periodi.json")!

    private init(_ p: Payload) {
        version = p.version
        groups = p.groups
        entries = p.songs
        var byDisc: [String: [Int: Track]] = [:]
        for s in p.songs {
            guard s.r, (s.st ?? "").isEmpty, let x = s.x, let n = s.tr, n > 0, byDisc[x]?[n] == nil else { continue }
            byDisc[x, default: [:]][n] = Track(id: n, title: s.a.first ?? "", seconds: s.s)
        }
        // Solo i dischi e le tracce che ci sono in streaming ufficiale.
        discs = (p.discs ?? []).compactMap { d in
            guard let t = byDisc[d.name] else { return nil }
            return Disc(name: d.name, date: d.date, order: d.order, tracks: t.values.sorted { $0.id < $1.id })
        }
        var i: [String: [Int]] = [:]
        for (n, x) in p.songs.enumerated() { for k in x.k { i[k, default: []].append(n) } }
        index = i
        var g: [String: String] = [:]
        for x in p.groups { for e in x.eras { g[e] = x.name }; g[x.name] = x.name }
        groupOf = g
        var paid: [String: Set<String>] = [:]
        for e in p.songs where e.r && ["CD", "DG"].contains(e.st ?? "") {
            if let x = e.x { paid[x, default: []].formUnion(Periods.keys(e.a.first ?? "")) }
        }
        paidKeys = paid
    }

    func isPaid(_ title: String, on disc: String) -> Bool {
        guard let k = paidKeys[disc] else { return false }
        return !k.isDisjoint(with: Periods.keys(title))
    }

    static func parse(_ d: Data) -> Periods? { decode(d) }

    private static func decode(_ d: Data) -> Periods? {
        (try? JSONDecoder().decode(Payload.self, from: d)).map { Periods($0) }
    }

    private static var saved: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("periodi.json")
    }

    static func load() -> Periods {
        let inside = Bundle.main.url(forResource: "periodi", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { decode($0) }
        let newer = (try? Data(contentsOf: saved)).flatMap { decode($0) }
        if let newer, newer.version > (inside?.version ?? 0) { return newer }
        return inside ?? .empty
    }

    static func download() async throws -> Periods {
        var r = URLRequest(url: address)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        let (d, answer) = try await URLSession.shared.data(for: r)
        guard (answer as? HTTPURLResponse)?.statusCode == 200, let p = decode(d), !p.entries.isEmpty else { throw URLError(.badServerResponse) }
        try d.write(to: saved, options: .atomic)
        return p
    }

    /// Quante canzoni di un'era si trovano in streaming ufficiale.
    func official(_ era: String) -> Int {
        Set(entries.filter { $0.r && ($0.st ?? "").isEmpty && groupOf[$0.e] == era }.map { $0.k.first ?? "" }).count
    }

    func group(of era: String) -> String { groupOf[era] ?? "Altre" }
    func years(_ group: String) -> String { groups.first(where: { $0.name == group })?.years ?? "" }
    func position(_ group: String) -> Int? { groups.firstIndex(where: { $0.name == group }) }
    func eras(_ group: String) -> [String] { groups.first(where: { $0.name == group })?.eras ?? [] }

    // MARK: titoli

    private static func sub(_ t: String, _ pattern: String, _ with: String = " ") -> String {
        t.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
    }

    static func key(_ t: String) -> String {
        var x = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased()
        x = sub(x, "\\b(tha|the|da)\\b")
        x = sub(x, "ing\\b", "in")
        return sub(x, "[^a-z0-9]", "")
    }

    private static let junk = #"(?i)「[^」]*」|＊[^＊]*＊|\b(exclusive|undefined|extended|snippet|unreleased|official|offical|audio|lyrics|hq|cdq|leak|leaked|full|original|midnight arcade|new leak|yeat|og|solo|only|remastered|open|era|visualizer|visualzz)\b|[+＋].*$|@\S+"#

    static func keys(_ title: String) -> [String] {
        var b = title.replacingOccurrences(of: "%20", with: " ").replacingOccurrences(of: "_", with: " ")
        b = sub(b, "(?i)\\.(mp3|m4a|mp4|wav|webm|mkv)\\b", "")
        b = sub(b, "\\[[^\\]]*\\]|\\([^)]*\\)?")
        b = sub(b, "(?i)\\bprod\\b.*$|\\b(ft|feat)\\b.*$")
        b = sub(b, "(?i)\\bv\\d+\\b")
        b = sub(b, "-2\\s*$", "")
        b = b.trimmingCharacters(in: .whitespaces)
        func slashes(_ t: String) -> [String] { t.components(separatedBy: CharacterSet(charactersIn: "⧸/")).filter { !$0.isEmpty } }
        var parts = [b] + slashes(b)
        // Anche il nome con le parentesi: "Money N Drugs (YEAT REMIX)" nel tracker si chiama cosi'.
        var whole = title.replacingOccurrences(of: "_", with: " ")
        whole = sub(whole, "\\[[^\\]]*\\]|(?i)\\((?:prod|reprod|feat|ft|with|unreleased|official|leak)[^)]*\\)?")
        whole = sub(whole, "(?i)\\bprod\\b.*$")
        if whole.contains("(") { parts.append(sub(whole, "(?i)^\\W*yeat\\s*[-–—]\\s*")) }
        if let r = b.range(of: "\\s+[-–—~]\\s*|(?<=\\w)-\\s+", options: .regularExpression) {
            let left = String(b[..<r.lowerBound])
            let right = String(b[r.upperBound...])
            parts += [right] + slashes(right)
            if right.lowercased().contains("yeat") { parts.append(left) }
        }
        var out: [String] = []
        for p in parts + parts.map({ sub($0, junk) }) {
            let k = key(p)
            if k.count > 1, k != "yeat", !out.contains(k) { out.append(k) }
        }
        return out
    }

    static func versionTag(_ t: String) -> String? {
        guard let r = t.range(of: "[\\[ (][vV]\\d+\\b", options: .regularExpression) else { return nil }
        return String(t[r].dropFirst()).uppercased()
    }

    private static func likeness(_ a: String, _ b: String) -> Double {
        if a.contains(b) || b.contains(a) { return 0.86 }
        let x = Array(a.utf8), y = Array(b.utf8)
        var p = Array(0...y.count)
        for i in 1...x.count {
            var q = [i]
            for j in 1...y.count { q.append(min(q[j - 1] + 1, p[j] + 1, p[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))) }
            p = q
        }
        return 1 - Double(p[y.count]) / Double(max(x.count, y.count))
    }

    /// La stessa canzone tra quelle pubblicate: stesso titolo e durata. Prima le tracce dei dischi.
    func release(title: String, file: String, duration s: Double) -> Entry? {
        guard s > 0 else { return nil }
        let version = Periods.versionTag(title + " " + file)
        var seen = Set<Int>()
        for k in Periods.keys(title) + Periods.keys(file) { for i in index[k] ?? [] { seen.insert(i) } }
        return seen.sorted().map { entries[$0] }.filter { $0.r && $0.s > 0 && abs($0.s - s) <= 2.5 }.min { a, b in
            func rank(_ x: Entry) -> (Int, Double, Int, Int, Double) {
                // Versione, poi durata (un secondo di tolleranza), poi streaming prima di CD e digitale.
                let gap = abs(x.s - s)
                return (version != nil && x.v != version ? 1 : 0, gap <= 1 ? 0 : gap.rounded(), (x.st ?? "").isEmpty ? 0 : 1, (x.tr ?? 0) > 0 ? 0 : 1, gap)
            }
            return rank(a) < rank(b)
        }
    }

    /// Numero di traccia di un titolo dentro un disco.
    func trackNumber(_ disc: String, _ title: String) -> Int? {
        for k in Periods.keys(title) { for i in index[k] ?? [] where entries[i].r && entries[i].x == disc { if let n = entries[i].tr, n > 0 { return n } } }
        return nil
    }

    /// Canzoni uscite solo su CD, vinile o in digitale per questo disco.
    func paid(_ disc: String) -> [Track] {
        entries.enumerated().filter { $0.element.r && $0.element.x == disc && ["CD", "DG"].contains($0.element.st ?? "") }
            .map { Track(id: $0.offset, title: $0.element.a.first ?? "", seconds: $0.element.s) }
    }

    /// Autori della versione uscita, per titolo: servono quando la versione inedita non li indica.
    func releasedWriters(title: String, file: String) -> [String]? {
        for k in Periods.keys(title) + Periods.keys(file) where k.count > 3 {
            for i in index[k] ?? [] { if let w = entries[i].w { return w } }
        }
        return nil
    }

    // MARK: abbinamento

    func place(title: String, file: String, duration s: Double, album: String) -> Place? {
        var ks = Periods.keys(title)
        for k in Periods.keys(file) where !ks.contains(k) { ks.append(k) }
        let version = Periods.versionTag(title + " " + file)
        var hits: [Int] = []
        for k in ks { for i in index[k] ?? [] where !hits.contains(i) { hits.append(i) } }
        func wrong(_ x: Entry) -> Int { version != nil && x.v != version ? 1 : 0 }
        func gap(_ x: Entry) -> Double { x.s > 0 && s > 0 ? abs(x.s - s) : 9999 }
        func full(_ x: Entry, _ check: String?) -> Place {
            Place(period: groupOf[x.e] ?? "Altre", era: x.e, date: x.d.isEmpty ? nil : x.d, order: x.n > 0 ? x.n : nil, released: x.r, check: check, names: x.a, prod: x.p, writers: x.w)
        }
        let found = hits.map { entries[$0] }

        if let g = groupOf[album] {
            let same = found.filter { groupOf[$0.e] == g }
            let best = same.min { a, b in
                let x = (a.e == album ? 0 : 1, wrong(a), gap(a)), y = (b.e == album ? 0 : 1, wrong(b), gap(b))
                return x < y
            }
            let isEra = groups.contains { $0.eras.contains(album) }
            if let best, gap(best) <= 2.5 || (version != nil && wrong(best) == 0) {
                var p = full(best, nil)
                if isEra { p.era = album }
                return p
            }
            return Place(period: g, era: isEra ? album : nil, date: nil, order: nil, released: false, check: nil, names: nil)
        }
        if let best = found.filter({ gap($0) <= 2.5 }).min(by: { a, b in
            (wrong(a), a.r ? 1 : 0, gap(a)) < (wrong(b), b.r ? 1 : 0, gap(b))
        }) { return full(best, nil) }
        if !found.isEmpty {
            guard (ks.map { $0.count }.max() ?? 0) > 3, let best = found.min(by: { (wrong($0), gap($0)) < (wrong($1), gap($1)) }) else { return nil }
            let one = Set(found.compactMap { groupOf[$0.e] }).count == 1
            // Durata diversa: il periodo è indicativo e la data non si mostra.
            return Place(period: groupOf[best.e] ?? "Altre", era: best.e, date: nil, order: nil, released: false,
                         check: one ? "Stesso titolo, durata diversa" : "Titolo presente in più periodi", names: nil)
        }
        guard s > 0 else { return nil }
        var best: Entry?
        var top = 0.8
        for k in ks where k.count >= 5 {
            for x in entries where gap(x) <= 1.6 {
                for q in x.k where q.count >= 5 {
                    let z = Periods.likeness(k, q)
                    if z > top { top = z; best = x }
                }
            }
        }
        return best.map { full($0, "Titolo simile, stessa durata") }
    }
}
