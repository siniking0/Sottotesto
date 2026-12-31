import SwiftUI

/// Un gruppo: una canzone resta, le altre vanno nel cestino.
struct CopyPlan: Identifiable, Sendable {
    let keep: Song
    let remove: [Song]
    var id: String { keep.id }
}

extension Library {
    /// Stesso audio, anche con titolo, copertina o testo diversi nel file.
    func findCopies(progress: @escaping (Int, Int) -> Void) async -> [CopyPlan] {
        var bySpan: [UInt64: [(Song, AudioData.Span)]] = [:]
        let all = songs
        for start in stride(from: 0, to: all.count, by: 60) {
            let part = Array(all[start..<min(start + 60, all.count)])
            let spans = await Task.detached(priority: .userInitiated) {
                part.compactMap { s -> (Song, AudioData.Span)? in AudioData.span(s.url).map { (s, $0) } }
            }.value
            for x in spans { bySpan[x.1.length, default: []].append(x) }
        }
        let groups = bySpan.values.filter { $0.count > 1 }
        let total = groups.reduce(0) { $0 + $1.count }
        var done = 0
        var plans: [CopyPlan] = []
        for g in groups {
            let hashed = await Task.detached(priority: .userInitiated) {
                g.compactMap { x -> (String, Song)? in AudioData.hash(x.0.url, x.1).map { ($0, x.0) } }
            }.value
            for same in Dictionary(grouping: hashed, by: { $0.0 }).values where same.count > 1 { plans.append(plan(same.map { $0.1 })) }
            done += g.count
            progress(done, total)
        }
        return ordered(plans)
    }

    /// Canzoni diverse solo per qualità o nome: stesso titolo (o stesso testo) e durata quasi uguale.
    func findSimilar(without gone: Set<String>, keepVersions: Bool) -> [CopyPlan] {
        var parent: [String: String] = [:]
        func top(_ x: String) -> String {
            var r = x
            while let p = parent[r], p != r { r = p }
            return r
        }
        var known: [String: Song] = [:]
        for g in duplicates() {
            let list = g.songs.filter { !gone.contains($0.id) }
            // Con versioni o remix diversi si resta separati.
            let parts = keepVersions ? Array(splitVersions(list).values) : [list]
            for p in parts where p.count > 1 {
                for s in p { known[s.id] = s; if parent[s.id] == nil { parent[s.id] = s.id } }
                for s in p.dropFirst() { parent[top(s.id)] = top(p[0].id) }
            }
        }
        return ordered(Dictionary(grouping: known.values, by: { top($0.id) }).values.filter { $0.count > 1 }.map { plan(Array($0)) })
    }

    private func splitVersions(_ list: [Song]) -> [String: [Song]] {
        func mark(_ s: Song) -> String {
            let t = (s.title + " " + (s.id as NSString).lastPathComponent).lowercased()
            return ["remix", "slowed", "sped", "reverb", "instrumental", "acapella", "bass", "remaster", "pitch", "demo", "extend", "new verse"]
                .filter { t.contains($0) }.joined(separator: ",")
        }
        var out: [String: [Song]] = [:]
        var loose: [Song] = []
        for s in list {
            if let v = Periods.versionTag(s.title + " " + (s.id as NSString).lastPathComponent) { out[v + "|" + mark(s), default: []].append(s) } else { loose.append(s) }
        }
        for s in loose {
            let m = mark(s)
            // Senza versione scritta: vale come quella con durata praticamente uguale.
            let near = out.first { k, v in k.hasSuffix("|" + m) && !k.hasPrefix("|") && v.contains { abs($0.duration - s.duration) <= 0.4 } }
            out[near?.key ?? "|" + m, default: []].append(s)
        }
        return out
    }

    private func ordered(_ p: [CopyPlan]) -> [CopyPlan] {
        p.sorted { $0.keep.title.localizedStandardCompare($1.keep.title) == .orderedAscending }
    }

