import SwiftUI
import WidgetKit
import UniformTypeIdentifiers

@main
struct SottotestoApp: App {
    @StateObject private var library = Library()
    @StateObject private var player = Player.shared
    @StateObject private var theme = Theme()
    @StateObject private var news = NewsStore()
    @StateObject private var cloud = CloudFolder()
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-senzarete") { URLProtocol.registerClass(NoNetwork.self) }
        #endif
        // Un tasto dei widget puo' svegliare l'app senza aprire nessuna schermata: il lettore dev'essere gia' pronto.
        _ = Player.shared
    }

    var body: some Scene {
        WindowGroup {
            ZStack { RootView(); Splash() }
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(player.clock)
                .environmentObject(player.stats)
                .environmentObject(news)
                .environmentObject(cloud)
                .environmentObject(theme)
                .preferredColorScheme(.dark)
                .tint(theme.color)
                .task {
                    await library.refresh()
                    await cloud.sync(library)
                    await news.refresh()
                    await freshPeriods()
                    await library.updateFixes()
                    await library.updateCovers()
                    LyricsHunt.shared.auto(library)
                    TempoHunt.shared.auto(library)
                    await cloud.autoBackup()
                }
                .onChange(of: theme.hex) { _ in player.nowPlaying() }
                .onChange(of: phase) { p in
                    if p == .background { player.stats.save(now: true); player.savePoint() }
                    guard p == .active, !library.songs.isEmpty else { return }
                    Task {
                        await cloud.sync(library)
                        await news.refresh()
                        await freshPeriods()
                        await library.updateFixes()
                        await library.updateCovers()
                        LyricsHunt.shared.auto(library)
                        TempoHunt.shared.auto(library)
                        await cloud.autoBackup()
                    }
                }
        }
    }
}

#if DEBUG
/// Solo per le schermate di prova: ogni richiesta fallisce come in modalita' aereo.
final class NoNetwork: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { ["http", "https"].contains(request.url?.scheme?.lowercased() ?? "") }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}
#endif

extension SottotestoApp {
    /// L'elenco dei periodi si aggiorna da solo, al massimo ogni 6 ore.
    @MainActor private func freshPeriods() async {
        let last = UserDefaults.standard.double(forKey: "periodiLetti"), now = Date().timeIntervalSince1970
        guard now - last > 6 * 3600, !library.busy, (try? await library.updatePeriods()) != nil else { return }
        UserDefaults.standard.set(now, forKey: "periodiLetti")
    }
}

/// Apertura: la stessa immagine della schermata di avvio, che poi sfuma.
struct Splash: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var gone = false
    @State private var removed = false
    @State private var signed = false

    var body: some View {
        if !removed {
            ZStack {
                Color.black
                Image("Apertura").scaleEffect(gone && !still ? 1.08 : 1).accessibilityHidden(true)
                VStack { Spacer(); Signature().padding(.bottom, 64).opacity(signed ? 1 : 0) }
            }
            .ignoresSafeArea()
            .opacity(gone ? 0 : 1)
            .allowsHitTesting(false)
            .task {
                withAnimation(.easeOut(duration: 0.3)) { signed = true }
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("apertura") { return }
                #endif
                try? await Task.sleep(nanoseconds: 1_300_000_000)
                withAnimation(.easeInOut(duration: 0.45)) { gone = true }
                try? await Task.sleep(nanoseconds: 500_000_000)
                removed = true
            }
        }
    }
}

/// La firma: all'apertura e in fondo a Gestione.
struct Signature: View {
    var body: some View {
        (Text("Made by ").foregroundColor(.white.opacity(0.6)) + Text("Sinisa").bold().foregroundColor(.white)).font(.callout).kerning(0.5)
    }
}

struct RootView: View {
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @EnvironmentObject var cloud: CloudFolder
    @State private var showPlayer = false
    @State private var tab = 0
    @State private var tried: Set<String> = []
    @State private var extra = ""

