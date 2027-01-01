import SwiftUI

/// Un album della pagina Album o della Home. Un tocco entra; tenendo premuto esce la carta di vetro.
struct Place: Identifiable {
    enum Kind { case era, disc, only(String), never(Scrapped), home(disc: Bool) }
    let kind: Kind
    let album: Album
    let info: String
    var id: String { album.name }

    /// La pagina intera.
    @ViewBuilder var page: some View {
        switch kind {
        case .era: AlbumView(name: album.name)
        case .disc: DiscView(name: album.name)
        case .only(let c): ExclusiveView(code: c)
        case .never(let s): ScrappedView(item: s)
        case .home(let d): if d { DiscView(name: album.name).toolbar { EraPhotoButton(era: album.name) } } else { EraView(name: album.name) }
        }
    }

    /// Le stesse canzoni della pagina, nello stesso ordine.
    @MainActor func songs(_ library: Library) -> [Song] {
        func byDate(_ l: [Song]) -> [Song] { l.sorted { ($0.order ?? Int.max, $0.title) < ($1.order ?? Int.max, $1.title) } }
        let unreleased = { byDate(library.grouped(versionsOf: library.songs.filter { $0.group == album.name && $0.isUnreleased })) }
        switch kind {
        case .era, .home(disc: false): return unreleased()
        case .disc, .home(disc: true): return library.released(album.name)
        case .only: return album.songs
        case .never: return byDate(library.grouped(versionsOf: album.songs))
        }
    }

    var isDisc: Bool { switch kind { case .disc, .home(disc: true): return true; default: return false } }
}

/// La carta aperta adesso: una sola, sopra tutta l'app.
@MainActor final class Pop: ObservableObject {
    static let shared = Pop()
    struct Item { let place: Place; let from: CGRect; let enter: () -> Void }
    @Published var item: Item?
}

extension View {
    /// Tocco: entra nella pagina. Tenuto premuto: l'album si ingrandisce li' dov'e'.
    func opens(_ place: Place, enter: @escaping () -> Void) -> some View { modifier(AlbumPress(place: place, enter: enter)) }
}

private struct AlbumPress: ViewModifier {
    final class Spot { var rect = CGRect.zero }
    let place: Place
    let enter: () -> Void
    @State private var spot = Spot()
    @State private var down = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(down ? 0.96 : 1)
            .animation(.easeOut(duration: 0.2), value: down)
            // Dove si trova sullo schermo: serve solo al momento del tocco, non ridisegna niente.
            .background { GeometryReader { g in let r = g.frame(in: .global); Color.clear.onAppear { spot.rect = r }.onChange(of: r) { spot.rect = $0 } } }
            .contentShape(Rectangle())
            .onTapGesture(perform: enter)
            .onLongPressGesture(minimumDuration: 0.3, maximumDistance: 12) { show() } onPressingChanged: { down = $0 }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Anteprima delle canzoni") { show() }
    }

    private func show() {
        guard Pop.shared.item == nil else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        var r = spot.rect
        if case .home = place.kind { let s = r.width * 0.72; r = CGRect(x: r.midX - s / 2, y: r.midY - s / 2, width: s, height: s) } else { r.size.height = r.width }
        Pop.shared.item = .init(place: place, from: r, enter: enter)
    }
}

/// Sopra a tutto: dietro si sfoca, davanti la carta. Si chiude toccando fuori.
struct PopLayer: View {
    @ObservedObject private var pop = Pop.shared
    var body: some View {
        ZStack { if let i = pop.item { PopCard(item: i).id(i.place.id) } }
    }
}

private struct PopCard: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.accessibilityReduceMotion) private var still
    let item: Pop.Item
    @State private var open = false
    @State private var closing = false
    @State private var songs: [Song] = []

    var body: some View {
        GeometryReader { g in
            let full = CGSize(width: min(g.size.width - 32, 480), height: min(g.size.height * 0.72, 680))
            let now = open || still ? full : item.from.size
            let at = open || still ? CGPoint(x: g.size.width / 2, y: g.size.height / 2) : CGPoint(x: item.from.midX, y: item.from.midY)
            let shape = RoundedRectangle(cornerRadius: open ? 32 : 12, style: .continuous)
            ZStack {
                ZStack { Rectangle().fill(.ultraThinMaterial); Color.black.opacity(0.3) }
                    .opacity(open ? 1 : 0)
                    .contentShape(Rectangle()).onTapGesture { close() }
                    .accessibilityLabel("Chiudi").accessibilityAddTraits(.isButton)
                ZStack {
                    inside.frame(width: full.width, height: full.height).opacity(open ? 1 : 0)
                    // All'inizio si vede la copertina, che si scioglie nell'elenco mentre cresce.
                    cover.frame(width: now.width, height: now.width).opacity(open ? 0 : 1).allowsHitTesting(false)
                }
                .frame(width: now.width, height: now.height)
                .background(Color.black.opacity(open ? 0.28 : 0))
                .clipShape(shape)
                .glass(shape)
                .overlay { shape.strokeBorder(Color.white.opacity(open ? 0.16 : 0), lineWidth: 0.8) }
                .opacity(open || !hidden ? 1 : 0)
                .position(at)
            }
        }
        .ignoresSafeArea()
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .onAppear {
            songs = item.place.songs(library)
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { open = true }
        }
    }

    /// Dalla Home la carta nasce dalla foto dell'era, non da una copertina: compare crescendo.
    private var hidden: Bool { if case .home = item.place.kind { return true }; return still }

    @ViewBuilder private var cover: some View {
        if case .never(let s) = item.place.kind { ScrappedCover(item: s, songs: item.place.album.songs) } else { AlbumCover(album: item.place.album) }
    }

    private var inside: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                cover.frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.place.album.name).font(.title3.bold()).lineLimit(2).minimumScaleFactor(0.8)
                    if !item.place.info.isEmpty { Text(item.place.info).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 0)
                Button { player.playAll(songs) } label: { Image(systemName: "play.fill").font(.title3).frame(width: 48, height: 48).background(Color.white.opacity(0.14), in: Circle()) }
                    .buttonStyle(.plain).disabled(songs.isEmpty).accessibilityLabel("Riproduci")
            }
            .padding(16)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 20).onEnded { if $0.translation.height > 60 { close() } })
            ScrollView {
                LazyVStack(spacing: 8) { ForEach(songs) { SongRow(song: $0, list: songs, inDisc: true, dated: !item.place.isDisc) } }
                    .padding(.horizontal, 12).padding(.bottom, 12)
            }
            Button { close(then: item.enter) } label: { Text("Apri l'album").font(.headline).frame(maxWidth: .infinity, minHeight: 50).contentShape(Rectangle()) }
                .buttonStyle(.plain).background(Color.white.opacity(0.08))
        }
    }

    private func close(then: (() -> Void)? = nil) {
        guard !closing else { return }
        closing = true
        withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { open = false }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 280_000_000)
            Pop.shared.item = nil
            then?()
        }
    }
}
