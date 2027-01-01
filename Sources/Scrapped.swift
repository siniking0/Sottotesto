import SwiftUI

/// Album cominciati e mai usciti, come li racconta il tracker.
struct Scrapped: Decodable, Identifiable {
    struct Track: Decodable { let k: String, v: String, e: String, s: Double }
    let name: String, sub: String, years: String, after: String, note: String
    let eras: [String], songs: [Track], u: String
    var id: String { name }

    static let all: [Scrapped] = Bundle.main.url(forResource: "scrappati", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        .flatMap { try? JSONDecoder().decode([Scrapped].self, from: $0) } ?? []

    /// Tutta un'era, oppure solo le canzoni previste per quel disco.
    func has(_ s: Song) -> Bool {
        guard s.isUnreleased, let e = s.era?.precomposedStringWithCanonicalMapping else { return false }
        if eras.contains(where: { $0.precomposedStringWithCanonicalMapping == e }) { return true }
        let near = songs.filter { $0.e.precomposedStringWithCanonicalMapping == e && ($0.s == 0 || abs($0.s - s.duration) <= 2.5) }
        guard !near.isEmpty else { return false }
        let keys = Set(Periods.keys(s.title) + (s.names ?? []).map { Periods.key($0) })
        return near.contains { keys.contains($0.k) }
    }
}

/// La copertina del disco mai uscito: si scarica una volta, poi resta. Senza rete vale quella delle canzoni.
struct ScrappedCover: View {
    let item: Scrapped
    let songs: [Song]
    @State private var image: UIImage?

    private var file: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MaiUsciti", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent(TextTools.key(item.name) + ".jpg")
    }

    var body: some View {
        Group {
            if let image {
                Color.clear.aspectRatio(1, contentMode: .fit).overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).accessibilityHidden(true)
            } else { AlbumCover(album: Album(name: item.name, songs: songs)) }
        }
        .task(id: item.name) {
            let f = file
            if let i = UIImage(contentsOfFile: f.path) { image = i; return }
            guard let u = URL(string: item.u), let (d, a) = try? await URLSession.shared.data(from: u), (a as? HTTPURLResponse)?.statusCode == 200 else { return }
            let made = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let i = UIImage(data: d) else { return nil }
                let s = Covers.shrink(i, 900)
                try? s.jpegData(compressionQuality: 0.85)?.write(to: f, options: .atomic)
                return s
            }.value
            if let made { image = made }
        }
    }
}

struct ScrappedView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let item: Scrapped

    var body: some View {
        let all = library.neverOut.first { $0.0.id == item.id }?.1 ?? []
        let songs = library.grouped(versionsOf: all).sorted { ($0.order ?? Int.max, $0.title) < ($1.order ?? Int.max, $1.title) }
        FindIn(songs: all) {
        List {
            VStack(spacing: 14) {
                ScrappedCover(item: item, songs: songs).frame(maxWidth: 250)
                VStack(spacing: 4) {
                    Text(item.name).font(.title2.bold()).multilineTextAlignment(.center)
                    if !item.sub.isEmpty { Text(item.sub).font(.headline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    Text("Mai uscito · " + item.years + " · " + (all.count == 1 ? "1 canzone" : "\(all.count) canzoni")).font(.subheadline).foregroundStyle(.secondary)
                }
                Text(item.note + (item.after.isEmpty ? "" : " Dopo è arrivato " + item.after + ".")).font(.subheadline).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button { player.playAll(songs) } label: { Label("Riproduci", systemImage: "play.fill").frame(maxWidth: .infinity) }
                    ShuffleToggle()
                }
                .glassButton().controlSize(.large).disabled(songs.isEmpty)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .listRowSeparator(.hidden).listRowBackground(Color.clear)
            ForEach(songs) { SongRow(song: $0, list: songs, inDisc: true, dated: true) }
        }
        .listStyle(.plain).glassPage()
        }.navigationBarTitleDisplayMode(.inline)
    }
}
