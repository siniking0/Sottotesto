import SwiftUI

/// Tutte le uscite di un tipo (solo SoundCloud, solo YouTube, CD...): quelle che hai e quelle da recuperare.
struct OutsideView: View {
    @EnvironmentObject var library: Library
    let code: String
    @State private var kind = 0
    @State private var query = ""
    @State private var missing: [Miss] = []

    struct Miss: Identifiable {
        let id: Int
        let title: String
        let seconds: Double
        let date: String
        let year: String
        let order: Int
        let place: String
    }

    var body: some View {
        let q = TextTools.key(query)
        let mine = library.songs.filter { $0.badge == code }.sorted { ($0.order ?? 0, $0.title) > ($1.order ?? 0, $1.title) }
        let have = q.isEmpty ? mine : mine.filter { TextTools.key($0.title).contains(q) }
        let lost = q.isEmpty ? missing : missing.filter { TextTools.key($0.title).contains(q) }
        List {
            Section {
                Picker("Elenco", selection: $kind) { Text("Mancano \(missing.count)").tag(0); Text("Le hai \(mine.count)").tag(1) }
                    .pickerStyle(.segmented).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            if kind == 0 {
                if missing.isEmpty { Text("Non ne manca nessuna.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
                ForEach(years(lost), id: \.self) { y in
                    Text(y).font(.title3.bold()).padding(.top, 8).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    ForEach(lost.filter { $0.year == y }) { m in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(m.title).lineLimit(2)
                                Text([m.place, m.date].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            if m.seconds > 0 { Text(TextTools.time(m.seconds)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                        }
                        .textSelection(.enabled)
                        .glassCard()
                    }
                }
            } else {
                if mine.isEmpty { Text("Non ne hai ancora nessuna.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
                ForEach(have) { SongRow(song: $0, list: have) }
            }
        }
        .listStyle(.plain).glassPage()
        .navigationTitle(Badge.meaning[code] ?? code).navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Titolo")
        .toolbar {
            if !missing.isEmpty {
                ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Condividi l'elenco delle mancanti")
            }
        }
        .task(id: library.songs.count) { missing = library.outside(code) }
    }

    private func years(_ list: [Miss]) -> [String] {
        var out: [String] = []
        for m in list where !out.contains(m.year) { out.append(m.year) }
        return out
    }

    private var text: String {
        "\(Badge.meaning[code] ?? code), mancano \(missing.count):\n" + missing.map { "\($0.title) (\(TextTools.time($0.seconds)))" + ($0.date.isEmpty ? "" : ", " + $0.date) }.joined(separator: "\n")
    }
}

extension Library {
    /// Le uscite di questo tipo che non hai. Contano titolo e durata, come per il resto della raccolta.
    func outside(_ code: String) -> [OutsideView.Miss] {
        var own: [String: [Double]] = [:]
        for s in songs { for k in Set(Periods.keys(s.title) + (s.names ?? []).flatMap { Periods.keys($0) }) { own[k, default: []].append(s.duration) } }
        return periods.entries.enumerated().compactMap { n, e -> OutsideView.Miss? in
            guard e.r, e.st == code else { return nil }
            // Senza durata nel tracker basta il titolo.
            if e.k.contains(where: { k in (own[k] ?? []).contains { e.s == 0 || abs($0 - e.s) <= 4 } }) { return nil }
            let place = e.x ?? ""
            let year = e.n > 10000 ? String(e.n / 10000) : "Senza data"
            return .init(id: n, title: (e.a.first ?? "") + (e.v.isEmpty ? "" : " [\(e.v)]"), seconds: e.s, date: e.d, year: year, order: e.n, place: place == "SoundCloud e altro" ? "" : place)
        }
        .sorted { ($0.order, $0.title) > ($1.order, $1.title) }
    }
}
