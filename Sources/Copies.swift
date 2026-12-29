import SwiftUI
import CryptoKit

/// Un gruppo di file con lo stesso identico contenuto: uno resta, gli altri sono copie.
struct CopyPlan: Identifiable, Sendable {
    let keep: Song
    let remove: [Song]
    var id: String { keep.id }
}

enum FileHash {
    static func of(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var sha = SHA256()
        while true {
            var more = false
            var failed = false
            autoreleasepool {
                do {
                    if let d = try h.read(upToCount: 1_048_576), !d.isEmpty {
                        sha.update(data: d)
                        more = true
                    }
                } catch { failed = true }
            }
            if failed { return nil }
            if !more { break }
        }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension Library {
    /// Stima veloce, senza leggere i file: stessa dimensione e stessa durata.
    var probableCopies: Int {
        songs.count - Set(songs.map { "\($0.size)|\(Int($0.duration * 10))" }).count
    }

    /// Le copie vere: contenuto uguale byte per byte.
    func findCopies(progress: @escaping (Int, Int) -> Void) async -> [CopyPlan] {
        let groups = Dictionary(grouping: songs, by: { $0.size }).values.filter { $0.count > 1 }
        let total = groups.reduce(0) { $0 + $1.count }
        var done = 0
        var plans: [CopyPlan] = []
        for g in groups {
            let hashed = await Task.detached(priority: .userInitiated) {
                g.compactMap { s -> (String, Song)? in FileHash.of(s.url).map { ($0, s) } }
            }.value
            for same in Dictionary(grouping: hashed, by: { $0.0 }).values where same.count > 1 {
                let list = same.map { $0.1 }.sorted { score($0) < score($1) }
                plans.append(CopyPlan(keep: list[0], remove: Array(list.dropFirst())))
            }
            done += g.count
            progress(done, total)
        }
        return plans.sorted { $0.keep.title.localizedStandardCompare($1.keep.title) == .orderedAscending }
    }

    /// Si tiene il file nella cartella "pulita": prima quelli senza " 2" nel percorso, poi il percorso piu' corto.
    private func score(_ s: Song) -> String {
        let parts = s.id.split(separator: "/").dropLast()
        let numbered = parts.filter { $0.range(of: " \\d+$", options: .regularExpression) != nil }.count
        return String(format: "%03d|%05d|", numbered, s.id.count) + s.id
    }

    func removeCopies(_ plans: [CopyPlan]) async -> (count: Int, bytes: Int, ids: [String]) {
        var count = 0
        var bytes = 0
        var ids: [String] = []
        let fm = FileManager.default
        for p in plans {
            // Mai cancellare se il file da tenere non c'e' piu'.
            guard fm.fileExists(atPath: p.keep.url.path) else { continue }
            for r in p.remove where r.id != p.keep.id {
                do { try fm.removeItem(at: r.url) } catch { continue }
                if favorites.contains(r.id) { favorites.remove(r.id); favorites.insert(p.keep.id) }
                if let t = LyricsStore.saved(r.id) {
                    if LyricsStore.saved(p.keep.id) == nil { try? setLyrics(t, for: p.keep) }
                    LyricsStore.remove(r.id)
                }
                count += 1
                bytes += r.size
                ids.append(r.id)
            }
        }
        forget(Set(ids))
        await Task.detached(priority: .utility) { Library.removeEmptyFolders() }.value
        return (count, bytes, ids)
    }

    nonisolated static func removeEmptyFolders() {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: []) else { return }
        var dirs: [URL] = []
        for case let u as URL in e where (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { dirs.append(u) }
        for d in dirs.sorted(by: { $0.path.count > $1.path.count }) {
            if let c = try? fm.contentsOfDirectory(atPath: d.path), c.isEmpty { try? fm.removeItem(at: d) }
        }
    }
}

struct CopiesView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @State private var plans: [CopyPlan]?
    @State private var working = false
    @State private var note = ""
    @State private var confirm = false

    private var extra: Int { (plans ?? []).reduce(0) { $0 + $1.remove.count } }
    private var bytes: Int { (plans ?? []).reduce(0) { $0 + $1.remove.reduce(0) { $0 + $1.size } } }

    var body: some View {
        List {
            Section {
                if working {
                    HStack(spacing: 10) { ProgressView(); Text(note) }
                } else if plans == nil {
                    Button("Cerca copie identiche") { Task { await search() } }.disabled(library.songs.isEmpty || library.busy)
                    if !note.isEmpty { Text(note).foregroundStyle(.secondary) }
                } else if extra == 0 {
                    Text("Nessuna copia identica.").foregroundStyle(.secondary)
                } else {
                    Text("\(extra) copie, \(size(bytes)) da liberare").font(.headline)
                    Button("Rimuovi le copie", role: .destructive) { confirm = true }
                }
            } footer: {
                Text("Vengono tolti solo i file uguali in tutto. Di ogni canzone ne resta sempre una, con i suoi preferiti e testi. Le versioni diverse (V1, V2) non si toccano.")
            }
            if let plans, !working, !plans.isEmpty {
                Section("Canzoni con copie: \(plans.count)") {
                    ForEach(plans) { p in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.keep.title).lineLimit(1)
                                Text(p.keep.album).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text("+\(p.remove.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .glassPage()
        .navigationTitle("Rimuovi copie").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Rimuovere \(extra) copie dal telefono?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Rimuovi \(extra) copie", role: .destructive) { Task { await remove() } }
        } message: { Text("Non si puo' annullare. Resta una copia di ogni canzone.") }
    }

    private func search() async {
        working = true
        note = "Confronto i file..."
        let found = await library.findCopies { done, total in note = "Confronto \(done) di \(total)" }
        plans = found
        note = ""
        working = false
    }

    private func remove() async {
        guard let list = plans else { return }
        working = true
        note = "Rimuovo..."
        let r = await library.removeCopies(list)
        for id in r.ids { player.stopIfPlaying(id) }
        plans = nil
        note = "Rimosse \(r.count) copie, liberati \(size(r.bytes)). Ora hai \(library.songs.count) canzoni."
        working = false
    }

    private func size(_ b: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file) }
}