    var body: some View {
        TabView(selection: $tab) {
            page { HomeView { tab = 4 } }.tabItem { Label("Home", systemImage: "house") }.tag(0)
            page { AlbumsView() }.tabItem { Label("Album", systemImage: "square.stack") }.tag(1)
            page { NewsView() }.tabItem { Label("News", systemImage: "newspaper") }.tag(4)
            page { FavoritesView() }.tabItem { Label("Preferiti", systemImage: "heart") }.tag(2)
            page { ToolsView() }.tabItem { Label("Gestione", systemImage: "slider.horizontal.3") }.tag(3)
        }
        .overlay { PopLayer() }
        .overlay(alignment: .top) { NoticePill() }
        .fullScreenCover(isPresented: $showPlayer) { PlayerView().tint(theme.color).preferredColorScheme(.dark) }
        .onAppear {
            TempoHunt.shared.player = player
            player.shift = { [weak library = library] id in library?.fixes.songs[Fixes.key(id)]?.shift ?? 0 }
            // L'ultima canzone torna nella barra, ferma, dal punto in cui eri.
            player.restore(library.songs, paused: true)
        }
        .onChange(of: library.fixes.v) { _ in player.reloadLyrics() }
        // Le ere da scegliere nel widget per l'auto.
        .task(id: library.busy ? -1 : library.periods.version * 100_000 + library.songs.count) {
            // Solo a raccolta ordinata: prima le ere non hanno ancora il loro posto.
            guard !library.busy, library.periods.version > 0 else { return }
            let l = library.albums.map { $0.name }.filter { $0 != "Altre" }
            guard !l.isEmpty else { return }
            Shared.save(eras: l.map { .init(name: $0, hex: EraPage.themes[$0.precomposedStringWithCanonicalMapping]?.hex ?? "30D158") })
            WidgetCenter.shared.reloadTimelines(ofKind: "ere")
        }
        // Misura la spinta delle canzoni gia' dall'apertura, con calma, cosi' le playlist sono pronte.
        .task(id: library.songs.count) { try? await Task.sleep(nanoseconds: 8_000_000_000); if !Task.isCancelled, !library.busy, !library.songs.isEmpty { Energy.shared.start(library.songs) } }
        // Le note del tracker, pronte anche senza rete.
        .task { try? await Task.sleep(nanoseconds: 15_000_000_000); if !Task.isCancelled { await TrackNotes.shared.open() } }
        // Le copertine che mancano, una alla volta.
        .task(id: library.songs.count) { try? await Task.sleep(nanoseconds: 12_000_000_000); if !Task.isCancelled, !library.songs.isEmpty { await SongCovers.shared.start(library) } }
        .onChange(of: player.current?.id) { _ in Task { await autoLyrics() } }
        // La ricerca ha trovato il testo di quella che stai ascoltando: compare subito.
        .onChange(of: library.songs.first { $0.id == player.current?.id }?.lyrics) { _ in player.reloadLyrics() }
        #if DEBUG
        .task { await preview() }
        .sheet(isPresented: Binding(get: { !extra.isEmpty }, set: { if !$0 { extra = "" } })) {
            NavigationStack { if extra == "anno" { JourneyYear(year: 2022, songs: library.songs.filter { ($0.order ?? 0) / 10000 == 2022 }, road: library.songs, day: SongDates.of(library.songs, library.periods).born) } else if extra == "disco" { DiscView(name: "2 Alivë") } else if extra == "sigle" { AlbumView(name: "Altre") } else if extra == "blocco" { LivePreview() } else if extra == "auto" { CarPreview() } else if extra == "ascolti" { StatsView() } else if extra == "testi" { MissingView() } else if extra == "fuori" { OutsideView(code: "SC") } else if extra == "scartati", let a = Scrapped.all.first(where: { $0.name.hasPrefix("Lyf") }) { ScrappedView(item: a) } else if extra == "cerca" { SongsView(query: "popin") } else if extra.hasPrefix("copia") { Text(extra).padding() } else if extra == "palestra", let p = Playlists.shared.list.first { PlaylistView(id: p.id) } else if extra == "versioni", let s = library.songs.first(where: { library.versionCount($0) > 1 }) { VersionsView(song: s) } else { KindView() } }
        }
        #endif
    }

