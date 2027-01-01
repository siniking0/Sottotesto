import SwiftUI

/// La foto dentro al file come indizio: se la stessa immagine sta solo su canzoni di un'era, quella in dubbio forse e' di li'.
/// Non sposta niente da sola.
@MainActor
final class PhotoClues: ObservableObject {
    static let shared = PhotoClues()
    /// Canzone -> era suggerita.
    @Published private(set) var found: [String: String] = [:]
    @Published private(set) var progress: Double?
    nonisolated private static var file: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("foto-impronte.json") }

    static func doubtful(_ s: Song) -> Bool { s.home == nil && s.isUnreleased && (s.check != nil || s.group == "Altre") }

    func look(_ songs: [Song]) async {
        guard progress == nil else { return }
        guard songs.contains(where: PhotoClues.doubtful) else { found = [:]; return }
        progress = 0
        defer { progress = nil }
        // 0: nessuna foto, oppure troppo piatta per dire qualcosa.
        var marks = (try? Data(contentsOf: PhotoClues.file)).flatMap { try? JSONDecoder().decode([String: UInt64].self, from: $0) } ?? [:]
        for (i, s) in songs.enumerated() {
            if Task.isCancelled { break }
            let k = Library.moveKey(s)
            if marks[k] == nil {
                let image = await TagReader.artwork(s.url)
                marks[k] = await Task.detached(priority: .utility) { image.flatMap { PhotoClues.mark($0) } ?? 0 }.value
            }
            if i % 25 == 0 { progress = Double(i) / Double(songs.count) }
        }
        if let d = try? JSONEncoder().encode(marks) { try? d.write(to: PhotoClues.file, options: .atomic) }
        let known = songs.compactMap { s -> (UInt64, String, String)? in
            guard s.check == nil, s.home == nil, let e = s.era, let m = marks[Library.moveKey(s)], m != 0 else { return nil }
            return (m, e, Families.key(s.title))
        }
        var out: [String: String] = [:]
        for s in songs where PhotoClues.doubtful(s) {
            guard let m = marks[Library.moveKey(s)], m != 0 else { continue }
            let same = known.filter { ($0.0 ^ m).nonzeroBitCount <= 2 }
            guard Set(same.map { $0.2 }).count >= 4, let e = same.first?.1, same.allSatisfy({ $0.1 == e }), e != s.era else { continue }
            out[s.id] = e
        }
        found = out
    }

    /// Impronta di 64 punti: confronta ogni punto con quello accanto.
    nonisolated static func mark(_ image: UIImage) -> UInt64? {
        guard let c = image.cgImage else { return nil }
        var p = [UInt8](repeating: 0, count: 72)
        let ok = p.withUnsafeMutableBytes { b -> Bool in
            guard let x = CGContext(data: b.baseAddress, width: 9, height: 8, bitsPerComponent: 8, bytesPerRow: 9, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            x.interpolationQuality = .high
            x.draw(c, in: CGRect(x: 0, y: 0, width: 9, height: 8))
            return true
        }
        guard ok else { return nil }
        var m: UInt64 = 0
        for y in 0..<8 { for x in 0..<8 { m = m << 1 | (p[y * 9 + x] > p[y * 9 + x + 1] ? 1 : 0) } }
        return (8...56).contains(m.nonzeroBitCount) ? m : nil
    }
}

/// In Periodi e date: gli indizi trovati, da confermare uno per uno.
struct PhotoCluesSection: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var clues = PhotoClues.shared

    var body: some View {
        let list = library.songs.filter { clues.found[$0.id] != nil && PhotoClues.doubtful($0) }
        Group {
            if let p = clues.progress {
                Section { ProgressView(value: p) { Text("Guardo le foto delle canzoni") } }.listRowBackground(Color.white.opacity(0.08))
            } else if !list.isEmpty {
                Section {
                    ForEach(list) { s in
                        if let e = clues.found[s.id] {
                            VStack(alignment: .leading, spacing: 2) {
                                SongRow(song: s, list: list)
                                Button("Metti in " + e) { library.move([AlbumMove(song: s, album: e)]) }.buttonStyle(.borderless).frame(minHeight: 44).padding(.leading, 8)
                            }
                            .listRowSeparator(.hidden).listRowBackground(Color.clear)
                        }
                    }
                } header: { Text("Dalla foto: \(list.count)") } footer: { Text("Hanno la stessa foto di almeno quattro canzoni di quel periodo. È un indizio: decidi tu.") }
            }
        }
        .task { await clues.look(library.songs) }
    }
}
