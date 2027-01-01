import SwiftUI

/// Pagina principale: un'era alla volta, a tutto schermo. Si scorre di lato per cambiare era,
/// in giu' per ultimi ascolti, preferiti e novita'.
struct HomeView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var news: NewsStore
    @EnvironmentObject var player: Player
    @AppStorage("ultimiAscolti") private var recent = Data()
    @State private var going: Place?
    let openNews: () -> Void

    var body: some View {
        GeometryReader { g in
            let safe = g.safeAreaInsets
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 28) {
                    let eras = pages
                    if eras.isEmpty {
                        if !library.busy { EmptyLibrary().padding(.horizontal, 16).padding(.top, safe.top + 80) }
                    } else {
                        EraPager(eras: eras, start: start(eras), size: CGSize(width: g.size.width, height: g.size.height + safe.top + safe.bottom), bottom: safe.bottom + (player.current == nil ? 0 : 70), go: { going = $0 })
                    }
                    below
                }
                .padding(.bottom, player.current == nil ? 24 : 94)
            }
            .ignoresSafeArea(edges: .top)
            .refreshable { await library.refresh(); await news.refresh(force: true); await library.updateFixes(force: true); await library.updateCovers() }
            .overlay(alignment: .topTrailing) {
                NavigationLink { SongsView() } label: {
                    Image(systemName: "magnifyingglass").font(.title3.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 46, height: 46).glass(Circle())
                }
                .buttonStyle(.plain).padding(.trailing, 16).padding(.top, 4)
                .accessibilityLabel("Cerca una canzone")
            }
            .overlay(alignment: .top) { StatusPill() }
        }
        .background { Backdrop().ignoresSafeArea() }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: Binding(get: { going != nil }, set: { if !$0 { going = nil } })) { if let p = going { p.page } }
        .task(id: library.songs.count) { await news.compare(library.songs) }
    }

    /// Le ere e, in mezzo, gli EP e gli album che non sono un'era a se': tutto in ordine di uscita.
    private var pages: [EraItem] {
        let discs = library.periods.discs
        let eras = library.albums.filter { library.periods.position($0.name) != nil }
        guard !eras.isEmpty else { return [] }
        func own(_ era: String, _ disc: String) -> Bool { era == disc || era.hasPrefix(disc + " e ") }
        var out = eras.map { a -> EraItem in
            // Anno di uscita e canzoni ufficiali del disco. L'era prima di Alivë non ha un disco: anni e canzoni che si trovano in streaming.
            let d = discs.first { own(a.name, $0.name) }
            let n = d?.tracks.count ?? library.periods.official(a.name)
            return EraItem(album: a, years: d.map { String($0.order / 10000) } ?? library.periods.years(a.name), count: n == 1 ? "1 canzone" : n == 0 ? "" : "\(n) canzoni", disc: false,
                           order: d?.order ?? library.periods.position(a.name) ?? 0)
        }
        // Le deluxe restano dentro al loro album.
        for d in discs where !d.name.contains("(") && !eras.contains(where: { own($0.name, d.name) }) {
            let have = library.released(d.name)
            out.append(EraItem(album: Album(name: d.name, songs: have), years: String(d.order / 10000), count: d.tracks.count == 1 ? "1 canzone" : "\(d.tracks.count) canzoni", disc: true, order: d.order))
        }
        return out.sorted { $0.order < $1.order }
    }

    /// L'era o il disco dell'ultima canzone ascoltata; la prima volta l'era piu' recente.
    private func start(_ pages: [EraItem]) -> String {
        for id in Recents.ids(recent) {
            guard let s = library.songs.first(where: { $0.id == id }) else { continue }
            if s.isReleased, let d = s.disc, pages.contains(where: { $0.disc && $0.id == d }) { return d }
            if pages.contains(where: { $0.id == s.group }) { return s.group }
        }
        return pages.last(where: { !$0.disc })?.id ?? ""
    }

    @ViewBuilder private var below: some View {
        let last = Recents.ids(recent).compactMap { id in library.songs.first { $0.id == id } }
        let loved = library.songs.filter { library.favorites.contains($0.id) }
        let fresh = Array(news.missing.prefix(3))
        let rest = library.albums.filter { library.periods.position($0.name) == nil }
        if !last.isEmpty { shelf("Ultimi ascoltati", last) }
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
        if !rest.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                head("Fuori dalle ere")
                ForEach(rest) { a in
                    NavigationLink { AlbumView(name: a.name) } label: {
                        HStack {
                            Text(a.name).font(.headline)
                            Spacer()
                            Text("\(a.songs.count)").monospacedDigit().foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 48).padding(.horizontal, 16).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        DiscoverButton()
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
        .contextMenu { Button { player.enqueue(song) } label: { Label("Metti in coda", systemImage: "text.append") } }
    }
}

/// Una pagina della Home: un'era, oppure un disco uscito che non e' un'era a se'.
struct EraItem: Identifiable {
    let album: Album
    let years: String
    let count: String
    let disc: Bool
    let order: Int
    var id: String { album.name }
}

/// Le ere da scorrere di lato, dalla piu' vecchia alla piu' recente, con il passaggio a specchio.
struct EraPager: View {
    @EnvironmentObject var library: Library
    let eras: [EraItem]
    let start: String
    let size: CGSize
    let bottom: CGFloat
    let go: (Place) -> Void
    @State private var at: String?
    @State private var ready = false

    var body: some View {
        Group {
            if #available(iOS 17.0, *) {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) { ForEach(eras) { a in page(a).modifier(Mirror()).id(a.id) } }
                        .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $at)
            } else {
                TabView(selection: $at) { ForEach(eras) { a in page(a).tag(Optional(a.id)) } }
                    .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
        .frame(width: size.width, height: size.height)
        .background(Color.black)
        .onAppear {
            // Solo all'apertura: dopo, resta dove l'hai lasciata.
            guard !ready else { return }
            ready = true
            at = start
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("ep") { at = "DANGEROUS SUMMER" }
            #endif
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ere, scorri di lato")
    }

    private func page(_ a: EraItem) -> some View {
        EraLink(item: a, size: size, bottom: bottom, go: go)
            .frame(width: size.width, height: size.height)
    }
}

/// Le due ere girano come due ante di uno specchio, unite sul bordo che le divide.
@available(iOS 17.0, *)
private struct Mirror: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        let still = still
        content.visualEffect { c, g in
            let w = max(g.size.width, 1)
            let p = min(1, max(-1, g.frame(in: .scrollView(axis: .horizontal)).minX / w))
            return c
                .brightness(still ? 0 : -0.35 * abs(p))
                .rotation3DEffect(.degrees(still ? 0 : p * -62), axis: (x: 0, y: 1, z: 0), anchor: p > 0 ? .leading : .trailing, perspective: 0.9)
        }
    }
}