    #if DEBUG
    /// Solo per le schermate di prova sul simulatore: non entra nella versione per l'iPhone.
    private func preview() async {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-anteprima"), i + 1 < args.count else { return }
        for _ in 0..<60 where library.songs.isEmpty || library.busy { try? await Task.sleep(nanoseconds: 500_000_000) }
        if let s = library.songs.first(where: { $0.lyrics == 2 }) { player.play(s, in: library.songs); player.seek(13) }
        switch args[i + 1] {
        case "player", "testo", "italiano", "coda": showPlayer = true
        case "provacoda": extra = "copia: " + (await player.selfTest(library.songs)) + "\n" + (await Energy.shared.selfTest())
        case "copertine": showPlayer = false; extra = "sigle"; for _ in 0..<60 where SongCovers.shared.log.isEmpty { try? await Task.sleep(nanoseconds: 1_000_000_000) }; extra = "copia: copertine " + SongCovers.shared.log
        case "provaalbum": showPlayer = true
        case "tempo": extra = "copia: " + (await TempoHunt.shared.selfTest(library))
        case "casuale": player.toggleShuffle(); extra = "disco"
        case "album", "trova": tab = 1; UserDefaults.standard.set(false, forKey: "sezioneAlbum")
        case "released": tab = 1; UserDefaults.standard.set(true, forKey: "sezioneAlbum"); UserDefaults.standard.set("medium", forKey: "misuraAlbum")
        case "piccoli": tab = 1; UserDefaults.standard.set("small", forKey: "misuraAlbum")
        case "news", "notizie": tab = 4; UserDefaults.standard.set(args[i + 1] == "news" ? 0 : 1, forKey: "sezioneNews")
        case "cartella":
            // Cartella di prova con una canzone nuova e una già presente.
            tab = 4
            UserDefaults.standard.set(0, forKey: "sezioneNews")
            cloud.link(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("UNR"))
            await cloud.sync(library)
        case "blocco": try? await Task.sleep(nanoseconds: 2_000_000_000); extra = "blocco"
        case "sigle": tab = 1; UserDefaults.standard.set(true, forKey: "sezioneAlbum"); extra = "sigle"
        case "disco", "ascolti", "conferma": player.stats.fill(library.songs); extra = args[i + 1]
        case "ere":
            await EraPhotos.shared.sample(["2093", "2 Alivë", "ADL", "LYFESTYLE"])
            if let s = library.songs.first(where: { $0.group == "2 Alivë" }) { library.toggleFavorite(s) }
        case "ep": tab = 0
        case "testi", "fuori": extra = args[i + 1]
        case "gestione": tab = 3
        case "anno": extra = "anno"
        case "viaggio": tab = 1; UserDefaults.standard.set(true, forKey: "sezioneViaggio")
        case "oggi": tab = 4; UserDefaults.standard.set(2, forKey: "sezioneNews")
        case "preferiti":
            tab = 2
            if let i = Playlists.shared.create("Macchina", Array(library.songs.prefix(3))) { Playlists.shared.toggle(library.songs[4], in: i) }
            if let s = library.songs.first { library.toggleFavorite(s) }
        case "scheda": tab = 4; UserDefaults.standard.set(0, forKey: "sezioneNews")
        case "palestra":
            Energy.shared.sample(library.songs)
            if let s = library.songs.last { Energy.shared.mark(.push, s) }
            Playlists.shared.list = []
            Playlists.shared.create("Palestra", Array(library.songs.prefix(2)))
            extra = "palestra"
        case "versioni": extra = "versioni"
        case "copia":
            // Prova vera: salva, cambia, ripristina e controlla che torni tutto.
            library.favorites = [library.songs[0].id]
            let id = Playlists.shared.create("Prova", Array(library.songs.prefix(2)))
            do {
                let p = try Backup.open(Backup.make())
                library.favorites = []; Playlists.shared.list = []
                try Backup.restore(p)
                Playlists.shared.reload(); Energy.shared.reloadMarks(); player.stats.reload(); await library.reloadAll()
                extra = "copia: preferiti \(library.favorites.count), playlist \(id.map { Playlists.shared.songs($0, library).count } ?? -1), canzoni \(library.songs.count), file \(p.files.count)"
            } catch { extra = "copia: errore \(error)" }
        case "cerca", "scartati": extra = args[i + 1]
        case "note": if let s = player.current { TrackNotes.shared.sample(s) }; showPlayer = true
        case "auto": try? await Task.sleep(nanoseconds: 2_000_000_000); extra = "auto"
        case "barra", "striscia":
            if args[i + 1] == "striscia", let s = library.songs.first(where: { $0.lyrics == 2 && library.versionCount($0) > 1 }) { player.play(s, in: library.songs); player.seek(13)
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                let was = player.clock.time
                if let o = library.versions(s).first(where: { $0.id != s.id }) { player.swap(to: o) }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                try? "prima \(was) dopo \(player.clock.time) canzone \(player.current?.id ?? "-") in coda \(player.following.count)".write(to: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("esito.txt"), atomically: true, encoding: .utf8)
            }
            showPlayer = true
        case "scorri", "scorriprova": tab = 0; if library.songs.count > 2 { player.play(library.songs[1], in: library.songs) }
        case "carta":
            tab = 1; UserDefaults.standard.set(true, forKey: "sezioneAlbum"); UserDefaults.standard.set("medium", forKey: "misuraAlbum")
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let l = library.released("2 Alivë")
            Pop.shared.item = .init(place: Place(kind: .disc, album: Album(name: "2 Alivë", songs: l), info: "Prova"), from: CGRect(x: 16, y: 300, width: 170, height: 170), enter: {})
        case "firma": tab = 3
        case "timer": player.sleep(minutes: 30); showPlayer = true
        case "cocoon": tab = 3; theme.use(era: "COCOON e nuove", base: "F1F1F3")
        case "colore": tab = 3; theme.use(era: "LYFESTYLE", base: "B9521A")
        default: tab = 0
        }
    }
    #endif

