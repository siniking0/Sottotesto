import UIKit

/// Le copertine delle uscite ufficiali. L'app le chiede ad Apple Music una volta sola, poi restano sul telefono.
/// Ogni edizione ha la sua: 2 Alivë e' verde, la Geëk Pack e' rossa.
enum OfficialCovers {
    private static let albums: [String: Int] = [
        "Luh Leakyz Vol. 1": 6825987374, "COCOON": 6813244843, "ADL": 1888322963, "DANGEROUS SUMMER": 1830346710,
        "LYFESTYLE": 1774384537, "2093 (P2)": 1731490449, "2093": 1731044406, "AftërLyfe": 1673618095, "Lyfë": 1643750030,
        "2 Alivë (Geëk Pack)": 1616737518, "2 Alivë": 1609701608, "Up 2 Më": 1675399408, "Trëndi": 1675394481,
        "4L": 1675405511, "Alivë": 1675398614, "Different Creature": 6821054940, "Wake Up Call": 6820665653, "Deep Blue $trips": 6820665231
    ]

    private struct Reply: Decodable {
        struct Item: Decodable { let collectionId: Int?; let artworkUrl100: String? }
        let results: [Item]
    }

    private static func id(_ name: String) -> Int? {
        let n = name.precomposedStringWithCanonicalMapping
        // L'era si chiama "COCOON e nuove", il disco "COCOON".
        return albums[n == "COCOON e nuove" ? "COCOON" : n]
    }

    private static func file(_ id: Int) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CopertineUfficiali", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(id).jpg")
    }

    static func image(_ name: String) -> UIImage? { id(name).flatMap { UIImage(contentsOfFile: file($0).path) } }

    /// Scarica solo quelle che mancano. Dice se ne e' arrivata almeno una.
    static func fetch() async -> Bool {
        let missing = albums.values.filter { !FileManager.default.fileExists(atPath: file($0).path) }
        guard !missing.isEmpty, let u = URL(string: "https://itunes.apple.com/lookup?country=US&id=" + missing.map(String.init).joined(separator: ",")) else { return false }
        guard let (d, _) = try? await URLSession.shared.data(from: u), let r = try? JSONDecoder().decode(Reply.self, from: d) else { return false }
        var any = false
        for x in r.results {
            guard let id = x.collectionId, missing.contains(id), let small = x.artworkUrl100,
                  let big = URL(string: small.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")),
                  let (data, a) = try? await URLSession.shared.data(from: big), (a as? HTTPURLResponse)?.statusCode == 200, UIImage(data: data) != nil else { continue }
            if (try? data.write(to: file(id), options: .atomic)) != nil { any = true }
        }
        return any
    }
}
