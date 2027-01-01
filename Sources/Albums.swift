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

    /// Una canzone uscita porta la copertina del suo disco: quella scelta da te, altrimenti l'ufficiale.
    static func ofDisc(_ song: Song) -> UIImage? {
        guard song.isReleased || song.isExtra, let d = song.disc else { return nil }
        return custom(d) ?? OfficialCovers.image(d)
    }

    /// Sono arrivate le copertine ufficiali: quelle in memoria vanno rifatte.
    static func forget() { cache.removeAllObjects(); thumbs.removeAllObjects() }

    /// Miniatura per gli elenchi: copertina del disco, poi quella della canzone, poi quella dell'album.
    static func thumb(_ song: Song, album: () -> Album) async -> UIImage? {
        let key = (song.id + "|" + song.group + "|" + (song.isReleased || song.isExtra ? song.disc ?? "" : "")) as NSString
        if let hit = thumbs.object(forKey: key) { return hit }
        var found = ofDisc(song)
        if found == nil { found = await TagReader.artwork(song.url) }
        if found == nil { found = SongCovers.image(song) }
        if Task.isCancelled { return nil }
        if found == nil { found = custom(song.group) }
        if found == nil, song.group != "Altre" { found = await load(album()) }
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
        var found = custom(album.name) ?? OfficialCovers.image(album.name)
        if found == nil {
            // Prima le canzoni dell'album principale, che hanno la copertina giusta.
            let main = album.songs.filter { $0.album == album.name }
            let near = album.songs.filter { $0.album != album.name && $0.album.hasPrefix(album.name) }
            let rest = album.songs.filter { $0.album != album.name && !$0.album.hasPrefix(album.name) }
            for s in (main.prefix(6) + near.prefix(6) + rest.prefix(20)) {
                if Task.isCancelled { return nil }
                if let a = await TagReader.artwork(s.url) { found = a; break }
            }
        }
        guard let image = found else { return nil }
        let small = shrink(image, 600)
        cache.setObject(small, forKey: key)
        return small
    }

    static func shrink(_ image: UIImage, _ side: CGFloat) -> UIImage {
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

enum CoverSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var columns: Int { self == .small ? 3 : self == .medium ? 2 : 1 }
    var icon: String { self == .small ? "square.grid.3x3.fill" : self == .medium ? "square.grid.2x2.fill" : "square.fill" }
    var label: String { self == .small ? "Album piccoli" : self == .medium ? "Album medi" : "Album grandi" }
}