    /// Se la canzone non ha testo lo cerca su LRCLIB una volta sola; se c'è resta salvato, anche offline.
    private func autoLyrics() async {
        guard let s = player.current, let now = library.songs.first(where: { $0.id == s.id }), now.lyrics == 0, !HandMade.ids.contains(Fixes.key(s.id)), tried.insert(s.id).inserted else { return }
        guard let t = try? await OnlineLyrics.find(title: s.title, artist: s.artist, duration: s.duration, other: s.names ?? [], otherVersion: true) else { return }
        guard library.songs.first(where: { $0.id == s.id })?.lyrics == 0 else { return }
        try? library.setLyrics(t, for: s)
        if player.current?.id == s.id { player.reloadLyrics() }
    }

    private func page<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        NavigationStack { content() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if player.current != nil { MiniPlayer().contextMenu { if let s = player.current { MarkMenu(song: s) } }.onTapGesture { showPlayer = true } }
            }
    }
}

/// Sigla delle canzoni uscite ma non in streaming ufficiale: stanno tra le Unreleased.
struct Badge: View {
    let code: String
    static let meaning = ["SC": "Solo su SoundCloud", "YT": "Solo su YouTube", "CD": "Solo su CD o vinile", "DG": "Solo in vendita digitale", "OFF": "Uscita, non più in streaming", "PERSA": "Uscita e poi sparita", "NV": "Non trovata nel catalogo ufficiale"]

    var body: some View {
        Text(code).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Color.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .fixedSize()
            .accessibilityLabel(Badge.meaning[code] ?? code)
    }
}

struct SongRow: View {
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let song: Song
    let list: [Song]
    /// Dentro il Viaggio: si va in ordine di data e si ricorda il punto.
    var journey = false
    /// Nella pagina del suo disco: album e data si leggono gia' in alto.
    var inDisc = false
    /// La data serve ancora dove le canzoni non sono uscite tutte insieme.
    var dated = false
    @State private var moving = false
    @State private var adding = false
    @State private var choosing = false

