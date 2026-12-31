import CryptoKit
import UIKit

/// Copertine delle canzoni che non ne hanno una: prima la pagina SoundCloud o YouTube di quelle uscite li', poi Apple Music, poi Deezer.
/// Si cercano una volta e restano sul telefono. Senza rete valgono quelle gia' prese.
@MainActor
final class SongCovers {
    static let shared = SongCovers()
    private struct Page: Decodable { let t: [String]; let s: Double; let u: String }
    private struct Pages: Decodable { let canzoni: [Page] }
    private var working = false
    /// Canzone -> quando l'ho cercata: le non trovate si riprovano dopo un mese.
    private var tried = UserDefaults.standard.dictionary(forKey: "copertineCercate") as? [String: Double] ?? [:]
    private(set) var log = ""

    nonisolated private static let folder: URL = {
        var d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CopertineCanzoni", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? d.setResourceValues(v)
        return d
    }()
    nonisolated private static func file(_ id: String) -> URL {
        folder.appendingPathComponent(SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() + ".jpg")
    }
    nonisolated static func image(_ s: Song) -> UIImage? { UIImage(contentsOfFile: file(s.id).path) }

    func start(_ library: Library) async {
        guard !working, !library.busy else { return }
        working = true
        defer { working = false; UserDefaults.standard.set(tried, forKey: "copertineCercate") }
        let old = Date().timeIntervalSince1970 - 30 * 86400
        var pages: [String: [Page]] = [:]
        var got = 0, looked = 0, fails = 0
        for s in library.songs where (tried[s.id] ?? 0) < old {
            if Task.isCancelled || fails >= 4 { break }
            while UIApplication.shared.applicationState != .active { try? await Task.sleep(nanoseconds: 3_000_000_000); if Task.isCancelled { return } }
            if Covers.ofDisc(s) != nil || FileManager.default.fileExists(atPath: SongCovers.file(s.id).path) { continue }
            if await TagReader.artwork(s.url) != nil { tried[s.id] = .greatestFiniteMagnitude; continue }
            if pages.isEmpty {
                guard let l: Pages = await SongCovers.ask("https://raw.githubusercontent.com/siniking0/Sottotesto/main/online/copertine.json") else { return }
                for p in l.canzoni { for t in p.t { pages[TextTools.key(TextTools.cleanTitle(t)), default: []].append(p) } }
            }
            var names: [String] = []
            for t in [s.title] + (s.names ?? []) {
                for v in [t] + (t.range(of: " - ", options: .backwards).map { [String(t[$0.upperBound...])] } ?? []) {
                    let c = TextTools.cleanTitle(v)
                    if TextTools.key(c).count > 1, !names.contains(where: { TextTools.key($0) == TextTools.key(c) }) { names.append(c) }
                }
            }
            looked += 1
            var link = names.compactMap { pages[TextTools.key($0)] }.first.flatMap { l in l.min { abs($0.s - s.duration) < abs($1.s - s.duration) }?.u }
            if link == nil {
                for n in names.prefix(2) {
                    switch await SongCovers.shops(n, s.duration) {
                    case .found(let u): link = u; fails = 0
                    case .none: fails = 0
                    case .offline: fails += 1
                    }
                    if link != nil { break }
                    // Apple accetta una ventina di domande al minuto.
                    try? await Task.sleep(nanoseconds: 3_200_000_000)
                }
            }
            guard fails == 0 else { continue }
            tried[s.id] = Date().timeIntervalSince1970
            if let u = link.flatMap(URL.init(string:)), let (d, a) = try? await URLSession.shared.data(from: u), (a as? HTTPURLResponse)?.statusCode == 200,
               let i = UIImage(data: d), let j = SongCovers.square(i).jpegData(compressionQuality: 0.85), (try? j.write(to: SongCovers.file(s.id), options: .atomic)) != nil {
                got += 1
                if got % 20 == 1 { Covers.forget(); library.coverChanged() }
            }
            if looked % 20 == 0 { UserDefaults.standard.set(tried, forKey: "copertineCercate") }
        }
        log = "cercate \(looked), trovate \(got)"
        if got > 0 { Covers.forget(); library.coverChanged() }
    }

    private enum Answer { case found(String), none, offline }
    private struct Apple: Decodable { struct X: Decodable { let trackName: String?; let artistName: String?; let trackTimeMillis: Double?; let artworkUrl100: String? }; let results: [X] }
    private struct Deezer: Decodable { struct X: Decodable { struct A: Decodable { let name: String? }; struct B: Decodable { let cover_big: String? }; let title: String?; let duration: Double?; let artist: A?; let album: B? }; let data: [X] }

    nonisolated private static func shops(_ t: String, _ seconds: Double) async -> Answer {
        let want = TextTools.key(t)
        func best(_ l: [(title: String, by: String, sec: Double, art: String)]) -> String? {
            l.filter { TextTools.key(TextTools.cleanTitle($0.title)) == want && TextTools.key($0.by).contains("yeat") }.min { abs($0.sec - seconds) < abs($1.sec - seconds) }?.art
        }
        func url(_ base: String, _ q: [String: String]) -> String { var c = URLComponents(string: base)!; c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }; return c.url!.absoluteString }
        let q = "Yeat " + t.folding(options: .diacriticInsensitive, locale: nil)
        let a: Apple? = await ask(url("https://itunes.apple.com/search", ["term": q, "media": "music", "entity": "song", "limit": "15", "country": "US"]))
        if let u = best(a?.results.map { ($0.trackName ?? "", $0.artistName ?? "", ($0.trackTimeMillis ?? 0) / 1000, $0.artworkUrl100 ?? "") } ?? []), !u.isEmpty { return .found(u.replacingOccurrences(of: "100x100bb", with: "600x600bb")) }
        let d: Deezer? = await ask(url("https://api.deezer.com/search", ["q": q, "limit": "15"]))
        if let u = best(d?.data.map { ($0.title ?? "", $0.artist?.name ?? "", $0.duration ?? 0, $0.album?.cover_big ?? "") } ?? []), !u.isEmpty { return .found(u) }
        return a == nil && d == nil ? .offline : .none
    }

    nonisolated private static func ask<T: Decodable>(_ u: String) async -> T? {
        guard let u = URL(string: u) else { return nil }
        var r = URLRequest(url: u); r.timeoutInterval = 20
        guard let (d, a) = try? await URLSession.shared.data(for: r), (a as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }

    /// Le immagini di YouTube sono larghe: si tiene il quadrato al centro.
    nonisolated private static func square(_ i: UIImage) -> UIImage {
        guard let c = i.cgImage, c.width != c.height else { return i }
        let n = min(c.width, c.height)
        return c.cropping(to: CGRect(x: (c.width - n) / 2, y: (c.height - n) / 2, width: n, height: n)).map { UIImage(cgImage: $0) } ?? i
    }
}
