import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

/// Tiene aggiornati il riquadro sulla schermata di blocco e i widget.
@MainActor
final class Live {
    static let shared = Live()
    static var barOn: Bool { UserDefaults.standard.object(forKey: "rigaLettore") as? Bool ?? true }

    /// Testo grande sulla copertina: 0 spento, 1 in auto, 2 sempre.
    static var coverMode: Int { UserDefaults.standard.integer(forKey: "copertinaTesto") }

    private var state = NowState()
    private var mini: Data?
    private var live = false
    private var last: Int? = -2

    /// Riga cantata adesso, per il lettore di sistema.
    private(set) var line = ""
    /// La riga dopo.
    var after: String { state.lines.dropFirst((last.flatMap { $0 >= 0 ? $0 : nil } ?? -1) + 1).first { !$0.s.isEmpty }?.s ?? "" }

    /// Canzone, pausa, salto o testo nuovo: aggiorna tutto.
    func set(song: Song?, lyrics: LyricsDoc, artwork: UIImage?, time: Double, duration: Double, playing: Bool) {
        guard let song else { stop(); return }
        var s = NowState()
        s.title = song.title
        s.artist = song.artist
        s.hex = UserDefaults.standard.string(forKey: "colore") ?? "30D158"
        s.playing = playing
        s.time = time
        s.start = Date().addingTimeInterval(-time)
        s.duration = duration
        s.lines = lyrics.isSynced ? lyrics.lines.map { .init(t: $0.time ?? 0, s: $0.text) } : []
        cover(artwork, song.id, &s)
        state = s
        live = true
        last = -2
        Shared.save(s)
        WidgetCenter.shared.reloadTimelines(ofKind: "testo")
        WidgetCenter.shared.reloadTimelines(ofKind: "testone")
        tick(time)
    }

    /// Chiudendo l'app del tutto, e all'avvio: toglie i riquadri rimasti.
    func clear() {
        guard #available(iOS 18.0, *) else { return }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for a in Activity<LyricActivity>.activities { await a.end(nil, dismissalPolicy: .immediate) }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 2)
    }

    /// Chiamato 5 volte al secondo: lavora solo quando cambia la riga. Dice se e' cambiata.
    @discardableResult
    func tick(_ time: Double) -> Bool {
        guard live else { return false }
        let i = state.index(at: time)
        guard i != last else { return false }
        last = i
        line = i.map { state.lines[$0].s } ?? ""
        return true
    }

    func stop() {
        guard live else { return }
        live = false
        line = ""
    }

    private func cover(_ image: UIImage?, _ id: String, _ s: inout NowState) {
        guard let image else { mini = nil; return }
        guard let dir = Shared.group else {
            mini = Covers.shrink(image, 44).jpegData(compressionQuality: 0.4).flatMap { $0.count < 1800 ? $0 : nil }
            return
        }
        s.cover = "cop-" + String(TextTools.key(id).hashValue & 0xFFFFFF, radix: 16) + ".jpg"
        let f = dir.appendingPathComponent(s.cover)
        let fm = FileManager.default
        guard !fm.fileExists(atPath: f.path) else { return }
        for old in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where old.hasPrefix("cop-") && old != state.cover {
            try? fm.removeItem(at: dir.appendingPathComponent(old))
        }
        try? Covers.shrink(image, 200).jpegData(compressionQuality: 0.8)?.write(to: f, options: .atomic)
    }

    #if DEBUG
    var sample: (NowState, String, String) {
        let i = state.index(at: 13)
        return (state, i.map { state.lines[$0].s } ?? "", state.lines.dropFirst((i ?? -1) + 1).first?.s ?? "")
    }
    #endif
}