    /// Resta la migliore: testo a tempo, poi preferita, poi qualità, poi cartella pulita.
    private func plan(_ list: [Song]) -> CopyPlan {
        func points(_ s: Song) -> (Int, Int, Int, Int, Int, Int) {
            let numbered = s.id.split(separator: "/").dropLast().filter { $0.range(of: " \\d+$", options: .regularExpression) != nil }.count
            let quality = s.duration > 0 ? Int(Double(s.size) * 8 / s.duration / 40_000) : 0
            return (s.official == nil ? 1 : 0, -s.lyrics, favorites.contains(s.id) ? 0 : 1, -quality, numbered, s.id.count)
        }
        let s = list.sorted { a, b in
            let x = points(a), y = points(b)
            return x == y ? a.id < b.id : x < y
        }
        return CopyPlan(keep: s[0], remove: Array(s.dropFirst()))
    }

    // MARK: cestino

    nonisolated static var bin: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Cestino", isDirectory: true)
    }

    func throwAway(_ plans: [CopyPlan]) async -> [String] {
        let fm = FileManager.default
        var ids: [String] = []
        for p in plans {
            // Mai togliere niente se la canzone da tenere non c'è più.
            guard fm.fileExists(atPath: p.keep.url.path) else { continue }
            for r in p.remove where r.id != p.keep.id {
                // Il testo migliore passa alla canzone che resta, anche se sta dentro il file.
                if let k = songs.first(where: { $0.id == p.keep.id }), r.lyrics > k.lyrics {
                    let t = await LyricsStore.load(id: r.id, url: r.url).raw
                    if !t.isEmpty { try? setLyrics(t, for: k) }
                }
                let to = Library.bin.appendingPathComponent(r.id)
                do {
                    try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
                    try fm.moveItem(at: r.url, to: to)
                } catch { continue }
                if favorites.contains(r.id) { favorites.insert(p.keep.id); favorites.remove(r.id) }
                Playlists.shared.replace(Library.moveKey(r), with: Library.moveKey(p.keep))
                Energy.shared.replace(Library.moveKey(r), with: Library.moveKey(p.keep))
                if let t = LyricsStore.saved(r.id), LyricsStore.saved(p.keep.id) == nil, p.keep.lyrics < 2 { try? setLyrics(t, for: p.keep) }
                ids.append(r.id)
            }
        }
        forget(Set(ids))
        Library.removeEmptyFolders()
        return ids
    }

    nonisolated static func binContent() -> (count: Int, bytes: Int) {
        guard let e = FileManager.default.enumerator(at: bin, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return (0, 0) }
        var c = 0
        var b = 0
        while let u = e.nextObject() as? URL {
            guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true else { continue }
            c += 1
            b += v.fileSize ?? 0
        }
        return (c, b)
    }

    func emptyBin() { try? FileManager.default.removeItem(at: Library.bin) }

    func restoreBin() async {
        let fm = FileManager.default
        let base = Library.bin.resolvingSymlinksInPath().path
        var files: [URL] = []
        if let e = fm.enumerator(at: Library.bin, includingPropertiesForKeys: [.isRegularFileKey]) {
            while let u = e.nextObject() as? URL {
                if (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { files.append(u) }
            }
        }
        for u in files {
            let path = u.resolvingSymlinksInPath().path
            guard path.hasPrefix(base + "/") else { continue }
            let to = Library.root.appendingPathComponent(String(path.dropFirst(base.count + 1)))
            try? fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !fm.fileExists(atPath: to.path) { try? fm.moveItem(at: u, to: to) }
        }
        if Library.binContent().count == 0 { emptyBin() }
        await refresh()
    }

    nonisolated static func removeEmptyFolders() {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: []) else { return }
        var dirs: [URL] = []
        while let u = e.nextObject() as? URL {
            if (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { dirs.append(u) }
        }
        for d in dirs.sorted(by: { $0.path.count > $1.path.count }) {
            if let c = try? fm.contentsOfDirectory(atPath: d.path), c.isEmpty { try? fm.removeItem(at: d) }
        }
    }
}

