import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

/// Tiene aggiornati il riquadro sulla schermata di blocco e i widget.
@MainActor
final class Live {
    static let shared = Live()
    static var lockOn: Bool { UserDefaults.standard.bool(forKey: "riquadroTesto") }
    static var barOn: Bool { UserDefaults.standard.object(forKey: "rigaLettore") as? Bool ?? true }

    private var state = NowState()
    private var mini: Data?
    private var live = false
    private var last: Int? = -2
    private var activityBox: Any?
    private var clean = false
    private var rest: Task<Void, Never>?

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
        if playing { rest?.cancel(); rest = nil } else { later() }
    }

    /// In pausa il riquadro resta 20 secondi, poi sparisce. Torna quando riparti dall'app.
    private func later() {
        guard Live.lockOn else { return }
        rest?.cancel()
        let app = UIApplication.shared
        // iOS sospende l'app poco dopo la pausa: chiedo il tempo per spegnere il riquadro.
        let id = app.beginBackgroundTask(withName: "riquadro")
        rest = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            if !Task.isCancelled { await self?.close() }
            app.endBackgroundTask(id)
        }
    }

    private func close() async {
        guard #available(iOS 18.0, *) else { return }
        activityBox = nil
        for a in Activity<LyricActivity>.activities { await a.end(nil, dismissalPolicy: .immediate) }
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
        push(i)
        return true
    }

    func stop() {
        guard live else { return }
        live = false
        line = ""
        end()
    }

    /// L'interruttore in Gestione.
    func switched() { if Live.lockOn { last = -2; tick(state.playing ? Date().timeIntervalSince(state.start) : state.time) } else { end() } }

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

    private func push(_ i: Int?) {
        guard Live.lockOn else { return }
        guard #available(iOS 18.0, *) else { return }
        let after = state.lines.dropFirst((i ?? -1) + 1).first { !$0.s.isEmpty }?.s ?? ""
        let c = LyricActivity.ContentState(title: state.title, artist: state.artist, line: String(line.prefix(160)), next: String(after.prefix(120)),
                                           hex: state.hex, playing: state.playing, cover: state.cover, mini: mini)
        // Passata questa ora il riquadro si considera vecchio: succede solo se l'app viene chiusa.
        let content = ActivityContent(state: c, staleDate: state.playing ? state.end.addingTimeInterval(20) : Date().addingTimeInterval(1800))
        if let a = activityBox as? Activity<LyricActivity>, a.activityState == .active || a.activityState == .stale {
            Task { await a.update(content) }
            return
        }
        guard state.playing, ActivityAuthorizationInfo().areActivitiesEnabled, UIApplication.shared.applicationState != .background else { return }
        if !clean {
            clean = true
            for a in Activity<LyricActivity>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        }
        activityBox = try? Activity.request(attributes: LyricActivity(), content: content)
    }

    private func end() {
        guard #available(iOS 18.0, *) else { return }
        let a = activityBox as? Activity<LyricActivity>
        activityBox = nil
        Task { await a?.end(nil, dismissalPolicy: .immediate) }
    }

    #if DEBUG
    var sample: (NowState, String, String) {
        let i = state.index(at: 13)
        return (state, i.map { state.lines[$0].s } ?? "", state.lines.dropFirst((i ?? -1) + 1).first?.s ?? "")
    }
    #endif
}

struct LiveSection: View {
    @AppStorage("riquadroTesto") private var lock = false
    @AppStorage("rigaLettore") private var bar = true

    var body: some View {
        Section {
            Toggle("Riga del testo nel lettore dell'iPhone", isOn: $bar)
            if #available(iOS 18.0, *) { Toggle("Secondo riquadro con due righe", isOn: $lock).onChange(of: lock) { _ in Live.shared.switched() } }
        } header: { Text("Schermata di blocco e auto") } footer: {
            Text("La riga cantata compare sotto al titolo, al posto dell'artista, anche sullo schermo dell'auto. Il secondo riquadro si aggiunge al lettore dell'iPhone, che iOS non permette di nascondere.")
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
