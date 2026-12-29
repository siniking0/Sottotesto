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
                NavigationLink { EraView(name: a.name) } label: { EraBand(album: a, years: library.periods.years(a.name)) }.buttonStyle(.plain)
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

    private static let colors = ["COCOON e nuove": "D8B45A", "ADL": "E8742C", "LYFESTYLE": "8C9099", "2093": "5A3DF0", "AftërLyfe": "1F9D6B", "Lyfë": "C23BB4",
                                 "2 Alivë": "3353E0", "Up 2 Më": "B8AE1E", "4L": "22A8D0", "Alivë": "C4273F", "Prima di Alivë": "4A6B7C"]

    var body: some View {
        let n = album.songs.count
        let tint = EraBand.colors[album.name.precomposedStringWithCanonicalMapping].map { Color(hex: $0) } ?? theme.color
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                Text(album.name).font(.system(size: min(54, max(28, 24 + CGFloat(n) * 0.09)), weight: .heavy)).lineLimit(1).minimumScaleFactor(0.5)
                if !years.isEmpty { Text(years).font(.subheadline.weight(.medium)) }
            }
            Spacer(minLength: 12)
            Text("\(n)").font(.title3.weight(.bold).monospacedDigit())
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.45), radius: 6)
        .padding(.horizontal, 20).padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: min(210, 92 + CGFloat(n) * 0.33), alignment: .bottomLeading)
        .background {
            ZStack {
                tint
                if let image { Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped() }
                LinearGradient(colors: [tint.opacity(0.95), tint.opacity(image == nil ? 0.95 : 0.15)], startPoint: .bottomLeading, endPoint: .topTrailing)
                LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .center, endPoint: .bottom)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .task(id: "\(album.name)|\(library.coverVersion)|\(n)") { image = album.name == "Altre" ? nil : await Covers.load(album) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(album.name), \(n) canzoni")
        .accessibilityAddTraits(.isButton)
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
