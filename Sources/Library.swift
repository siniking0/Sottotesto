import Foundation
import SwiftUI

struct Song: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var size: Int
    var modified: Double
    var lyrics: Int        // 0 nessuno, 1 semplice, 2 a tempo
    var fingerprint: String
    var home: String? = nil   // album di partenza, se spostata a mano

    var url: URL { Library.root.appendingPathComponent(id) }
}

struct Album: Identifiable {
    let name: String
    let songs: [Song]
    var id: String { name }
}

struct SongGroup: Identifiable {
    let id: String
    let reason: String
    let songs: [Song]
}

@MainActor
final class Library: ObservableObject {
    @Published private(set) var songs: [Song] = []
    @Published private(set) var status = ""
    @Published private(set) var busy = false
    @Published private(set) var coverVersion = 0
    @Published private(set) var importNote = ""
    @Published var favorites: Set<String> = [] {
        didSet { UserDefaults.standard.set(Array(favorites), forKey: "preferiti") }
    }

    nonisolated static var root: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    nonisolated static let audio: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "aif", "aiff"]

    private var cacheFile: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("libreria.json")
    }

    init() {
        favorites = Set(UserDefaults.standard.stringArray(forKey: "preferiti") ?? [])
        if let d = try? Data(contentsOf: cacheFile), let s = try? JSONDecoder().decode([Song].self, from: d) { songs = Library.sorted(s) }
    }

    var albums: [Album] {
        Dictionary(grouping: songs, by: { $0.album })
            .map { Album(name: $0.key, songs: $0.value) }
            .sorted {
                // "Altre" raccoglie le canzoni senza album: va in fondo.
                if ($0.name == "Altre") != ($1.name == "Altre") { return $1.name == "Altre" }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    /// Ordine alfabetico che ignora emoji e simboli iniziali; i titoli senza lettere vanno in fondo.
    nonisolated static func sorted(_ list: [Song]) -> [Song] {
        list.map { s -> (key: String, song: Song) in
            (s.title.replacingOccurrences(of: "^[^\\p{L}\\p{N}]+", with: "", options: .regularExpression), s)
        }
        .sorted { a, b in
            if a.key.isEmpty != b.key.isEmpty { return b.key.isEmpty }
            let r = a.key.localizedStandardCompare(b.key)
            return r == .orderedSame ? a.song.id < b.song.id : r == .orderedAscending
        }
        .map { $0.song }
    }

    // Gli spostamenti sono legati a nome e dimensione del file: valgono anche se la musica viene ricopiata.
    private static func moveKey(_ s: Song) -> String { (s.id as NSString).lastPathComponent + "|\(s.size)" }
    private var moves: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "spostamenti") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "spostamenti") }
    }

    func move(_ list: [AlbumMove]) {
        var m = moves
        var target: [String: String] = [:]
        for x in list { target[x.song.id] = x.album }
        songs = songs.map { s in
            guard let to = target[s.id] else { return s }
            var n = s
            let start = s.home ?? s.album
            n.album = to
            n.home = start == to ? nil : start
            m[Library.moveKey(s)] = start == to ? nil : to
            return n
        }
        moves = m
        store()
    }

    func undoMoves() {
        songs = songs.map { s in
            guard let h = s.home else { return s }
            var n = s
            n.album = h
            n.home = nil
            return n
        }
        moves = [:]
        store()
    }

    func forget(_ ids: Set<String>) {
        songs.removeAll { ids.contains($0.id) }
        store()
    }

    func coverChanged() { coverVersion += 1 }

    func album(_ name: String) -> Album { Album(name: name, songs: songs.filter { $0.album == name }) }

    func toggleFavorite(_ s: Song) {
        if favorites.contains(s.id) { favorites.remove(s.id) } else { favorites.insert(s.id) }
    }

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false; status = "" }
        status = "Cerco le canzoni..."
        let known = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let files = await Task.detached(priority: .userInitiated) { Library.listFiles() }.value
        var result: [Song] = []
        result.reserveCapacity(files.count)
        for (i, f) in files.enumerated() {
            if let old = known[f.id], old.size == f.size, old.modified == f.modified {
                result.append(old)
                continue
            }
            if i % 10 == 0 { status = "Leggo \(i + 1) di \(files.count)" }
            var fresh = await Library.read(f)
            if let to = moves[Library.moveKey(fresh)], to != fresh.album { fresh.home = fresh.album; fresh.album = to }
            result.append(fresh)
        }
        songs = Library.sorted(result)
        store()
    }

    struct FileEntry: Sendable {
        let id: String
        let size: Int
        let modified: Double
    }

    nonisolated static func listFiles() -> [FileEntry] {
        let base = root.resolvingSymlinksInPath()
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let e = FileManager.default.enumerator(at: base, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        var out: [FileEntry] = []
        for case let u as URL in e {
            guard audio.contains(u.pathExtension.lowercased()),
                  let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true, (v.fileSize ?? 0) > 0 else { continue }
            let path = u.resolvingSymlinksInPath().path
            guard path.hasPrefix(base.path + "/") else { continue }
            out.append(FileEntry(id: String(path.dropFirst(base.path.count + 1)), size: v.fileSize ?? 0,
                                 modified: v.contentModificationDate?.timeIntervalSince1970 ?? 0))
        }
        return out
    }

    nonisolated static func read(_ f: FileEntry) async -> Song {
        let url = root.appendingPathComponent(f.id)
        let tag = await TagReader.info(url)
        let doc = await LyricsStore.load(id: f.id, url: url)
        let folder = url.deletingLastPathComponent().lastPathComponent
        let parts = f.id.split(separator: "/")
        return Song(id: f.id,
                    title: tag.title.isEmpty ? url.deletingPathExtension().lastPathComponent : tag.title,
                    artist: tag.artist.isEmpty ? "Yeat" : tag.artist,
                    album: !tag.album.isEmpty ? tag.album : (parts.count > 1 ? folder : "Altre"),
                    duration: tag.duration, size: f.size, modified: f.modified,
                    lyrics: doc.isEmpty ? 0 : (doc.isSynced ? 2 : 1), fingerprint: doc.fingerprint)
    }

    func setLyrics(_ text: String, for song: Song) throws {
        try LyricsStore.save(text, for: song.id)
        guard let i = songs.firstIndex(where: { $0.id == song.id }) else { return }
        let d = LyricsDoc.parse(text)
        songs[i].lyrics = d.isEmpty ? 0 : (d.isSynced ? 2 : 1)
        songs[i].fingerprint = d.fingerprint
        store()
    }

    func delete(_ song: Song) {
        do { try FileManager.default.removeItem(at: song.url) } catch { return }
        LyricsStore.remove(song.id)
        favorites.remove(song.id)
        songs.removeAll { $0.id == song.id }
        store()
    }

    private func store() {
        if let d = try? JSONEncoder().encode(songs) { try? d.write(to: cacheFile, options: .atomic) }
    }

    /// Doppioni: stesso titolo e durata, oppure stesso testo e durata.
    func duplicates() -> [SongGroup] {
        var out: [SongGroup] = []
        var seen = Set<Set<String>>()
        func scan(_ dict: [String: [Song]], _ reason: String) {
            for (k, list) in dict where !k.isEmpty && list.count > 1 {
                let s = list.sorted { $0.duration < $1.duration }
                var run: [Song] = [s[0]]
                func close() {
                    let ids = Set(run.map { $0.id })
                    if run.count > 1, seen.insert(ids).inserted { out.append(SongGroup(id: reason + run[0].id, reason: reason, songs: run)) }
                }
                for x in s.dropFirst() {
                    if x.duration - run[run.count - 1].duration <= 1.5 { run.append(x) } else { close(); run = [x] }
                }
                close()
            }
        }
        scan(Dictionary(grouping: songs, by: { TextTools.key(TextTools.cleanTitle($0.title)) }), "Stesso titolo e durata")
        scan(Dictionary(grouping: songs, by: { $0.fingerprint }), "Stesso testo e durata")
        return out.sorted { $0.songs[0].title < $1.songs[0].title }
    }

    func importItems(_ urls: [URL]) async {
        guard !busy else { return }
        busy = true
        importNote = ""
        status = "Preparo..."
        var copied = 0
        var skipped = 0
        var failed = 0
        for u in urls {
            let access = u.startAccessingSecurityScopedResource()
            let r = await Task.detached(priority: .userInitiated) {
                Library.copyIn(u) { done, total in
                    Task { @MainActor [weak self] in self?.status = "Copio \(done) di \(total)" }
                }
            }.value
            if access { u.stopAccessingSecurityScopedResource() }
            copied += r.copied
            skipped += r.skipped
            failed += r.failed
        }
        busy = false
        await refresh()
        importNote = "Aggiunte \(copied)" + (skipped > 0 ? ", gia' presenti \(skipped)" : "") + (failed > 0 ? ", non copiate \(failed)" : "")
    }

    /// Copia solo quello che manca: un file gia' presente, anche in un'altra cartella, viene saltato.
    nonisolated private static func copyIn(_ source: URL, progress: @Sendable (Int, Int) -> Void) -> (copied: Int, skipped: Int, failed: Int) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: source.path, isDirectory: &isDir) else { return (0, 0, 1) }

        var jobs: [(from: URL, to: URL)] = []
        let target = root.appendingPathComponent(source.lastPathComponent)
        if isDir.boolValue {
            let e = fm.enumerator(at: source, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])
            while let f = e?.nextObject() as? URL {
                let ext = f.pathExtension.lowercased()
                guard audio.contains(ext) || ext == "lrc" else { continue }
                let rel = f.pathComponents.dropFirst(source.pathComponents.count).joined(separator: "/")
                jobs.append((f, target.appendingPathComponent(rel)))
            }
        } else {
            jobs.append((source, target))
        }

        func size(_ u: URL) -> Int { (try? fm.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0 }
        var bySize: [Int: [URL]] = [:]
        for f in listFiles() { bySize[f.size, default: []].append(root.appendingPathComponent(f.id)) }
        var hashes: [String: String] = [:]
        func hash(_ u: URL) -> String? {
            if let h = hashes[u.path] { return h }
            let h = FileHash.of(u)
            hashes[u.path] = h
            return h
        }

        var copied = 0
        var skipped = 0
        var failed = 0
        for (i, j) in jobs.enumerated() {
            if i % 10 == 0 { progress(i + 1, jobs.count) }
            let isSong = audio.contains(j.from.pathExtension.lowercased())
            let n = size(j.from)
            if isSong, n > 0, let same = bySize[n], let mine = FileHash.of(j.from), same.contains(where: { hash($0) == mine }) {
                skipped += 1
                continue
            }
            var to = j.to
            if fm.fileExists(atPath: to.path) {
                // Stesso nome ma contenuto diverso: si tengono entrambe.
                if !isSong { continue }
                let base = to.deletingPathExtension().lastPathComponent
                let ext = to.pathExtension
                var k = 2
                while fm.fileExists(atPath: to.path) {
                    to = j.to.deletingLastPathComponent().appendingPathComponent("\(base) (\(k)).\(ext)")
                    k += 1
                }
            }
            do {
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: j.from, to: to)
                if isSong { copied += 1; bySize[n, default: []].append(to) }
            } catch {
                if isSong { failed += 1 }
            }
        }
        return (copied, skipped, failed)
    }
}