    private var detail: String {
        var p: [String] = song.artist == "Yeat" ? [] : [song.artist]
        if inDisc { return (p + (dated ? [song.made ?? ""] : [])).filter { !$0.isEmpty }.joined(separator: " · ") }
        p.append(song.era ?? (song.group == "Altre" ? "Altre" : song.album))
        if let d = song.made { p.append((song.released == true ? "uscita " : "") + d) }
        return p.joined(separator: " · ")
    }

    var body: some View {
        let versions = library.versionCount(song)
        HStack(spacing: 8) {
        Button { if journey { player.playInOrder(song, in: list, journey: true) } else { player.play(song, in: list) } } label: {
            HStack(spacing: 12) {
                SongThumb(song: song)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(song.title).lineLimit(1)
                            .foregroundStyle(player.current?.id == song.id ? theme.color : Color.primary)
                        if let b = song.badge { Badge(code: b) }
                    }
                    if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 4)
                if song.kind == "?" { Image(systemName: "questionmark.circle").font(.caption).foregroundStyle(.orange).accessibilityLabel("Released o Unreleased, da confermare") }
                if song.lyrics > 0 {
                    Image(systemName: song.lyrics == 2 ? "quote.bubble.fill" : "quote.bubble")
                        .font(.caption).foregroundStyle(.secondary)
                        .accessibilityLabel(song.lyrics == 2 ? "Testo a tempo" : "Testo semplice")
                }
                Text(TextTools.time(song.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        if versions > 1 { Button { choosing = true } label: { VersionsChip(count: versions) }.buttonStyle(.plain) }
        }
        .glassCard()
        .contextMenu {
            Button { player.enqueue(song) } label: { Label("Metti in coda", systemImage: "text.append") }
            MarkMenu(song: song)
            Button { adding = true } label: { Label("Aggiungi a una playlist", systemImage: "text.badge.plus") }
            if song.disc != nil, song.kind != "r" { Button { library.setKind([song], "r") } label: { Label("È la versione Released", systemImage: "checkmark.seal") } }
            if let d = song.disc, song.kind != "x", library.periods.isPaid(song.title, on: d) {
                Button { library.setKind([song], "x") } label: { Label("È la versione CD o digitale", systemImage: "opticaldisc") }
            }
            if song.disc != nil, song.kind != "u" { Button { library.setKind([song], "u") } label: { Label("È una versione Unreleased", systemImage: "lock") } }
            Button { moving = true } label: { Label("Sposta in un album", systemImage: "folder") }
            if let h = song.home {
                Button { library.move([AlbumMove(song: song, album: h)]) } label: { Label("Rimetti in " + h, systemImage: "arrow.uturn.backward") }
            }
        }
        .sheet(isPresented: $moving) { MoveSheet(song: song) }
        .sheet(isPresented: $adding) { AddToPlaylist(song: song) }
        .sheet(isPresented: $choosing) { VersionsView(song: song) }
        .swipeActions(edge: .leading) {
            Button { library.toggleFavorite(song) } label: {
                Label("Preferito", systemImage: library.favorites.contains(song.id) ? "heart.slash" : "heart")
            }.tint(.pink)
            Button { player.enqueue(song) } label: { Label("In coda", systemImage: "text.append") }.tint(.indigo)
        }
    }
}

struct SongsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @State private var query: String
    @State private var index: [SearchRow] = []
    init(query: String = "") { _query = State(initialValue: query) }

    private var shown: [Song] {
        guard !TextTools.key(query).isEmpty else { return library.headSongs }
        let by = Dictionary(library.songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return Finder.find(query, index).compactMap { by[$0] }
    }

    var body: some View {
        let list = shown
        List {
            if library.songs.isEmpty && !library.busy { EmptyLibrary() }
            if list.isEmpty, !index.isEmpty, !TextTools.key(query).isEmpty { Text("Nessuna canzone per \"\(query)\".").foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden) }
            ForEach(list) { SongRow(song: $0, list: list) }
        }
        .listStyle(.plain)
        .glassPage()
        .navigationTitle("Canzoni")
        .searchable(text: $query, prompt: "Titolo, produttore o anno")
        .task(id: "\(library.songs.count)|\(library.periods.version)|\(library.busy)") {
            let all = library.songs
            index = await Task.detached(priority: .userInitiated) { Finder.rows(all) }.value
        }
        .refreshable { await library.refresh() }
        .toolbar {
            ShuffleToggle(small: true)
        }
        .overlay(alignment: .top) { StatusPill() }
    }
}

struct EmptyLibrary: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nessuna canzone").font(.headline)
            Text("Apri Gestione e tocca Importa cartella, oppure copia la musica in File > iPhone > UNR #rr.")
                .foregroundStyle(.secondary)
        }.padding(.vertical)
    }
}