/// La riga cantata disegnata grande al posto della copertina, per gli schermi dove non si puo' mettere altro.
enum WordCover {
    static func draw(_ line: String, _ next: String, over back: UIImage?, hex: String) -> UIImage {
        let side: CGFloat = 600, pad: CGFloat = 40
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: f).image { c in
            let all = CGRect(x: 0, y: 0, width: side, height: side)
            UIColor.black.setFill()
            c.fill(all)
            back?.draw(in: all, blendMode: .normal, alpha: 0.45)
            let p = NSMutableParagraphStyle()
            p.lineBreakMode = .byWordWrapping
            func text(_ s: String, _ size: CGFloat, _ w: UIFont.Weight, _ color: UIColor) -> NSAttributedString {
                NSAttributedString(string: s, attributes: [.font: UIFont.systemFont(ofSize: size, weight: w), .foregroundColor: color, .paragraphStyle: p])
            }
            func height(_ s: NSAttributedString) -> CGFloat {
                ceil(s.boundingRect(with: CGSize(width: side - pad * 2, height: 4000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
            }
            let room: CGFloat = next.isEmpty ? side - pad * 2 : side - pad * 2 - 120
            var size: CGFloat = 92
            // La parola piu' lunga deve stare in una riga, il resto va a capo.
            let parts: [String] = line.components(separatedBy: " ")
            let long: String = parts.max(by: { $0.count < $1.count }) ?? line
            while size > 34, height(text(line, size, .bold, .white)) > room || text(long, size, .bold, .white).size().width > side - pad * 2 { size -= 4 }
            let big = text(line, size, .bold, .white), h = min(room, height(big))
            big.draw(with: CGRect(x: pad, y: pad + max(0, (room - h) / 2), width: side - pad * 2, height: h), options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine], context: nil)
            guard !next.isEmpty else { return }
            UIColor(tinta(hex)).setFill()
            c.fill(CGRect(x: pad, y: side - pad - 100, width: 56, height: 5))
            text(next, 32, .semibold, UIColor.white.withAlphaComponent(0.7)).draw(with: CGRect(x: pad, y: side - pad - 80, width: side - pad * 2, height: 80), options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine], context: nil)
        }
    }
}

struct LiveSection: View {
    @AppStorage("rigaLettore") private var bar = true
    @AppStorage("copertinaTesto") private var words = 0

    var body: some View {
        Section {
            Toggle("Riga del testo nel lettore dell'iPhone", isOn: $bar)
            Picker("Testo grande sulla copertina", selection: $words) { Text("Spento").tag(0); Text("In auto").tag(1); Text("Sempre").tag(2) }
                .onChange(of: words) { _ in Player.shared.nowPlaying() }
        } header: { Text("Schermata di blocco e auto") } footer: {
            Text("La riga cantata compare sotto al titolo, al posto dell'artista, anche sullo schermo dell'auto. Negli ultimi secondi c'è scritto cosa viene dopo.\n\nCon Testo grande la riga cantata prende il posto della copertina. In auto guardala da fermo, o falla leggere a chi sta accanto.\n\nUNR in CarPlay: Impostazioni dell'iPhone, Generali, CarPlay, la tua auto, Widget. Aggiungi Scegli, Ere e Testo grande.")
        }
    }
}

#if DEBUG
/// Solo per le schermate di prova: i widget per l'auto e la copertina con il testo.
struct CarPreview: View {
    var body: some View {
        if #available(iOS 17.0, *) {
            let (s, a, b) = Live.shared.sample
            let box = RoundedRectangle(cornerRadius: 24)
            VStack(spacing: 18) {
                HStack(spacing: 14) {
                    PickView().padding(14).frame(width: 158, height: 158).background(.white.opacity(0.12), in: box)
                    EraPickView(era: .init(name: "LYFESTYLE", hex: "B9521A")).padding(14).frame(width: 158, height: 158).background(.white.opacity(0.12), in: box)
                }
                NowWidgetView(state: s, date: s.start.addingTimeInterval(13), shape: .words).padding(14).frame(width: 158, height: 158).background(.white.opacity(0.12), in: box)
                Image(uiImage: WordCover.draw(a, b, over: Player.shared.backdrop, hex: s.hex)).resizable().frame(width: 300, height: 300).clipShape(box)
            }
        }
    }
}

/// Solo per le schermate di prova.
struct LivePreview: View {
    var body: some View {
        if #available(iOS 17.0, *) {
            let (s, a, b) = Live.shared.sample
            let c = LyricActivity.ContentState(title: s.title, artist: s.artist, line: a, next: b, hex: s.hex, playing: true, cover: s.cover, mini: nil)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(Shared.group == nil ? "senza cartella comune" : "cartella comune ok").font(.caption)
                    LockLyrics(s: c).background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 24))
                    SmallLyrics(s: c).frame(width: 220).background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
                    NowWidgetView(state: s, date: s.start.addingTimeInterval(13), shape: .square).padding(14).frame(width: 158, height: 158).background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 24))
                    NowWidgetView(state: s, date: s.start.addingTimeInterval(13), shape: .wide).padding(14).frame(width: 338, height: 158).background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 24))
                    NowWidgetView(state: s, date: s.start.addingTimeInterval(13), shape: .lock).frame(width: 160, height: 60)
                }.padding()
            }
        }
    }
}
#endif
