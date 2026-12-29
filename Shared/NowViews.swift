import SwiftUI
import UIKit

func tinta(_ hex: String) -> Color {
    let v = UInt32(hex, radix: 16) ?? 0x30D158
    return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
}

struct NowCover: View {
    let name: String
    var mini: Data? = nil
    let hex: String
    let side: CGFloat

    var body: some View {
        Group {
            if let i = Shared.image(name) ?? mini.flatMap({ UIImage(data: $0) }) {
                Image(uiImage: i).resizable().interpolation(.high).scaledToFill()
            } else {
                ZStack { tinta(hex).opacity(0.35); Image(systemName: "music.note").font(.system(size: side * 0.4)).foregroundStyle(.white) }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.18, style: .continuous))
        .accessibilityHidden(true)
    }
}

@available(iOS 17.0, *)
struct NowButtons: View {
    let playing: Bool
    let hex: String
    var size: CGFloat = 20

    var body: some View {
        HStack(spacing: size * 0.9) {
            Button(intent: PlayPauseIntent()) {
                Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: size)).frame(minWidth: size * 1.4, minHeight: size * 1.6)
            }.accessibilityLabel(playing ? "Pausa" : "Riproduci")
            Button(intent: NextIntent()) {
                Image(systemName: "forward.fill").font(.system(size: size)).frame(minWidth: size * 1.4, minHeight: size * 1.6)
            }.accessibilityLabel("Canzone successiva")
        }
        .buttonStyle(.plain).foregroundStyle(tinta(hex))
    }
}

/// Riquadro sulla schermata di blocco: riga cantata adesso e quella dopo.
@available(iOS 17.0, *)
struct LockLyrics: View {
    let s: LyricActivity.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                NowCover(name: s.cover, mini: s.mini, hex: s.hex, side: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(s.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                NowButtons(playing: s.playing, hex: s.hex)
            }
            if !s.line.isEmpty || !s.next.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.line.isEmpty ? "♪" : s.line).font(.title3.weight(.bold)).foregroundStyle(tinta(s.hex))
                        .lineLimit(2).minimumScaleFactor(0.75).contentTransition(.opacity)
                    if !s.next.isEmpty { Text(s.next).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
    }
}

/// Versione piccola del riquadro: CarPlay e Apple Watch.
@available(iOS 17.0, *)
struct SmallLyrics: View {
    let s: LyricActivity.ContentState

    var body: some View {
        HStack(spacing: 8) {
            NowCover(name: s.cover, mini: s.mini, hex: s.hex, side: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(s.line.isEmpty ? s.artist : s.line).font(.headline).foregroundStyle(tinta(s.hex)).lineLimit(2).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white).padding(8)
    }
}

/// Widget: quadrato (Home e CarPlay), largo (Home), rettangolo (schermata di blocco).
@available(iOS 17.0, *)
struct NowWidgetView: View {
    enum Shape { case square, wide, lock }
    let state: NowState?
    let date: Date
    let shape: Shape

    private var line: (now: String, next: String) {
        guard let s = state else { return ("", "") }
        let t = s.playing ? date.timeIntervalSince(s.start) : s.time
        if s.playing, t > s.duration + 1 { return ("", "") }
        let i = s.index(at: t)
        let rest = s.lines.dropFirst((i ?? -1) + 1)
        return (i.map { s.lines[$0].s } ?? "", rest.first { !$0.s.isEmpty }?.s ?? "")
    }

    var body: some View {
        if let s = state {
            switch shape {
            case .square:
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top) {
                        NowCover(name: s.cover, hex: s.hex, side: 44)
                        Spacer(minLength: 4)
                        NowButtons(playing: s.playing, hex: s.hex, size: 19)
                    }
                    Text(s.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                    Text(line.now.isEmpty ? (s.lines.isEmpty ? s.artist : "♪") : line.now).font(.headline).foregroundStyle(tinta(s.hex))
                        .lineLimit(3).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).foregroundStyle(.white)
            case .wide:
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        NowCover(name: s.cover, hex: s.hex, side: 44)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(s.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        NowButtons(playing: s.playing, hex: s.hex)
                    }
                    Text(line.now.isEmpty ? "♪" : line.now).font(.title3.weight(.bold)).foregroundStyle(tinta(s.hex)).lineLimit(2).minimumScaleFactor(0.75)
                    Text(line.next).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).foregroundStyle(.white)
            case .lock:
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.title).font(.caption).lineLimit(1).opacity(0.8)
                    Text(line.now.isEmpty ? s.artist : line.now).font(.headline).lineLimit(2).minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("UNR #rr").font(.headline)
                if shape == .lock { Text("Avvia una canzone").font(.caption) } else {
                    Spacer(minLength: 0)
                    NowButtons(playing: false, hex: "30D158", size: 28)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