struct AlbumsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var theme: Theme
    @AppStorage("sezioneAlbum") private var released = false
    @AppStorage("sezioneEsclusive") private var exclusive = false
    @AppStorage("sezioneViaggio") private var journey = false
    @AppStorage("misuraAlbum") private var size = CoverSize.medium
    @State private var going: Place?

    private struct Tile: Identifiable {
        let id: String
        let album: Album
        let info: String
        let short: String
    }

    var body: some View {
        let tiles = exclusive ? only : released ? discs : periods
        FindIn(songs: library.songs, prompt: "Cerca in tutte le canzoni") {
        ScrollView {
            VStack(spacing: 14) {
                Picker("Sezione", selection: Binding(get: { journey ? 3 : exclusive ? 2 : released ? 1 : 0 }, set: { journey = $0 == 3; exclusive = $0 == 2; released = $0 == 1 })) {
                    Text("Unreleased").tag(0); Text("Released").tag(1); Text("Esclusive").tag(2); Text("Viaggio").tag(3)
                }.pickerStyle(.segmented)
                if journey { JourneyView() } else {
                HStack(spacing: 4) {
                    Text(exclusive ? "Uscite fuori dallo streaming" : released ? "Dal più recente" : "\(tiles.count) periodi").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    ForEach(CoverSize.allCases) { z in
                        Button { withAnimation(.easeInOut(duration: 0.2)) { size = z } } label: {
                            Image(systemName: z.icon).foregroundStyle(size == z ? theme.color : Color.secondary).frame(width: 44, height: 44)
                                .background(Color.white.opacity(size == z ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain).accessibilityLabel(z.label).accessibilityAddTraits(size == z ? .isSelected : [])
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: size == .small ? 10 : 16, alignment: .top), count: size.columns), spacing: size == .small ? 16 : 22) {
                    ForEach(tiles) { t in
                        let p = Place(kind: exclusive ? .only(String(t.id.dropFirst())) : released ? .disc : .era, album: t.album, info: t.info)
                        tile(t).opens(p) { going = p }
                    }
                }
                if !exclusive, !released { never }
                }
            }
            .padding(16)
            if library.songs.isEmpty && !library.busy { EmptyLibrary().padding(16) }
        }
        .glassPage()
        }
        .navigationTitle("Album")
        .navigationDestination(isPresented: Binding(get: { going != nil }, set: { if !$0 { going = nil } })) { if let p = going { p.page } }
        .toolbar { NavigationLink { StatsView() } label: { Label("Ascolti", systemImage: "clock") } }
        .overlay(alignment: .top) { StatusPill() }
    }

    /// Album cominciati e mai usciti.
    @ViewBuilder private var never: some View {
        let list = library.neverOut
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("Mai usciti").font(.title2.bold())
                Text("Album iniziati e poi lasciati").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 18).id("maiusciti")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: size == .small ? 10 : 16, alignment: .top), count: size.columns), spacing: size == .small ? 16 : 22) {
                ForEach(list, id: \.0.id) { a, songs in
                    let n = a.years + " · " + (songs.count == 1 ? "1 canzone" : "\(songs.count) canzoni")
                    let p = Place(kind: .never(a), album: Album(name: a.name, songs: songs), info: "Mai uscito · " + n)
                        VStack(alignment: .leading, spacing: 3) {
                            ScrappedCover(item: a, songs: songs).padding(.bottom, 4)
                            Text(a.name).font(size == .small ? .footnote.weight(.semibold) : size == .medium ? .headline : .title3.bold()).lineLimit(1)
                            Text(a.years + (size == .small ? "" : " · " + (songs.count == 1 ? "1 canzone" : "\(songs.count) canzoni"))).font(size == .small ? .caption2 : .subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .opens(p) { going = p }
                }
            }
        }
    }

    private func tile(_ t: Tile) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            AlbumCover(album: t.album).padding(.bottom, 4)
            Text(t.album.name).font(size == .small ? .footnote.weight(.semibold) : size == .medium ? .headline : .title3.bold()).lineLimit(1)
            Text(size == .small ? t.short : t.info).font(size == .small ? .caption2 : .subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
        }
        .contentShape(Rectangle())
    }

    private var only: [Tile] {
        ExclusiveView.names.compactMap { code, name in
            let songs = library.songs.filter { $0.isExclusive && $0.badge == code }
            guard !songs.isEmpty else { return nil }
            let n = songs.count == 1 ? "1 canzone" : "\(songs.count) canzoni"
            return Tile(id: "e" + code, album: Album(name: name, songs: songs), info: n, short: n)
        }
    }

    private var periods: [Tile] {
        library.unreleased.map { a in
            let n = a.songs.count == 1 ? "1 canzone" : "\(a.songs.count) canzoni"
            let y = library.periods.years(a.name)
            return Tile(id: "u" + a.name, album: a, info: y.isEmpty ? n : y + " · " + n, short: n)
        }
    }

    /// Prima i dischi, dal più recente; poi singoli, collaborazioni e il resto.
    private var discs: [Tile] {
        let by = Dictionary(grouping: library.songs.filter { $0.isReleased }, by: { $0.disc ?? "" })
        var out = library.periods.discs.map { d -> Tile in
            let songs = by[d.name] ?? []
            let n = Set(songs.compactMap { $0.track }).intersection(d.tracks.map { $0.id }).count
            return Tile(id: "r" + d.name, album: Album(name: d.name, songs: songs), info: "\(d.date) · \(n) di \(d.tracks.count)", short: "\(n) di \(d.tracks.count)")
        }
        for g in ["Singoli", "Collaborazioni"] {
            guard let songs = by[g], !songs.isEmpty else { continue }
            let n = songs.count == 1 ? "1 canzone" : "\(songs.count) canzoni"
            out.append(Tile(id: "r" + g, album: Album(name: g, songs: songs), info: n, short: n))
        }
        return out
    }
}

