import SwiftUI

/// Le versioni della stessa canzone stanno insieme: in testa l'ufficiale, se c'e', altrimenti la V1.
struct Families {
    let of: [String: String]        // canzone -> famiglia
    let members: [String: [String]] // famiglia -> canzoni

    private static let vague: Set<String> = ["untitled", "unknown", "intro", "outro", "freestyle", "demo", "snippet", "interlude", "new", "track", "senzatitolo"]
    @MainActor private static var keys: [String: String] = [:]

    @MainActor static func key(_ title: String) -> String {
        if let k = keys[title] { return k }
        let k = TextTools.key(TextTools.cleanTitle(title))
        let out = k.count < 2 || vague.contains(k) || Int(k) != nil && k.count < 3 ? "" : k
        keys[title] = out
        return out
    }

    @MainActor init(_ songs: [Song]) {
        // Titolo del file e titolo del tracker portano alla stessa famiglia ("margëlly" e "Money Twërk").
        var up: [String: String] = [:]
        func root(_ k: String) -> String {
            var x = k
            while let p = up[x], p != x { x = p }
            return x
        }
        for s in songs where s.check == nil {
            let a = Families.key(s.title), b = Families.key(s.names?.first ?? "")
            guard !a.isEmpty, !b.isEmpty, a != b else { continue }
            let x = root(a), y = root(b)
            if x != y { up[x] = y }
        }
        var o: [String: String] = [:], m: [String: [String]] = [:]
        for s in songs {
            let k = Families.key(s.title)
            let r = k.isEmpty ? "id:" + s.id : root(k)
            o[s.id] = r
            m[r, default: []].append(s.id)
        }
        of = o
        members = m
    }
}

extension Song {
    private var label: String { title + " " + ((id as NSString).lastPathComponent as NSString).deletingPathExtension }
    var versionNumber: Int? { Periods.versionTag(label).flatMap { Int($0.dropFirst()) } }
    var isRemix: Bool { label.range(of: "remix|mix\\)|rmx", options: [.regularExpression, .caseInsensitive]) != nil || Library.altered(label) }

    /// Ordine nella famiglia: ufficiale, edizioni a pagamento, V1, V2..., senza numero, poi remix e modificate.
    var versionRank: (Int, Int, Int) {
        if isReleased { return (0, 0, order ?? 0) }
        if isExtra { return (1, 0, order ?? 0) }
        if isRemix { return (4, versionNumber ?? 0, order ?? Int.max) }
        return (2, versionNumber ?? (order == nil ? 98 : 50), order ?? Int.max)
    }

    var versionName: String {
        if isReleased { return "Released" }
        if isExtra { return badge == "DG" ? "Edizione digitale" : "Edizione CD" }
        let v = versionNumber.map { "V\($0)" }
        if isRemix { return [v, "remix o modificata"].compactMap { $0 }.joined(separator: ", ") }
        return v ?? "Senza numero"
    }
}

extension Library {
    /// Tutte le versioni di una canzone, la principale per prima.
    func versions(_ s: Song) -> [Song] {
        guard let k = families.of[s.id], let ids = families.members[k], ids.count > 1 else { return [s] }
        let set = Set(ids)
        return songs.filter { set.contains($0.id) }.sorted { rank($0) < rank($1) }
    }

    func versionCount(_ s: Song) -> Int { families.of[s.id].flatMap { families.members[$0]?.count } ?? 1 }

    /// Un solo posto per canzone. Le ufficiali restano sempre; le altre si vedono solo se nell'elenco non c'e' l'ufficiale.
    func grouped(versionsOf list: [Song]) -> [Song] {
        guard UserDefaults.standard.object(forKey: "raggruppaVersioni") as? Bool ?? true else { return list }
        var best: [String: Song] = [:]
        for s in list {
            let k = families.of[s.id] ?? s.id
            if let b = best[k], rank(b) <= rank(s) { continue }
            best[k] = s
        }
        return list.filter { s in s.isReleased || best[families.of[s.id] ?? s.id]?.id == s.id }
    }
}

/// Il numero delle versioni accanto alla canzone: si tocca per sceglierne un'altra.
struct VersionsChip: View {
    let count: Int
    var body: some View {
        Label("\(count)", systemImage: "square.stack").font(.caption.weight(.semibold)).labelStyle(.titleAndIcon)
            .padding(.horizontal, 9).frame(minHeight: 28)
            .background(Color.white.opacity(0.13), in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
            .accessibilityLabel("\(count) versioni")
    }
}

struct VersionsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme
    @Environment(\.dismiss) private var dismiss
    /// Fissata all'apertura: se intanto la musica va avanti, si resta sulla canzone giusta.
    @State private var song: Song
    /// Aperta dal lettore: scegliere una versione non butta via l'elenco che stavi ascoltando.
    private let keepQueue: Bool
    init(song: Song, keepQueue: Bool = false) { _song = State(initialValue: song); self.keepQueue = keepQueue }

    var body: some View {
        let list = library.versions(song)
        NavigationStack {
            List {
                ForEach(list) { s in
                    Button { pick(s, list) } label: {
                        HStack(spacing: 12) {
                            SongThumb(song: s)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.versionName).font(.headline).foregroundStyle(player.current?.id == s.id ? theme.color : Color.primary)
                                Text(((s.id as NSString).lastPathComponent as NSString).deletingPathExtension).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                Text([s.isReleased || s.isExtra ? s.disc ?? s.group : s.era ?? s.group, s.made ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text(TextTools.time(s.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).glassCard()
                }
            }
            .listStyle(.plain).glassPage()
            .navigationTitle(list.first?.title ?? song.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Chiudi") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func pick(_ s: Song, _ list: [Song]) {
        // Se sta suonando una versione di questa canzone si cambia solo quella: la coda resta.
        if let c = player.current, list.contains(where: { $0.id == c.id }) { player.swap(to: s) } else if keepQueue { player.visit(s) } else { player.play(s, in: list) }
        dismiss()
    }
}
