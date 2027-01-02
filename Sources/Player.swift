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
    @Published var repeatMode: Repeat = (UserDefaults.standard.object(forKey: "ripeti") as? Int).flatMap { Repeat(rawValue: $0) } ?? .all {
        didSet { UserDefaults.standard.set(repeatMode.rawValue, forKey: "ripeti") }
    }
    @Published private(set) var shuffle = false

    /// Copertina per la schermata di blocco: la stessa a ogni riga cantata.
    private var systemCover: MPMediaItemArtwork?
    /// "Dopo: ..." negli ultimi secondi, sullo schermo dell'auto e sulla schermata di blocco.
    private var soon: String?
    private var audio: AVAudioPlayer?
    private var queue: [Song] = []
    /// Messe in coda da te: suonano dopo quella in corso, poi si riprende l'elenco da dove era.
    @Published private(set) var waiting: [Song] = []
    /// La canzone della coda che sta suonando adesso, fuori dall'elenco.
    private var guest: Song?
    /// Conferma breve sullo schermo.
    @Published var notice: String?
    private var hide: Task<Void, Never>?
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
            MainActor.assumeIsolated { Player.shared.stats.save(now: true); Live.shared.clear() }
        }
        Remote.act = { [weak self] c in await self?.command(c) }
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(routeChanged(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
    }

    /// Dopo il ripristino di una copia.
    func reloadRepeat() { if let r = (UserDefaults.standard.object(forKey: "ripeti") as? Int).flatMap({ Repeat(rawValue: $0) }) { repeatMode = r } }

    /// Vero durante il viaggio nel tempo: ricorda dove sei arrivato.
    private var journey = false
    /// Timer di spegnimento: a un'ora precisa, oppure alla fine della canzone.
    @Published private(set) var sleepAt: Date?
    @Published private(set) var sleepAtEnd = false

    func sleep(minutes: Int?) {
        sleepAtEnd = false
        sleepAt = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        audio?.volume = 1
        guard let end = sleepAt else { return }
        // Scaduto mentre e' in pausa: la luna si spegne lo stesso.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, end.timeIntervalSinceNow) * 1e9) + 500_000_000)
            if let self, self.sleepAt == end { self.dropOldSleep() }
        }
    }

    func sleepAfterSong() { sleep(minutes: nil); sleepAtEnd = true }

    /// Negli ultimi 10 secondi il volume scende, poi pausa. Con un testo a tempo prima finisce la riga.
    private func checkSleep(_ a: AVAudioPlayer) {
        guard let end = sleepAt else { return }
        var left = end.timeIntervalSinceNow
        // Il punto della canzone in cui scade il timer: se li' si canta, si arriva alla riga dopo.
        if let stop = lineEnd(a.currentTime + left) { left = stop - a.currentTime }
        if left <= 0 { sleepAt = nil; pause(); a.volume = 1 } else { a.volume = left < 10 ? Float(left / 10) : 1 }
    }

    /// Quando finisce la riga cantata in quel punto. Nil se non c'e' un testo a tempo, se li' nessuno canta o se manca piu' di 12 secondi.
    private func lineEnd(_ point: Double) -> Double? {
        // Punto sotto zero: la canzone e' partita a timer gia' scaduto, non si aspetta.
        guard point >= 0, lyrics.isSynced, let now = lyrics.lines.last(where: { ($0.time ?? .infinity) <= point }), !now.text.isEmpty,
              let next = lyrics.lines.first(where: { ($0.time ?? -1) > point })?.time, next - point <= 12 else { return nil }
        return next
    }

    /// Scaduto mentre era in pausa: non deve fermare la musica appena riparte.
    private func dropOldSleep() { if !playing, let e = sleepAt, e <= Date() { sleepAt = nil } }

    /// Pronta ma mai partita: conta tra gli ultimi ascolti solo quando premi play.
    private var untouched = false
    /// Rimessa solo una parte dell'elenco: quello intero su disco non si tocca finche' non premi play.
    private var partial = false
    private var savedAt = 0.0
    /// Dove ti eri fermato e quando: dopo una chiamata o una pausa lunga si riparte da capo frase.
    private var stopped: (at: Double, when: Date)?

    /// Ricorda canzone e minuto, per riaprire l'app da qui.
    func savePoint() {
        guard let s = current, let a = audio else { return }
        savedAt = a.currentTime
        UserDefaults.standard.set(["id": s.id, "t": a.currentTime] as [String: Any], forKey: "ultimoPunto")
    }

    private func begun(_ s: Song) {
        untouched = false
        partial = false
        Recents.add(s.id)
        if journey, guest == nil { UserDefaults.standard.set(s.id, forKey: "viaggioDa") }
    }

    /// Cambia versione senza perdere la coda, e riparte dalla stessa frase quando si trova.
    func swap(to s: Song) {
        guard let c = current, c.id != s.id else { return }
        Task {
            let d = timed(await LyricsStore.load(id: s.id, url: s.url), s.id)
            guard current?.id == c.id else { return }
            func rows(_ l: LyricsDoc) -> [Match.Row] { l.isSynced ? l.lines.map { .init(t: $0.time ?? 0, s: $0.text) } : [] }
            put(s, at: Match.point(audio?.currentTime ?? 0, from: rows(lyrics), length: duration, to: rows(d), other: s.duration) ?? 0)
        }
    }

    private func put(_ s: Song, at: Double) {
        if guest != nil { guest = s; start(skipBroken: 0, at: at); return }
        guard queue.indices.contains(index) else { play(s, in: [s]); return }
        let old = queue[index].id
        queue[index] = s
        if let i = original.firstIndex(where: { $0.id == old }) { original[i] = s }
        start(skipBroken: 0, at: at)
    }

    /// Suona subito questa, poi si riprende l'elenco da dove era.
    func visit(_ s: Song) {
        guard queue.indices.contains(index) else { play(s, in: [s]); return }
        guest = s
        start(skipBroken: 0)
    }

    func play(_ song: Song, in list: [Song], journey: Bool = false) {
        self.journey = journey
        guest = nil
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

    /// Tasto Riproduci: in ordine, oppure mescolate se la modalita' casuale e' accesa.
    func playAll(_ list: [Song]) {
        guard let first = shuffle ? list.randomElement() : list.first else { return }
        play(first, in: list)
    }

    func shuffleAll(_ list: [Song]) {
        guard let first = list.randomElement() else { return }
        shuffle = true
        play(first, in: list)
    }

    func toggleShuffle() {
        shuffle.toggle()
        guard current != nil, queue.indices.contains(index) else { return }
        // Se suona una della coda, l'elenco resta fermo alla canzone di prima.
        let now = queue[index]
        if shuffle {
            queue = [now] + original.filter { $0.id != now.id }.shuffled()
            index = 0
        } else {
            queue = original
            index = original.firstIndex(where: { $0.id == now.id }) ?? 0
        }
        remember()
    }

    // MARK: Coda

    func enqueue(_ s: Song) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard current != nil else { play(s, in: [s]); return }
        waiting.append(s)
        remember()
        say("In coda: " + s.title)
    }

    func moveWaiting(from: IndexSet, to: Int) { waiting.move(fromOffsets: from, toOffset: to); remember() }
    func removeWaiting(at: IndexSet) { waiting.remove(atOffsets: at); remember() }
    func clearWaiting() { waiting = []; remember() }

    /// Quelle che vengono dopo nell'elenco.
    var following: [Song] { index + 1 < queue.count ? Array(queue[(index + 1)...].prefix(40)) : [] }

    /// Salta a una di quelle che vengono dopo. La coda resta.
    func jump(_ n: Int) {
        guard queue.indices.contains(index + 1 + n) else { return }
        guest = nil
        index += 1 + n
        start(skipBroken: 0)
    }

    private func say(_ t: String) {
        notice = t
        hide?.cancel()
        hide = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    /// Passa alla prossima: prima la coda, poi l'elenco. Falso se e' finito tutto.
    private func step() -> Bool {
        if !waiting.isEmpty { guest = waiting.removeFirst(); return true }
        guard index + 1 < queue.count else { return false }
        guest = nil
        index += 1
        return true
    }

    func cycleRepeat() { repeatMode = Repeat(rawValue: (repeatMode.rawValue + 1) % 3) ?? .off }

    private func start(skipBroken: Int, paused: Bool = false, at: Double = 0) {
        guard queue.indices.contains(index) else { return }
        let song = guest ?? queue[index]
        dropOldSleep()
        stopped = nil
        stats.close()
        audio?.stop()
        audio = nil
        do {
            // In pausa non si prende l'audio: potrebbe star suonando un'altra app.
            if !paused { try AVAudioSession.sharedInstance().setActive(true) }
            let a = try AVAudioPlayer(contentsOf: song.url)
            a.delegate = self
            if at > 0, at < a.duration - 5 { a.currentTime = at }
            // Negli ultimi secondi del timer anche la canzone nuova parte gia' piano.
            if let left = sleepAt?.timeIntervalSinceNow, left < 10 { a.volume = Float(max(0, left / 10)) }
            if !paused { a.prepareToPlay(); a.play() }
            audio = a
            error = nil
        } catch {
            self.error = "Non riesco ad aprire \(song.title)"
            // Un file rovinato non deve fermare la musica.
            if skipBroken < 5, step() { start(skipBroken: skipBroken + 1, paused: paused) } else { playing = false }
            return
        }
        current = song
        playing = !paused
        stats.open(song)
        clock.time = audio?.currentTime ?? 0
        lyrics = LyricsDoc()
        artwork = nil
        systemCover = nil
        soon = nil
        if paused { timer?.invalidate(); untouched = true } else { tick(); begun(song) }
        remember()
        savePoint()
        nowPlaying()
        Task { await loadExtras(song) }
    }

    private func loadExtras(_ song: Song) async {
        let doc = await LyricsStore.load(id: song.id, url: song.url)
        guard current?.id == song.id else { return }
        lyrics = timed(doc, song.id)
        nowPlaying()
        var image = Covers.ofDisc(song)
        if image == nil { image = await TagReader.artwork(song.url) }
        if image == nil { image = SongCovers.image(song) }
        if image == nil { image = Covers.custom(song.group) }
        if image == nil, song.group != "Altre" {
            image = await Covers.load(Album(name: song.group, songs: original.filter { $0.group == song.group }))
        }
        guard current?.id == song.id else { return }
        // Rimpicciolita una volta sola, fuori dal main thread.
        let source = image
        let made = await Task.detached(priority: .userInitiated) { () -> (UIImage, UIImage, UIImage)? in
            guard let i = source else { return nil }
            let big = Covers.shrink(i, 1200)
            return (big.preparingForDisplay() ?? big, Covers.shrink(i, 600), Covers.tiny(i))
        }.value
        guard current?.id == song.id else { return }
        artwork = made?.0
        systemCover = made.map { Player.cover($0.1) }
        backdrop = made?.2
        nowPlaying()
    }

    /// I tempi con le correzioni online (non per i testi messi a tempo qui) e con il tuo ritocco.
    func timed(_ d: LyricsDoc, _ id: String) -> LyricsDoc { d.shifted((d.raw.hasPrefix(TempoHunt.tag) ? 0 : shift(id)) + Nudge.of(id)) }

    func reloadLyrics() {
        guard let s = current else { return }
        Task {
            let d = await LyricsStore.load(id: s.id, url: s.url)
            if current?.id == s.id { lyrics = timed(d, s.id); nowPlaying() }
        }
    }

    func toggle() { playing ? pause() : resume() }

    /// Comandi dei widget. Se l'app era chiusa riparte dall'ultima canzone.
    private func command(_ c: String) async {
        if c.hasPrefix("scegli:") { pick(String(c.dropFirst(7))) }
        else if current == nil { restore() }
        else if c == "next" { next() } else { toggle() }
        // Il tempo di preparare testo e copertina prima che il widget si ridisegni.
        try? await Task.sleep(nanoseconds: 400_000_000)
    }

    /// Dai widget in auto: preferiti, casuale, riscoperta o un'era intera.
    private func pick(_ what: String) {
        if what == "riprendi" { if current == nil { restore() } else if !playing { resume() }; return }
        let all = Library.cached().filter { FileManager.default.fileExists(atPath: $0.url.path) }
        switch what {
        case "preferiti":
            let ids = Set(UserDefaults.standard.stringArray(forKey: "preferiti") ?? [])
            playAll(all.filter { ids.contains($0.id) })
        case "casuale": shuffleAll(Library.heads(all))
        case "riscoperta":
            let heard = stats.everHeard
            let list = Library.heads(all).filter { !heard.contains($0.id) }.shuffled()
            if let f = list.first { play(f, in: list) }
        default:
            guard what.hasPrefix("era:") else { return }
            let name = String(what.dropFirst(4))
            playAll(Library.heads(all.filter { $0.group == name }).sorted { ($0.order ?? Int.max) < ($1.order ?? Int.max) })
        }
    }

    private func remember() {
        guard queue.indices.contains(index) else { return }
        let part = Array(([guest ?? queue[index]] + waiting + queue[(index + 1)...]).prefix(60))
        if let d = try? JSONEncoder().encode(part) { UserDefaults.standard.set(d, forKey: "ultimaCoda") }
        guard !partial else { return }
        let place = Place(queue: queue.map { $0.id }, original: shuffle ? original.map { $0.id } : nil, index: index,
                          waiting: waiting.map { $0.id }, guest: guest?.id, journey: journey, shuffle: shuffle)
        Player.disk.async { if let d = try? JSONEncoder().encode(place) { try? d.write(to: Player.placeFile, options: .atomic) } }
    }

    /// L'elenco intero, con il punto, le canzoni messe in coda da te e il Viaggio: alla riapertura torna tutto com'era.
    private struct Place: Codable {
        var queue: [String]
        var original: [String]?
        var index: Int
        var waiting: [String]
        var guest: String?
        var journey: Bool
        var shuffle: Bool
    }
    nonisolated private static let disk = DispatchQueue(label: "unr.coda", qos: .utility)
    nonisolated private static var placeFile: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("coda.json") }

    /// Rimette l'elenco intero. Falso se non c'e' o se le canzoni non ci sono piu'.
    private func rebuild(_ songs: [Song]) -> Bool {
        guard let d = try? Data(contentsOf: Player.placeFile), let p = try? JSONDecoder().decode(Place.self, from: d) else { return false }
        // Solo le canzoni che ci sono ancora: l'elenco salvato puo' essere piu' vecchio dei file.
        var wanted = Set(p.queue)
        wanted.formUnion(p.waiting)
        wanted.formUnion(p.original ?? [])
        if let g = p.guest { wanted.insert(g) }
        let there = songs.filter { wanted.contains($0.id) && FileManager.default.fileExists(atPath: $0.url.path) }
        let by = Dictionary(there.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let kept = p.queue.enumerated().filter { by[$0.element] != nil }
        guard !kept.isEmpty else { return false }
        queue = kept.compactMap { by[$0.element] }
        index = kept.firstIndex(where: { $0.offset >= p.index }) ?? kept.count - 1
        shuffle = p.shuffle
        original = p.original.map { $0.compactMap { by[$0] } } ?? queue
        waiting = p.waiting.compactMap { by[$0] }
        guest = p.guest.flatMap { by[$0] }
        journey = p.journey
        // Suonava una messa in coda e quella dell'elenco non c'e' piu': la seguente non si salta.
        if guest != nil, kept[index].offset > p.index { waiting.append(queue[index]) }
        return true
    }

    /// L'ultima canzone con tutto il suo elenco, dal minuto in cui eri. Con "paused" resta ferma finche' non premi play.
    func restore(_ songs: [Song] = [], paused: Bool = false) {
        guard current == nil else { return }
        let all = songs.isEmpty ? Library.cached() : songs
        if !rebuild(all) {
            // Salvato da una versione prima: solo la canzone e quelle che venivano dopo.
            guard let d = UserDefaults.standard.data(forKey: "ultimaCoda"), let l = try? JSONDecoder().decode([Song].self, from: d) else { return }
            let by = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let list = l.map { by[$0.id] ?? $0 }.filter { FileManager.default.fileExists(atPath: $0.url.path) }
            guard !list.isEmpty else { return }
            journey = false
            guest = nil
            original = list
            queue = list
            index = 0
            partial = paused && FileManager.default.fileExists(atPath: Player.placeFile.path)
        }
        let p = UserDefaults.standard.dictionary(forKey: "ultimoPunto"), same = p?["id"] as? String == (guest ?? queue[index]).id
        start(skipBroken: 0, paused: paused, at: same ? p?["t"] as? Double ?? 0 : 0)
    }

    /// Inizio della riga che si stava cantando. Solo con un testo a tempo, e non se la riga e' lontana.
    private func lineStart(_ now: Double) -> Double? {
        guard lyrics.isSynced, let l = lyrics.lines.last(where: { ($0.time ?? .infinity) <= now }),
              !l.text.isEmpty, let t = l.time, now - t < 10 else { return nil }
        return max(0, t)
    }

    func pause() {
        if playing, let a = audio { stopped = (a.currentTime, Date()) }
        audio?.pause()
        playing = false
        timer?.invalidate()
        savePoint()
        stats.save(now: true)
        nowPlaying()
    }

    func resume() {
        guard let a = audio else { return }
        dropOldSleep()
        try? AVAudioSession.sharedInstance().setActive(true)
        a.volume = 1
        // Se nel frattempo hai spostato il punto, resta dove l'hai messo.
        if let s = stopped, Date().timeIntervalSince(s.when) > 30, abs(a.currentTime - s.at) < 0.5, let t = lineStart(a.currentTime) {
            a.currentTime = t
            clock.time = t
        }
        stopped = nil
        a.play()
        playing = true
        if untouched, let s = current { begun(s) }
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
        if auto, sleepAtEnd {
            // La prossima e' pronta, ferma.
            sleepAtEnd = false
            if repeatMode != .one, !step() { guest = nil; index = 0 }
            start(skipBroken: 0, paused: true)
            return
        }
        if auto && repeatMode == .one { start(skipBroken: 0); return }
        if !step() {
            if repeatMode == .off && auto { seek(0); pause(); return }
            guest = nil
            index = 0
        }
        start(skipBroken: 0)
    }

    /// Quella che parte andando avanti e quella che torna andando indietro: la barra le mostra mentre scorri.
    var after: Song? { waiting.first ?? (queue.indices.contains(index + 1) ? queue[index + 1] : queue.first) }
    var before: Song? { guest != nil ? (queue.indices.contains(index) ? queue[index] : nil) : (queue.indices.contains(index - 1) ? queue[index - 1] : nil) }

    /// skip: va subito a quella prima, senza ripartire da capo.
    func previous(skip: Bool = false) {
        if (!skip && clock.time > 3) || (guest == nil && index == 0) { seek(0); return }
        if guest != nil { guest = nil } else { index -= 1 }
        start(skipBroken: 0)
    }

    func stopIfPlaying(_ id: String) { stopIfPlaying([id]) }

    /// Canzoni tolte dal telefono: escono dall'elenco, e il punto resta dove eri.
    func stopIfPlaying(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let before = queue.prefix(index).filter { !ids.contains($0.id) }.count
        waiting.removeAll { ids.contains($0.id) }
        queue.removeAll { ids.contains($0.id) }
        original.removeAll { ids.contains($0.id) }
        index = min(before, max(0, queue.count - 1))
        if let c = current, ids.contains(c.id) {
            audio?.stop()
            audio = nil
            current = nil
            guest = nil
            playing = false
            timer?.invalidate()
            nowPlaying()
        }
        remember()
    }

    private func tick() {
        timer?.invalidate()
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let a = self.audio, self.playing else { return }
                self.clock.time = a.currentTime
                self.stats.tick(a.currentTime)
                if abs(a.currentTime - self.savedAt) > 15 { self.savePoint() }
                self.checkSleep(a)
                let line = Live.shared.tick(a.currentTime), soon = self.upNext(a)
                if (line || soon != self.soon), Live.barOn || Live.coverMode > 0 { self.soon = soon; self.systemPlayer() }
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
                if self.playing {
                    self.pause()
                    // Dopo una chiamata si riparte da capo frase anche se e' durata poco.
                    self.stopped?.when = .distantPast
                }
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

    /// Negli ultimi 12 secondi dice cosa viene dopo, ma solo se la voce ha finito.
    private func upNext(_ a: AVAudioPlayer) -> String? {
        let now = a.currentTime
        guard Live.barOn, a.duration > 40, a.duration - now < 12, a.duration - now > 0.5, repeatMode != .one, !sleepAtEnd else { return nil }
        if lyrics.isSynced, let last = lyrics.lines.last(where: { !$0.text.isEmpty })?.time, last + 4 > now { return nil }
        let after = waiting.first ?? (index + 1 < queue.count ? queue[index + 1] : repeatMode == .all ? queue.first : nil)
        guard let s = after else { return nil }
        let v = s.isReleased || s.versionName == "Senza numero" ? nil : s.versionName
        return "Dopo: " + [s.title, v, s.order.map { String($0 / 10000) }].compactMap { $0 }.joined(separator: " · ")
    }

    /// In auto (o sempre, se vuoi) la riga cantata e' scritta grande sopra la copertina.
    private var shownCover: MPMediaItemArtwork? {
        let mode = Live.coverMode, line = Live.shared.line
        guard mode > 0, soon == nil, !line.isEmpty else { return systemCover }
        guard mode == 2 || AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.portType == .carAudio }) else { return systemCover }
        return Player.cover(WordCover.draw(line, Live.shared.after, over: backdrop, hex: UserDefaults.standard.string(forKey: "colore") ?? "30D158"))
    }

    private func systemPlayer() {
        guard let s = current else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var i: [String: Any] = [
            MPMediaItemPropertyTitle: s.title,
            MPMediaItemPropertyArtist: soon ?? (Live.barOn && !Live.shared.line.isEmpty ? Live.shared.line : s.artist),
            MPMediaItemPropertyAlbumTitle: s.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: audio?.currentTime ?? 0,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
        ]
        if let a = shownCover { i[MPMediaItemPropertyArtwork] = a }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = i
    }
}
