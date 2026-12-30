import AVFoundation
import MediaPlayer
import SwiftUI

/// Il tempo sta a parte: così gli elenchi non si ridisegnano 5 volte al secondo.
@MainActor
final class Clock: ObservableObject {
    @Published var time = 0.0
}

@MainActor
final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Repeat: Int { case off, all, one }
    static let shared = Player()

    @Published private(set) var current: Song?
    @Published private(set) var playing = false
    let clock = Clock()
    let stats = Stats()
    @Published private(set) var lyrics = LyricsDoc()
    @Published private(set) var artwork: UIImage?
    @Published private(set) var backdrop: UIImage?
    @Published private(set) var error: String?
    @Published var repeatMode: Repeat = .all
    @Published private(set) var shuffle = false

    private var audio: AVAudioPlayer?
    private var queue: [Song] = []
    private var original: [Song] = []
    private var index = 0
    private var timer: Timer?
    private var resumeAfterCall = false
    private var later: Task<Void, Never>?
    /// Spostamento dei tempi del testo, dalle correzioni online.
    var shift: @MainActor (String) -> Double = { _ in 0 }

    var duration: Double { audio?.duration ?? current?.duration ?? 0 }

    override init() {
        super.init()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        remote()
        Task { @MainActor in Live.shared.clear() }
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Live.shared.clear() }
        }
        Remote.act = { [weak self] c in await self?.command(c) }
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(routeChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
    }

    /// Vero durante il viaggio nel tempo: ricorda dove sei arrivato.
    private var journey = false

    /// Cambia versione senza perdere la coda.
    func swap(to s: Song) {
        guard queue.indices.contains(index) else { play(s, in: [s]); return }
        let old = queue[index].id
        queue[index] = s
        if let i = original.firstIndex(where: { $0.id == old }) { original[i] = s }
        start(skipBroken: 0)
    }

    func play(_ song: Song, in list: [Song], journey: Bool = false) {
        self.journey = journey
        original = list
        if shuffle {
            queue = [song] + list.filter { $0.id != song.id }.shuffled()
            index = 0
        } else {
            queue = list
            index = list.firstIndex(where: { $0.id == song.id }) ?? 0
        }
        start(skipBroken: 0)
    }

    func playInOrder(_ song: Song, in list: [Song], journey: Bool = false) {
        shuffle = false
        play(song, in: list, journey: journey)
    }

    func shuffleAll(_ list: [Song]) {
        guard let first = list.randomElement() else { return }
        shuffle = true
        play(first, in: list)
    }

    func toggleShuffle() {
        shuffle.toggle()
        guard let now = current else { return }
        if shuffle {
            queue = [now] + original.filter { $0.id != now.id }.shuffled()
            index = 0
        } else {
            queue = original
            index = original.firstIndex(where: { $0.id == now.id }) ?? 0
        }
    }

    func cycleRepeat() { repeatMode = Repeat(rawValue: (repeatMode.rawValue + 1) % 3) ?? .off }

    private func start(skipBroken: Int) {
        guard queue.indices.contains(index) else { return }
        let song = queue[index]
        stats.close()
        audio?.stop()
        audio = nil
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            let a = try AVAudioPlayer(contentsOf: song.url)
            a.delegate = self
            a.prepareToPlay()
            a.play()
            audio = a
            error = nil
        } catch {
            self.error = "Non riesco ad aprire \(song.title)"
            // Un file rovinato non deve fermare la musica.
            if skipBroken < 5, index + 1 < queue.count { index += 1; start(skipBroken: skipBroken + 1) } else { playing = false }
            return
        }
        current = song
        playing = true
        stats.open(song)
        clock.time = 0
        lyrics = LyricsDoc()
        artwork = nil
        tick()
        remember()
        Recents.add(song.id)
        if journey { UserDefaults.standard.set(song.id, forKey: "viaggioDa") }
        nowPlaying()
        Task { await loadExtras(song) }
    }

    private func loadExtras(_ song: Song) async {
        let doc = await LyricsStore.load(id: song.id, url: song.url)
        guard current?.id == song.id else { return }
        lyrics = doc.shifted(shift(song.id))
        nowPlaying()
        var image = Covers.ofDisc(song)
        if image == nil { image = await TagReader.artwork(song.url) }
        if image == nil { image = Covers.custom(song.group) }
        if image == nil, song.group != "Altre" {
            image = await Covers.load(Album(name: song.group, songs: original.filter { $0.group == song.group }))
        }
        guard current?.id == song.id else { return }
        artwork = image
        backdrop = image.map { Covers.tiny($0) }
        nowPlaying()
    }

    func reloadLyrics() {
        guard let s = current else { return }
        Task {
            let d = await LyricsStore.load(id: s.id, url: s.url)
            if current?.id == s.id { lyrics = d.shifted(shift(s.id)); nowPlaying() }
        }
    }

    func toggle() { playing ? pause() : resume() }

    /// Comandi dei widget. Se l'app era chiusa riparte dall'ultima canzone.
    private func command(_ c: String) async {
        if current == nil { restore() }
        else if c == "next" { next() } else { toggle() }
        // Il tempo di preparare testo e copertina prima che il widget si ridisegni.
        try? await Task.sleep(nanoseconds: 400_000_000)
    }

    private func remember() {
        let part = Array(queue[index...].prefix(60))
        if let d = try? JSONEncoder().encode(part) { UserDefaults.standard.set(d, forKey: "ultimaCoda") }
    }

    private func restore() {
        guard let d = UserDefaults.standard.data(forKey: "ultimaCoda"), let l = try? JSONDecoder().decode([Song].self, from: d),
              let s = l.first(where: { FileManager.default.fileExists(atPath: $0.url.path) }) else { return }
        play(s, in: l)
    }

    func pause() {
        audio?.pause()
        playing = false
        timer?.invalidate()
        stats.save()
        nowPlaying()
    }

    func resume() {
        guard let a = audio else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        a.play()
        playing = true
        tick()
        nowPlaying()
    }

    func seek(_ t: Double) {
        guard let a = audio else { return }
        // Fermo un istante l'audio durante il salto: spostarlo mentre suona lo fa andare a scatti.
        if playing { a.pause() }
        a.currentTime = min(max(0, t), max(0, a.duration - 0.2))
        if playing { a.play() }
        clock.time = a.currentTime
        // Schermata di blocco e widget si aggiornano dopo, una volta sola, senza frenare l'audio.
        later?.cancel()
        later = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            if !Task.isCancelled { self?.nowPlaying() }
        }
    }

    func next(auto: Bool = false) {
        guard !queue.isEmpty else { return }
        if auto && repeatMode == .one { start(skipBroken: 0); return }
        if index + 1 < queue.count { index += 1 }
        else if repeatMode == .off && auto { seek(0); pause(); return }
        else { index = 0 }
        start(skipBroken: 0)
    }

    func previous() {
        if clock.time > 3 || index == 0 { seek(0); return }
        index -= 1
        start(skipBroken: 0)
    }

    func stopIfPlaying(_ id: String) {
        queue.removeAll { $0.id == id }
        original.removeAll { $0.id == id }
        if current?.id == id {
            audio?.stop()
            audio = nil
            current = nil
            playing = false
            timer?.invalidate()
            index = 0
            nowPlaying()
        } else if let c = current {
            index = queue.firstIndex(where: { $0.id == c.id }) ?? 0
        }
    }

    private func tick() {
        timer?.invalidate()
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let a = self.audio, self.playing else { return }
                self.clock.time = a.currentTime
                self.stats.tick(a.currentTime)
                if Live.shared.tick(a.currentTime), Live.barOn { self.systemPlayer() }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard player === self.audio else { return }
            self.next(auto: true)
        }
    }

    @objc nonisolated private func interrupted(_ n: Notification) {
        let type = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        let opts = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        Task { @MainActor in
            if type == AVAudioSession.InterruptionType.began.rawValue {
                self.resumeAfterCall = self.playing
                if self.playing { self.pause() }
            } else if self.resumeAfterCall, AVAudioSession.InterruptionOptions(rawValue: opts).contains(.shouldResume) {
                self.resume()
            }
        }
    }

    @objc nonisolated private func routeChanged(_ n: Notification) {
        let reason = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
        Task { @MainActor in if self.playing { self.pause() } }
    }

    private func remote() {
        let c = MPRemoteCommandCenter.shared()
        func on(_ cmd: MPRemoteCommand, _ f: @escaping @MainActor (Player) -> Void) {
            cmd.addTarget { [weak self] _ in
                Task { @MainActor in if let self { f(self) } }
                return .success
            }
        }
        on(c.playCommand) { $0.resume() }
        on(c.pauseCommand) { $0.pause() }
        on(c.togglePlayPauseCommand) { $0.toggle() }
        on(c.nextTrackCommand) { $0.next() }
        on(c.previousTrackCommand) { $0.previous() }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let t = e.positionTime
            Task { @MainActor in self?.seek(t) }
            return .success
        }
    }

    nonisolated private static func cover(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    func nowPlaying() {
        Live.shared.set(song: current, lyrics: lyrics, artwork: artwork, time: audio?.currentTime ?? 0, duration: duration, playing: playing)
        systemPlayer()
    }

    private func systemPlayer() {
        guard let s = current else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var i: [String: Any] = [
            MPMediaItemPropertyTitle: s.title,
            MPMediaItemPropertyArtist: Live.barOn && !Live.shared.line.isEmpty ? Live.shared.line : s.artist,
            MPMediaItemPropertyAlbumTitle: s.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: audio?.currentTime ?? 0,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
        ]
        if let a = artwork { i[MPMediaItemPropertyArtwork] = Player.cover(a) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = i
    }
}
