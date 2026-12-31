import SwiftUI

extension View {
    /// Vetro vero su iOS 26 e successivi, materiale sfocato sui precedenti.
    @ViewBuilder
    func glass<S: Shape>(_ shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
        #endif
    }

    @ViewBuilder
    func glassButton() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { self.buttonStyle(.glass) } else { self.buttonStyle(.bordered) }
        #else
        self.buttonStyle(.bordered)
        #endif
    }

    /// Pagina con lo sfondo colorato che si vede attraverso elenchi e barre.
    func glassPage() -> some View {
        self.scrollContentBackground(.hidden).background { Backdrop().ignoresSafeArea() }
    }

    /// Riga trasparente: effetto leggero, così lo scorrimento resta fluido con migliaia di canzoni.
    func glassCard() -> some View {
        self.padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 0.7) }
            .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// Sfondo: il colore dell'era scelta, oppure la copertina del brano in ascolto molto sfocata.
struct Backdrop: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme

    var body: some View {
        ZStack {
            Color.black
            if theme.byEra {
                LinearGradient(colors: [Theme.ground(theme.eraHex), Theme.ground(theme.eraHex).opacity(0.35)], startPoint: .top, endPoint: .bottom)
            } else if let b = player.backdrop {
                Color.clear.overlay { Image(uiImage: b).resizable().interpolation(.high).scaledToFill().blur(radius: 50) }
                    .clipped().opacity(0.6)
            } else {
                LinearGradient(colors: [theme.color.opacity(0.35), .black], startPoint: .topLeading, endPoint: .center)
            }
            LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
    }
}

struct SongThumb: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var theme: Theme
    let song: Song
    var side: CGFloat = 46
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [theme.color.opacity(0.5), theme.color.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "music.note").foregroundStyle(.white.opacity(0.8))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .task(id: "\(song.id)|\(song.group)|\(library.coverVersion)") {
            let found = await Covers.thumb(song) { library.album(song.group) }
            if !Task.isCancelled { image = found }
        }
        .accessibilityHidden(true)
    }
}