struct StatusPill: View {
    @EnvironmentObject var library: Library
    var body: some View {
        if library.busy {
            HStack(spacing: 8) { ProgressView(); Text(library.status).font(.footnote) }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glass(Capsule()).padding(.top, 6)
        }
    }
}

struct ToolsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var cloud: CloudFolder
    @AppStorage("raggruppaVersioni") private var grouping = true
    @State private var picking = false

    var body: some View {
        ScrollViewReader { down in
        List {
            Group {
            Section("Raccolta") {
                row("Canzoni", library.songs.count)
                row("Con testo a tempo", library.songs.filter { $0.lyrics == 2 }.count)
                row("Con testo semplice", library.songs.filter { $0.lyrics == 1 }.count)
                HStack { Text("Versione dell'app"); Spacer(); Text("V" + version).foregroundStyle(.secondary) }
            }
            ColorSection()
            LiveSection()
            Section {
                NavigationLink("Testi: ne mancano \(library.songs.filter { $0.lyrics == 0 }.count)") { MissingView() }
                NavigationLink("Pulisci doppioni") { CopiesView() }
                NavigationLink("Periodi e date") { PeriodsView() }
                NavigationLink("Released o Unreleased (\(library.songs.filter { $0.kind == "?" }.count))") { KindView() }
                NavigationLink("Ascolti") { StatsView() }
                NavigationLink("Elimina canzoni") { DeleteView() }
                Toggle("Raggruppa le versioni", isOn: $grouping).onChange(of: grouping) { _ in library.objectWillChange.send() }
            }
            BackupSection()
            FixesSection()
            Section {
                ForEach(["SC", "YT", "CD", "DG", "OFF", "PERSA", "NV"], id: \.self) { c in
                    NavigationLink { OutsideView(code: c) } label: {
                        HStack { Badge(code: c); Text(Badge.meaning[c] ?? ""); Spacer(); Text("\(library.songs.filter { $0.badge == c }.count)").foregroundStyle(.secondary) }
                    }
                }
            } header: { Text("Uscite, ma non in streaming ufficiale") } footer: { Text("Il numero è di quelle che hai. Tocca per vedere quali mancano.") }
            Section {
                CloudCard()
                if cloud.linked { Button("Scollega la cartella", role: .destructive) { cloud.unlink() } }
            } footer: {
                Text("Crea una cartella su iCloud Drive e mettici le canzoni nuove dal PC: a ogni apertura l'app copia quelle che mancano. Dopo la copia puoi toglierle dalla cartella.")
            }
            Section {
                Button("Importa cartella o canzoni") { picking = true }.disabled(library.busy)
                Button("Aggiorna la raccolta") { Task { await library.refresh() } }.disabled(library.busy)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if !library.importNote.isEmpty { Text(library.importNote).foregroundStyle(.orange) }
                    Text("Le canzoni già presenti vengono saltate: puoi reimportare tutto senza creare doppioni.")
                }
            }
            }
            .listRowBackground(Color.white.opacity(0.08))
            Section { Signature().frame(maxWidth: .infinity).padding(.vertical, 6) }.listRowBackground(Color.clear).id("firma")
        }
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("firma") { try? await Task.sleep(nanoseconds: 4_000_000_000); down.scrollTo("firma", anchor: .bottom) } }
        #endif
        .glassPage()
        .navigationTitle("Gestione")
        .overlay(alignment: .top) { StatusPill() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder, .audio], allowsMultipleSelection: true) { r in
            if case .success(let urls) = r { Task { await library.importItems(urls) } }
        }
        }
    }

    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "").replacingOccurrences(of: ".0", with: "") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") + ")"
    }

    private func row(_ t: String, _ n: Int) -> some View {
        HStack { Text(t); Spacer(); Text("\(n)").foregroundStyle(.secondary) }
    }
}

