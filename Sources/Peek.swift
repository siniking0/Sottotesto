import SwiftUI

/// Un album aperto da fuori: sale una scheda sopra la pagina, senza lasciarla.
/// Parte a tre quarti; dalla maniglia in alto si fa piu' bassa o a tutto schermo.
struct Peek: Identifiable {
    enum Kind { case era(String), disc(String), only(String), never(Scrapped), home(String, disc: Bool) }
    let kind: Kind
    var id: String {
        switch kind {
        case .era(let n): return "u" + n
        case .disc(let n): return "r" + n
        case .only(let c): return "e" + c
        case .never(let s): return "m\(s.id)"
        case .home(let n, let d): return (d ? "hr" : "hu") + n
        }
    }
}

private struct PeekKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// La pagina e' dentro la scheda: testata piu' bassa, cosi' si vedono subito le canzoni.
    var peeking: Bool { get { self[PeekKey.self] } set { self[PeekKey.self] = newValue } }
}

struct PeekSheet: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme
    @Environment(\.dismiss) private var dismiss
    let item: Peek
    @State private var size = PeekSheet.start
    @State private var full = false

    private static var start: PresentationDetent {
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments
        if a.contains("apri50") { return .fraction(0.5) }
        if a.contains("apri100") { return .large }
        #endif
        return .fraction(0.75)
    }

    var body: some View {
        NavigationStack {
            page.toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Chiudi")
                }
            }
        }
        .environment(\.peeking, true)
        .overlay(alignment: .top) { NoticePill() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if player.current != nil { MiniPlayer().contextMenu { if let s = player.current { MarkMenu(song: s) } }.onTapGesture { full = true } }
        }
        .fullScreenCover(isPresented: $full) { PlayerView().tint(theme.color).preferredColorScheme(.dark) }
        .presentationDetents([.fraction(0.5), .fraction(0.75), .large], selection: $size)
        .presentationDragIndicator(.visible)
        .scrollsInside()
        .tint(theme.color)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var page: some View {
        switch item.kind {
        case .era(let n): AlbumView(name: n)
        case .disc(let n): DiscView(name: n)
        case .only(let c): ExclusiveView(code: c)
        case .never(let s): ScrappedView(item: s)
        // Dalla Home: con il tasto per cambiare la foto dell'era.
        case .home(let n, let d): if d { DiscView(name: n).toolbar { EraPhotoButton(era: n) } } else { EraView(name: n) }
        }
    }
}

private extension View {
    /// Il dito sull'elenco scorre le canzoni; la scheda si allarga solo dalla maniglia.
    @ViewBuilder func scrollsInside() -> some View {
        if #available(iOS 16.4, *) { presentationContentInteraction(.scrolls) } else { self }
    }
}

/// Copertina e titolo di un album: uno sotto l'altro nella pagina, affiancati nella scheda.
struct AlbumHead<Cover: View, Info: View>: View {
    @Environment(\.peeking) private var peeking
    var side: CGFloat = 250
    @ViewBuilder let cover: () -> Cover
    @ViewBuilder let info: () -> Info

    var body: some View {
        if peeking {
            HStack(spacing: 14) {
                cover().frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 4) { info() }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
        } else {
            VStack(spacing: 14) {
                cover().frame(maxWidth: side)
                VStack(spacing: 4) { info() }.multilineTextAlignment(.center)
            }
        }
    }
}