struct CopiesView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @AppStorage("tieniVersioni") private var keepVersions = true
    @State private var same: [CopyPlan] = []
    @State private var similar: [CopyPlan] = []
    @State private var ready = false
    @State private var working = false
    @State private var note = ""
    @State private var confirm = false
    @State private var confirmEmpty = false
    @State private var bin = (count: 0, bytes: 0)

    private var extra: Int { count(same) + count(similar) }

    var body: some View {
        List {
            Group {
                Section {
                    Toggle("Tieni versioni diverse (V1, V2, remix)", isOn: $keepVersions).disabled(working)
                    if working {
                        HStack(spacing: 10) { ProgressView(); Text(note) }
                    } else {
                        Button(ready ? "Cerca di nuovo" : "Cerca doppioni") { Task { await search() } }.disabled(library.songs.isEmpty || library.busy)
                        if ready && extra > 0 {
                            Button("Togli tutti i doppioni (\(extra))", role: .destructive) { confirm = true }.fontWeight(.semibold)
                        }
                        if !note.isEmpty { Text(note).foregroundStyle(.secondary) }
                    }
                } footer: {
                    Text("Di ogni canzone resta la migliore: prima la versione Released controllata, poi quella con il testo a tempo, poi quella di qualità più alta. Le altre vanno nel cestino.")
                }
                if bin.count > 0 && !working {
                    Section("Cestino: \(bin.count) canzoni, \(size(bin.bytes))") {
                        Button("Ripristina tutto") { Task { await restore() } }
                        Button("Svuota il cestino", role: .destructive) { confirmEmpty = true }
                    }
                }
                if ready && !working {
                    list("Stesso audio: \(count(same))", same)
                    list("Versioni simili: \(count(similar))", similar)
                }
            }
            .listRowBackground(Color.white.opacity(0.08))
        }
        .glassPage()
        .navigationTitle("Pulisci doppioni").navigationBarTitleDisplayMode(.inline)
        .task { bin = Library.binContent() }
        .onChange(of: keepVersions) { _ in if ready { rematch() } }
        .confirmationDialog("Mettere \(extra) canzoni nel cestino?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Togli \(extra) doppioni", role: .destructive) { Task { await clean() } }
        } message: { Text("Resteranno \(library.songs.count - extra) canzoni. Finché non svuoti il cestino puoi ripristinare.") }
        .confirmationDialog("Eliminare per sempre \(bin.count) canzoni?", isPresented: $confirmEmpty, titleVisibility: .visible) {
            Button("Svuota il cestino", role: .destructive) { library.emptyBin(); bin = Library.binContent(); note = "Cestino svuotato." }
        }
    }

    @ViewBuilder private func list(_ title: String, _ plans: [CopyPlan]) -> some View {
        if !plans.isEmpty {
            Section(title) {
                ForEach(plans) { p in
                    DisclosureGroup {
                        ForEach(p.remove) { r in line(r, "via", .orange) }
                    } label: { line(p.keep, "resta", .green) }
                }
            }
        }
    }

    private func line(_ s: Song, _ tag: String, _ color: Color) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).lineLimit(1)
                Text(s.album + " · " + TextTools.time(s.duration) + (s.lyrics == 2 ? " · testo a tempo" : s.lyrics == 1 ? " · testo" : "")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(tag).font(.caption.bold()).foregroundStyle(color)
        }
    }

    private func count(_ p: [CopyPlan]) -> Int { p.reduce(0) { $0 + $1.remove.count } }
    private func size(_ b: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file) }

    private func search() async {
        working = true
        note = "Leggo le canzoni..."
        same = await library.findCopies { done, total in note = "Confronto \(done) di \(total)" }
        rematch()
        ready = true
        working = false
        note = extra == 0 ? "Nessun doppione." : ""
    }

    private func rematch() {
        similar = library.findSimilar(without: Set(same.flatMap { $0.remove.map { $0.id } }), keepVersions: keepVersions)
    }

    private func clean() async {
        working = true
        note = "Sposto nel cestino..."
        defer { working = false }
        var ids = await library.throwAway(same)
        ids += await library.throwAway(similar)
        for id in ids { player.stopIfPlaying(id) }
        same = []
        similar = []
        ready = false
        bin = Library.binContent()
        note = "Tolti \(ids.count) doppioni. Ora hai \(library.songs.count) canzoni."
    }

    private func restore() async {
        working = true
        note = "Ripristino..."
        await library.restoreBin()
        bin = Library.binContent()
        note = "Ripristinate. Ora hai \(library.songs.count) canzoni."
        ready = false
        working = false
    }
}