struct MissingView: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var tempo = TempoHunt.shared
    @State private var kind = 0

    var body: some View {
        let none = library.songs.filter { $0.lyrics == 0 }, plain = library.songs.filter { $0.lyrics == 1 }
        let wrong = tempo.failed(library)
        let list = kind == 0 ? none : kind == 1 ? plain : wrong
        List {
            Section {
                LyricsHuntCard()
            } footer: { Text("Cerca su LRCLIB i testi che mancano e quelli a tempo per chi ha solo il testo semplice. Puoi cambiare pagina e ascoltare musica: continua finché l'app resta aperta. Quelli scritti o salvati da te non cambiano.") }
            .listRowBackground(Color.white.opacity(0.08))
            Section {
                TempoCard()
            } header: { Text("Testi a tempo") } footer: { Text("Il telefono ascolta la canzone e aggancia ogni riga alla voce. Non invia niente. Le parole restano le stesse. Tieni l'app aperta: se esci, o se il telefono si scalda, si mette in pausa e poi riprende. Quelle con la voce coperta dalla base restano a parte, perché ci vuole di più: meglio poche alla volta.") }
            .listRowBackground(Color.white.opacity(0.08))
            Section {
                Picker("Elenco", selection: $kind) { Text("Senza testo \(none.count)").tag(0); Text("Non a tempo \(plain.count)").tag(1); Text("Da rivedere \(wrong.count)").tag(2) }.pickerStyle(.segmented)
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                ForEach(list) { SongRow(song: $0, list: list) }
            } footer: { Text(kind == 2 ? "Il testo salvato non corrisponde a quello che si sente: è di un'altra versione, o la voce è troppo coperta. Cambia il testo dal lettore e riprova." : "Per una sola canzone: aprila nel lettore e tocca Cerca il testo.") }
        }
        .glassPage()
        .navigationTitle("Testi")
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("testi") { await LyricsHunt.shared.check([("Talk", 173), ("Monëy so big", 160), ("Still countin", 170), ("Out thë way", 150), ("If We Being Rëal", 172), ("LOOSE LEAF", 170), ("Back Home", 194), ("Zzqx inesistente", 100)]) } }
        #endif
    }
}

/// L'unico posto da cui si elimina una canzone: si cerca, si tocca e si conferma.
struct DeleteView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @State private var query = ""
    @State private var chosen: Song?

    var body: some View {
        let q = TextTools.key(query)
        let list = q.isEmpty ? [] : library.songs.filter { TextTools.key($0.title + $0.group).contains(q) }
        List {
            if q.isEmpty { Text("Cerca la canzone da eliminare.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
            ForEach(list) { s in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.title).lineLimit(1)
                        Text(s.group + " · " + TextTools.time(s.duration)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Button { chosen = s } label: { Image(systemName: "trash").frame(width: 44, height: 44) }
                        .buttonStyle(.borderless).tint(.red).accessibilityLabel("Elimina " + s.title)
                }.glassCard()
            }
        }
        .listStyle(.plain).glassPage()
        .navigationTitle("Elimina canzoni").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Titolo o album")
        .alert("Eliminare \(chosen?.title ?? "") dal telefono?", isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }), presenting: chosen) { s in
            Button("Elimina", role: .destructive) { player.stopIfPlaying(s.id); library.delete(s) }
            Button("Annulla", role: .cancel) {}
        } message: { _ in Text("Il file viene tolto dal telefono. Sul PC resta.") }
    }
}
