import Foundation

/// Ritrova, in un'altra versione della stessa canzone, il punto che stai ascoltando.
enum Match {
    struct Row { let t: Double; let s: String }

    private static func words(_ s: String) -> [String] {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    /// Quanto si somigliano due righe, da 0 a 1.
    private static func like(_ a: [String], _ b: [String]) -> Double {
        if a.isEmpty || b.isEmpty { return 0 }
        if a == b { return 1 }
        var left: [String: Int] = [:]
        for w in a { left[w, default: 0] += 1 }
        var same = 0
        for w in b { if let n = left[w], n > 0 { left[w] = n - 1; same += 1 } }
        return 2 * Double(same) / Double(a.count + b.count)
    }

    /// Il punto nell'altra versione. Nil: la riga non c'e', meglio partire dall'inizio.
    static func point(_ now: Double, from: [Row], length: Double, to: [Row], other: Double) -> Double? {
        let a = from.map { ($0.t, words($0.s)) }.filter { !$0.1.isEmpty }
        let b = to.map { ($0.t, words($0.s)) }.filter { !$0.1.isEmpty }
        let twin = length > 0 && abs(length - other) < 1.5 ? now : nil
        guard let a0 = a.first, let b0 = b.first else { return twin }
        guard let i = a.lastIndex(where: { $0.0 <= now + 0.15 }) else {
            // Prima che cominci la voce: stessa distanza dalla prima riga, se e' la stessa.
            return like(a0.1, b0.1) >= 0.6 ? max(0, b0.0 - (a0.0 - now)) : twin
        }
        func near(_ x: Int, _ y: Int) -> Double { a.indices.contains(x) && b.indices.contains(y) ? like(a[x].1, b[y].1) : 0 }
        var best: (score: Double, j: Int)?
        for j in b.indices {
            let s = near(i, j)
            guard s >= 0.6 else { continue }
            // I ritornelli si ripetono: contano le righe vicine, poi il punto della canzone.
            let score = 2 * s + near(i - 1, j - 1) + near(i + 1, j + 1) + 0.5 * (near(i - 2, j - 2) + near(i + 2, j + 2))
                - 1.5 * abs(Double(i) / Double(a.count) - Double(j) / Double(b.count))
            if score > (best?.score ?? -9) { best = (score, j) }
        }
        guard let j = best?.j else { return twin }
        let gap = j + 1 < b.count ? max(0, b[j + 1].0 - b[j].0 - 0.3) : 4
        return b[j].0 + min(max(0, now - a[i].0), gap)
    }
}
