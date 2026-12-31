import Foundation

/// Una canzone gia' pronta per la ricerca.
struct SearchRow: Sendable {
    let id: String
    let joined: String     // titolo, artista, periodo, era e altri nomi
    let titles: [String]
    let facts: String      // produttore, autori, data, anno, disco
}

/// Ricerca nella raccolta, senza internet: titolo, produttore, anno. Se non trova niente perdona qualche errore di battitura.
enum Finder {
    static func rows(_ songs: [Song]) -> [SearchRow] {
        songs.map { s in
            let year = s.order.flatMap { $0 > 10000 ? String($0 / 10000) : nil } ?? ""
            let some: [String] = [s.prod ?? "", s.made ?? "", year, s.disc ?? ""]
            let facts: [String] = some + (s.writers ?? []) + (s.outWriters ?? [])
            let names: [String] = s.names ?? []
            let titles = ([s.title] + names).map { TextTools.key(TextTools.cleanTitle($0)) }.filter { !$0.isEmpty }
            return SearchRow(id: s.id,
                             joined: TextTools.key(s.title + s.artist + s.group + (s.era ?? "") + names.joined()),
                             titles: Array(Set(titles)),
                             facts: facts.map { TextTools.key($0) }.joined(separator: "\n"))
        }
    }

    static func find(_ text: String, _ rows: [SearchRow]) -> [String] {
        let q = TextTools.key(text)
        guard !q.isEmpty else { return [] }
        let words = text.split(whereSeparator: { $0.isWhitespace }).map { TextTools.key(String($0)) }.filter { !$0.isEmpty }
        let direct = rows.filter { $0.joined.contains(q) }
        let seen = Set(direct.map { $0.id })
        // "bnyx 2022": ogni parola puo' stare in un posto diverso.
        let wide = rows.filter { r in !seen.contains(r.id) && words.allSatisfy { r.joined.contains($0) || r.facts.contains($0) } }
        let out = (direct + wide).map { $0.id }
        guard out.isEmpty, q.count >= 4 else { return out }
        let most = q.count < 8 ? 1 : 2, a = Array(q.utf8)
        return rows.filter { r in r.titles.contains { near(a, Array($0.utf8), most) } }.map { $0.id }
    }

    /// Vero se "q" sta in un punto qualsiasi di "t" con al massimo "most" errori.
    static func near(_ q: [UInt8], _ t: [UInt8], _ most: Int) -> Bool {
        guard t.count + most >= q.count else { return false }
        var row = [Int](repeating: 0, count: t.count + 1)
        for i in q.indices {
            var new = [i + 1]
            for j in t.indices {
                let swap = row[j] + (q[i] == t[j] ? 0 : 1)
                new.append(min(swap, min(new[j], row[j + 1]) + 1))
            }
            row = new
        }
        return (row.min() ?? .max) <= most
    }
}
