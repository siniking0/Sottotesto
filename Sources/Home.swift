import SwiftUI

/// Pagina principale: le ere di Yeat, una fascia ciascuna, con sotto l'immagine del suo album.
/// Prima gli ultimi ascolti; dopo le ere, preferiti e novita'.
struct HomeView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var news: NewsStore
    @AppStorage("ultimiAscolti") private var recent = Data()
    @State private var query = ""
    let openNews: () -> Void

    var body: some View {
        Group {
            if query.isEmpty { page } else { results }
        }
        .glassPage()
        .navigationTitle("UNR #rr")
        .searchable(text: $query, prompt: "Cerca una canzone")
        .toolbar { NavigationLink { SongsView() } label: { Label("Tutte le canzoni", systemImage: "list.bullet") } }
        .overlay(alignment: .top) { StatusPill() }
        .task(id: library.songs.count) { await news.compare(library.songs) }
    }

    private var page: some View {
        let last = Recents.ids(recent).compactMap { id in library.songs.first { $0.id == id } }
        let loved = library.songs.filter { library.favorites.contains($0.id) }
        let fresh = Array(news.missing.prefix(3))
        return ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if library.songs.isEmpty && !library.busy { EmptyLibrary().padding(.horizontal, 16) }
                if !last.isEmpty { shelf("Ultimi ascoltati", last) }
                eras
                if !loved.isEmpty { shelf("Preferiti", loved) }
                if !fresh.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        head("Novità che non hai")
                        ForEach(fresh) { x in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(x.title).lineLimit(1)
                                    Text(x.e).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                if x.s > 0 { Text(TextTools.time(x.s)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                            }
                            .frame(minHeight: 44).padding(.horizontal, 16)
                        }
                        Button("Vedi tutte le novità", action: openNews).frame(minHeight: 44).padding(.horizontal, 16)
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .refreshable { await library.refresh(); await news.refresh(force: true); await library.updateFixes(force: true) }
    }

    private var eras: some View {
        // Dalla piu' recente alla piu' vecchia; "Altre" e gli album creati a mano in fondo.
        let all = library.albums
        let known = all.filter { library.periods.position($0.name) != nil }.reversed()
        let rest = all.filter { library.periods.position($0.name) == nil }
        return VStack(spacing: 0) {
            ForEach(Array(known) + rest) { a in
                EraLink(album: a, years: library.periods.years(a.name))
                // Le deluxe hanno la loro copertina e i loro colori: una fascia bassa sotto al disco.
                ForEach(library.periods.discs.filter { $0.name.hasPrefix(a.name + " (") }) { d in
                    NavigationLink { DiscView(name: d.name) } label: {
                        EraBand(album: Album(name: d.name, songs: library.released(d.name)), years: "Deluxe, \(d.tracks.count) tracce", low: true)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var results: some View {
        let q = TextTools.key(query)
        let list = library.songs.filter { TextTools.key($0.title + $0.artist + $0.group + ($0.era ?? "") + ($0.names ?? []).joined()).contains(q) }
        return List {
            if list.isEmpty { Text("Nessuna canzone con questo nome.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
            ForEach(list) { SongRow(song: $0, list: list) }
        }.listStyle(.plain)
    }

    private func head(_ t: String) -> some View { Text(t).font(.title3.bold()).padding(.horizontal, 16) }

    private func shelf(_ title: String, _ songs: [Song]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            head(title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) { ForEach(songs.prefix(30)) { SongTile(song: $0, list: songs) } }
                    .padding(.horizontal, 16)
            }
            .frame(height: 142)
        }
    }
}

struct SongTile: View {
    @EnvironmentObject var player: Player
    let song: Song
    let list: [Song]

    var body: some View {
        Button { player.play(song, in: list) } label: {
            VStack(alignment: .leading, spacing: 6) {
                SongThumb(song: song, side: 104)
                Text(song.title).font(.footnote.weight(.medium)).lineLimit(1).frame(width: 104, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Una fascia: piu' canzoni ha l'era, piu' e' alta. Dietro al nome c'e' l'immagine dell'album.
struct EraBand: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var theme: Theme
    let album: Album
    let years: String
    @State private var image: UIImage?

    @State private var tone: Color?
    var low = false
    var photo: UIImage?

    /// Colori scelti da Sinisa. Per le altre ere vale la copertina. "dark": scritta scura su fondo chiaro.
    private static let themes: [String: (hex: String, dark: Bool)] = [
        "Alivë": ("1F7A3D", false), "AftërLyfe": ("34373C", false), "2093": ("0E3B29", false),
        "LYFESTYLE": ("B9521A", false), "ADL": ("A3181F", false), "COCOON e nuove": ("ECECEE", true)
    ]

    var body: some View {
        let n = album.songs.count
        let own = EraBand.themes[album.name.precomposedStringWithCanonicalMapping]
        let tint = own.map { Color(hex: $0.hex) } ?? tone ?? theme.color
        let dark = own?.dark ?? false
        HStack(alignment: photo == nil ? .bottom : .center, spacing: 14) {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
                    .frame(width: 72, height: 88, alignment: .top)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(album.name).font(.system(size: low ? 24 : min(54, max(28, 24 + CGFloat(n) * 0.09)), weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
                if !years.isEmpty { Text(years).font(.subheadline.weight(.medium)) }
            }
            Spacer(minLength: 12)
            Text("\(n)").font(.title3.weight(.bold).monospacedDigit())
        }
        .foregroundStyle(dark ? Color.black : Color.white)
        .shadow(color: dark ? .white.opacity(0.6) : .black.opacity(0.45), radius: 6)
        .padding(.horizontal, 20).padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: low ? 84 : min(210, 92 + CGFloat(n) * 0.33), alignment: .bottomLeading)
        .background {
            ZStack {
                tint
                if let image { Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped() }
                // La foto resta con i suoi colori: sotto al nome c'e' solo la tinta presa dalla copertina.
                if image != nil { LinearGradient(colors: [tint.opacity(0.9), tint.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing) }
                LinearGradient(colors: [.clear, dark ? .white.opacity(0.55) : .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .task(id: "\(album.name)|\(library.coverVersion)|\(n)") {
            guard album.name != "Altre", let i = await Covers.load(album) else { return }
            image = i
            tone = Color(uiColor: Tone.of(i))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(album.name), \(n) canzoni")
        .accessibilityAddTraits(.isButton)
    }
}

/// Il colore che si nota di piu' in una copertina, scurito quanto basta per leggerci sopra il nome in bianco.
enum Tone {
    static func of(_ image: UIImage) -> UIColor {
        let side = 32
        var px = [UInt8](repeating: 0, count: side * side * 4)
        guard let cg = image.cgImage,
              let c = CGContext(data: &px, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .darkGray }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        var bins = [(w: Double, h: Double, s: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        var light = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(red: CGFloat(px[i]) / 255, green: CGFloat(px[i + 1]) / 255, blue: CGFloat(px[i + 2]) / 255, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            light += Double(b)
            let w = Double(s * b)
            let k = min(11, Int(h * 12))
            bins[k].w += w; bins[k].h += Double(h) * w; bins[k].s += Double(s) * w; bins[k].b += Double(b) * w
        }
        let all = Double(side * side)
        // Copertina in bianco e nero: resta grigia, niente colori inventati.
        guard let m = bins.max(by: { $0.w < $1.w }), m.w / all > 0.02 else { return UIColor(white: min(0.4, max(0.08, light / all * 0.6)), alpha: 1) }
        return UIColor(hue: m.h / m.w, saturation: min(1, m.s / m.w * 1.1), brightness: min(0.62, max(0.3, m.b / m.w)), alpha: 1)
    }
}

/// Dentro un'era: le inedite e, se il disco e' uscito, le ufficiali.
struct EraView: View {
    @EnvironmentObject var library: Library
    let name: String
    @State private var released = false

    var body: some View {
        let disc = library.periods.discs.first { $0.name == name || name.hasPrefix($0.name + " e ") }?.name
        Group {
            if released, let disc { DiscView(name: disc) } else { AlbumView(name: name) }
        }
        .toolbar { EraPhotoButton(era: name) }
        .safeAreaInset(edge: .top, spacing: 0) {
            if disc != nil {
                Picker("Versioni", selection: $released) { Text("Unreleased").tag(false); Text("Released").tag(true) }
                    .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
    }
}

/// Ultime canzoni avviate, dalla piu' recente.
enum Recents {
    static func ids(_ d: Data) -> [String] { (try? JSONDecoder().decode([String].self, from: d)) ?? [] }
    static func add(_ id: String) {
        var l = ids(UserDefaults.standard.data(forKey: "ultimiAscolti") ?? Data())
        l.removeAll { $0 == id }
        l.insert(id, at: 0)
        if let d = try? JSONEncoder().encode(Array(l.prefix(20))) { UserDefaults.standard.set(d, forKey: "ultimiAscolti") }
    }
}