/// Canzoni uscite solo in un posto: SoundCloud, YouTube, o tolte dallo streaming. Divise per era.
struct ExclusiveView: View {
    @EnvironmentObject var library: Library
    let code: String
    static let names: [(String, String)] = [("SC", "Solo SoundCloud"), ("YT", "Solo YouTube"), ("OFF", "Tolte dallo streaming"), ("PERSA", "Sparite"), ("NV", "Da verificare")]

    var body: some View {
        let songs = library.songs.filter { $0.isExclusive && $0.badge == code }
        let groups = Dictionary(grouping: songs, by: { $0.group }).sorted { (library.periods.position($0.key) ?? 999) > (library.periods.position($1.key) ?? 999) }
        FindIn(songs: songs) {
        List {
            ForEach(groups, id: \.key) { g in
                Text(g.key).font(.title3.bold()).padding(.top, 8).listRowBackground(Color.clear).listRowSeparator(.hidden)
                ForEach(g.value) { SongRow(song: $0, list: songs) }
            }
        }
        .listStyle(.plain).glassPage()
        }
        .navigationTitle(ExclusiveView.names.first { $0.0 == code }?.1 ?? code).navigationBarTitleDisplayMode(.inline)
    }
}

struct AlbumView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let name: String
    @State private var photo: PhotosPickerItem?
    @State private var note = ""
    @AppStorage("ordineAlbum") private var byDate = true

    private struct Part: Identifiable {
        let id: String
        let songs: [Song]
    }

    /// Per data: divise per periodo dettagliato, dalla più vecchia. Per titolo: elenco unico.
    private func parts(_ list: [Song]) -> [Part] {
        guard byDate else { return [Part(id: "", songs: list)] }
        let order = library.periods.eras(name)
        return Dictionary(grouping: list, by: { $0.era ?? "" })
            .map { k, v in
                Part(id: k, songs: v.enumerated().sorted { a, b in
                    let x = a.element.order ?? Int.max, y = b.element.order ?? Int.max
                    return x == y ? a.offset < b.offset : x < y
                }.map { $0.element })
            }
            .sorted { (order.firstIndex(of: $0.id) ?? 999) < (order.firstIndex(of: $1.id) ?? 999) }
    }

    var body: some View {
        let all = library.songs.filter { $0.group == name && $0.isUnreleased }
        let groups = parts(library.grouped(versionsOf: all))
        let songs = groups.flatMap { $0.songs }
        FindIn(songs: all) {
        List {
            VStack(spacing: 14) {
                AlbumCover(album: Album(name: name, songs: songs)).frame(maxWidth: 250)
                VStack(spacing: 4) {
                    Text(name).font(.title2.bold()).multilineTextAlignment(.center)
                    Text(summary(all)).font(.subheadline).foregroundStyle(.secondary)
                    if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.orange) }
                }
                HStack(spacing: 12) {
                    Button { player.playAll(songs) } label: {
                        Label("Riproduci", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    ShuffleToggle()
                }
                .glassButton().controlSize(.large).disabled(songs.isEmpty)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            ForEach(groups) { g in
                if groups.count > 1 {
                    Text(g.id.isEmpty ? "Altro" : g.id).font(.headline).padding(.top, 10)
                        .listRowSeparator(.hidden).listRowBackground(Color.clear)
                }
                ForEach(g.songs) { SongRow(song: $0, list: songs) }
            }
        }
        .listStyle(.plain)
        .glassPage()
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { byDate.toggle() } label: { Image(systemName: byDate ? "calendar" : "textformat") }
                    .accessibilityLabel(byDate ? "In ordine di data" : "In ordine alfabetico")
            }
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
