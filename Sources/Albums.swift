import SwiftUI
import PhotosUI
import CryptoKit

/// Copertine: prima quella scelta dall'utente, poi quella dentro le canzoni.
enum Covers {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 120
        return c
    }()

    private static let thumbs: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 900
        return c
    }()

    /// Miniatura per gli elenchi: copertina scelta, poi quella della canzone, poi quella dell'album.
    static func thumb(_ song: Song, album: () -> Album) async -> UIImage? {
        let key = (song.id + "|" + song.album) as NSString
        if let hit = thumbs.object(forKey: key) { return hit }
        var found = custom(song.album)
        if found == nil { found = await TagReader.artwork(song.url) }
        if Task.isCancelled { return nil }
        if found == nil, song.album != "Altre" { found = await load(album()) }
        guard let image = found else { return nil }
        let small = shrink(image, 150)
        thumbs.setObject(small, forKey: key)
        return small
    }

    static func tiny(_ image: UIImage) -> UIImage { shrink(image, 48) }

    private static func file(_ album: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Copertine", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = SHA256.hash(data: Data(album.utf8)).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent(name + ".jpg")
    }

    static func custom(_ album: String) -> UIImage? { UIImage(contentsOfFile: file(album).path) }
    static func hasCustom(_ album: String) -> Bool { FileManager.default.fileExists(atPath: file(album).path) }

    static func save(_ image: UIImage, for album: String) throws {
        guard let data = shrink(image, 900).jpegData(compressionQuality: 0.88) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: file(album), options: .atomic)
        cache.removeObject(forKey: album as NSString)
        thumbs.removeAllObjects()
    }

    static func removeCustom(_ album: String) {
        try? FileManager.default.removeItem(at: file(album))
        cache.removeObject(forKey: album as NSString)
        thumbs.removeAllObjects()
    }

    static func load(_ album: Album) async -> UIImage? {
        let key = album.name as NSString
        if let hit = cache.object(forKey: key) { return hit }
        var found = custom(album.name)
        if found == nil {
            for s in album.songs.prefix(8) {
                if Task.isCancelled { return nil }
                if let a = await TagReader.artwork(s.url) { found = a; break }
            }
        }
        guard let image = found else { return nil }
        let small = shrink(image, 600)
        cache.setObject(small, forKey: key)
        return small
    }

    private static func shrink(_ image: UIImage, _ side: CGFloat) -> UIImage {
        let big = max(image.size.width, image.size.height) * image.scale
        guard big > side else { return image }
        let k = side / big
        let size = CGSize(width: image.size.width * image.scale * k, height: image.size.height * image.scale * k)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
}

struct AlbumCover: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var theme: Theme
    let album: Album
    @State private var image: UIImage?

    var body: some View {
        Color.white.opacity(0.07)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [theme.color.opacity(0.55), theme.color.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: 44, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .task(id: "\(album.name)|\(library.coverVersion)|\(album.songs.count)") { image = await Covers.load(album) }
            .accessibilityHidden(true)
    }
}

struct AlbumsView: View {
    @EnvironmentObject var library: Library
    private let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 22) {
                ForEach(library.albums) { a in
                    NavigationLink { AlbumView(name: a.name) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            AlbumCover(album: a).padding(.bottom, 4)
                            Text(a.name).font(.headline).lineLimit(1)
                            Text(a.songs.count == 1 ? "1 canzone" : "\(a.songs.count) canzoni").font(.subheadline).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            if library.songs.isEmpty && !library.busy { EmptyLibrary().padding(16) }
        }
        .glassPage()
        .navigationTitle("Album")
        .overlay(alignment: .top) { StatusPill() }
    }
}

struct AlbumView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let name: String
    @State private var photo: PhotosPickerItem?
    @State private var note = ""

    var body: some View {
        let songs = library.songs.filter { $0.album == name }
        List {
            VStack(spacing: 14) {
                AlbumCover(album: Album(name: name, songs: songs)).frame(maxWidth: 250)
                VStack(spacing: 4) {
                    Text(name).font(.title2.bold()).multilineTextAlignment(.center)
                    Text(summary(songs)).font(.subheadline).foregroundStyle(.secondary)
                    if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.orange) }
                }
                HStack(spacing: 12) {
                    Button { if let f = songs.first { player.playInOrder(f, in: songs) } } label: {
                        Label("Riproduci", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    Button { player.shuffleAll(songs) } label: {
                        Label("Casuale", systemImage: "shuffle").frame(maxWidth: .infinity)
                    }
                }
                .glassButton().controlSize(.large).disabled(songs.isEmpty)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            ForEach(songs) { SongRow(song: $0, list: songs) }
        }
        .listStyle(.plain)
        .glassPage()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                PhotosPicker(selection: $photo, matching: .images) { Image(systemName: "photo") }
                    .accessibilityLabel("Cambia copertina")
            }
            ToolbarItem(placement: .primaryAction) {
                if library.coverVersion >= 0, Covers.hasCustom(name) {
                    Button { Covers.removeCustom(name); library.coverChanged() } label: { Image(systemName: "arrow.uturn.backward") }
                        .accessibilityLabel("Copertina originale")
                }
            }
        }
        .onChange(of: photo) { item in
            guard let item else { return }
            Task { await setCover(item) }
        }
    }

    private func setCover(_ item: PhotosPickerItem) async {
        defer { photo = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                note = "Non riesco ad aprire questa foto."
                return
            }
            try Covers.save(image, for: name)
            note = ""
            library.coverChanged()
        } catch {
            note = "Copertina non salvata."
        }
    }

    private func summary(_ songs: [Song]) -> String {
        let minutes = Int(songs.reduce(0) { $0 + $1.duration } / 60)
        let time = minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
        return "\(songs.count) canzoni · \(time)"
    }
}