/// Una pagina: la foto scelta dalla galleria che sfuma nel colore dell'era, davanti nome, anno e canzoni.
struct EraPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var theme: Theme
    let item: EraItem
    let size: CGSize
    let bottom: CGFloat
    let photo: UIImage?
    let frame: EraFrame
    @State private var tone: Color?

    /// Colori scelti da Sinisa. Per le altre ere vale la copertina. "dark": scritta scura su fondo chiaro.
    static let themes: [String: (hex: String, dark: Bool)] = [
        "Alivë": ("1F7A3D", false), "4L": ("7F9AA6", false), "AftërLyfe": ("34373C", false), "2093": ("0E3B29", false),
        "LYFESTYLE": ("B9521A", false), "ADL": ("A3181F", false), "COCOON e nuove": ("F1F1F3", true)
    ]

    var body: some View {
        let album = item.album
        let own = EraPage.themes[album.name.precomposedStringWithCanonicalMapping]
        let tint = own.map { Color(hex: $0.hex) } ?? tone ?? theme.color
        let dark = own?.dark ?? false
        ZStack(alignment: .bottomLeading) {
            tint
            if !dark { Color.black.opacity(0.5) }
            VStack(spacing: 0) {
                Group {
                    if let photo { EraImage(image: photo, frame: frame, size: CGSize(width: size.width, height: size.height * 0.76)) }
                    else { LinearGradient(colors: [tint, tint.opacity(0.7)], startPoint: .top, endPoint: .bottom).frame(height: size.height * 0.76) }
                }
                .mask { LinearGradient(stops: [.init(color: .black, location: 0.6), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                Spacer(minLength: 0)
            }
            // L'ora e la batteria restano leggibili anche sulle foto chiare.
            VStack { LinearGradient(colors: [.black.opacity(0.42), .clear], startPoint: .top, endPoint: .bottom).frame(height: 130); Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 10) {
                Text(album.name == "COCOON e nuove" ? "COCOON" : album.name).font(.system(size: 54, weight: .heavy)).tracking(-1.5).lineLimit(1).minimumScaleFactor(0.5)
                HStack(spacing: 18) {
                    if !item.years.isEmpty { Text(item.years) }
                    if !item.count.isEmpty { Text(item.count) }
                }
                .font(.title3).opacity(0.86)
            }
            .foregroundStyle(dark ? Color(white: 0.07) : .white)
            .padding(.horizontal, 28)
            .padding(.bottom, bottom + 32)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .task(id: "\(album.name)|\(library.coverVersion)") {
            guard own == nil, let i = await Covers.load(album) else { return }
            tone = Color(uiColor: Tone.of(i))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(album.name), \(item.years), \(item.count)")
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
                    // L'elenco non si legge piu' attraverso i due tasti.
                    .background { Rectangle().fill(.ultraThinMaterial).ignoresSafeArea(edges: .top) }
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
