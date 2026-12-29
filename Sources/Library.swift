import Foundation
import SwiftUI

struct Song: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var size: Int
    var modified: Double
    var lyrics: Int        // 0 nessuno, 1 semplice, 2 a tempo
    var fingerprint: String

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

    func coverChanged() { coverVersion += 1 }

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
            result.append(await Library.read(f))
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
        status = "Copio..."
        for u in urls {
            let access = u.startAccessingSecurityScopedResource()
            await Task.detached(priority: .userInitiated) { Library.copyIn(u) }.value
            if access { u.stopAccessingSecurityScopedResource() }
        }
        busy = false
        await refresh()
    }

    nonisolated private static func copyIn(_ source: URL) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: source.path, isDirectory: &isDir) else { return }
        let target = root.appendingPathComponent(source.lastPathComponent)
        if !isDir.boolValue {
            if !fm.fileExists(atPath: target.path) { try? fm.copyItem(at: source, to: target) }
            return
        }
        guard let e = fm.enumerator(at: source, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { return }
        for case let f as URL in e {
            let ext = f.pathExtension.lowercased()
            guard audio.contains(ext) || ext == "lrc" else { continue }
            let rel = f.pathComponents.dropFirst(source.pathComponents.count).joined(separator: "/")
            let to = target.appendingPathComponent(rel)
            if fm.fileExists(atPath: to.path) { continue }
            try? fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.copyItem(at: f, to: to)
        }
    }
}
