import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

/// Tiene aggiornati il riquadro sulla schermata di blocco e i widget.
@MainActor
final class Live {
    static let shared = Live()
    static var barOn: Bool { UserDefaults.standard.object(forKey: "rigaLettore") as? Bool ?? true }

    private var state = NowState()
    private var mini: Data?
    private var live = false
    private var last: Int? = -2

    /// Riga cantata adesso, per il lettore di sistema.
    private(set) var line = ""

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

struct LiveSection: View {
    @AppStorage("rigaLettore") private var bar = true

    var body: some View {
        Section {
            Toggle("Riga del testo nel lettore dell'iPhone", isOn: $bar)
        } header: { Text("Schermata di blocco e auto") } footer: {
            Text("La riga cantata compare sotto al titolo, al posto dell'artista, anche sullo schermo dell'auto.")
        }
    }
}

#if DEBUG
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
