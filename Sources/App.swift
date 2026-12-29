import SwiftUI
import UniformTypeIdentifiers

@main
struct SottotestoApp: App {
    @StateObject private var library = Library()
    @StateObject private var player = Player()
    @StateObject private var theme = Theme()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(player.clock)
                .environmentObject(theme)
                .preferredColorScheme(.dark)
                .tint(theme.color)
                .task { await library.refresh() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @State private var showPlayer = false
    @State private var tab = 0
    @State private var tried: Set<String> = []

    var body: some View {
        TabView(selection: $tab) {
            page { SongsView() }.tabItem { Label("Canzoni", systemImage: "music.note") }.tag(0)
            page { AlbumsView() }.tabItem { Label("Album", systemImage: "square.stack") }.tag(1)
            page { FavoritesView() }.tabItem { Label("Preferiti", systemImage: "heart") }.tag(2)
            page { ToolsView() }.tabItem { Label("Gestione", systemImage: "slider.horizontal.3") }.tag(3)
        }
        .sheet(isPresented: $showPlayer) { PlayerView().tint(theme.color) }
        .onChange(of: player.current?.id) { _ in Task { await autoLyrics() } }
        #if DEBUG
        .task { await preview() }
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
        case "player": showPlayer = true
        case "album": tab = 1
        case "gestione": tab = 3
        default: tab = 0
        }
    }
    #endif

    /// Se la canzone non ha testo lo cerca su LRCLIB una volta sola; se c'e' resta salvato, anche offline.
    private func autoLyrics() async {
        guard let s = player.current, let now = library.songs.first(where: { $0.id == s.id }), now.lyrics == 0, tried.insert(s.id).inserted else { return }
        guard let t = try? await OnlineLyrics.find(title: s.title, artist: s.artist, duration: s.duration) else { return }
        guard library.songs.first(where: { $0.id == s.id })?.lyrics == 0 else { return }
        try? library.setLyrics(t, for: s)
        if player.current?.id == s.id { player.reloadLyrics() }
    }

    private func page<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        NavigationStack { content() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if player.current != nil { MiniPlayer().onTapGesture { showPlayer = true } }
            }
    }
}

struct SongRow: View {
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let song: Song
    let list: [Song]
    @State private var confirm = false
    @State private var moving = false

    var body: some View {
        Button { player.play(song, in: list) } label: {
            HStack(spacing: 12) {
                SongThumb(song: song)
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.title).lineLimit(1)
                        .foregroundStyle(player.current?.id == song.id ? theme.color : Color.primary)
                    Text(song.artist + " · " + song.album).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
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
        .glassCard()
        .contextMenu {
            Button { moving = true } label: { Label("Sposta in un album", systemImage: "folder") }
            if let h = song.home {
                Button { library.move([AlbumMove(song: song, album: h)]) } label: { Label("Rimetti in " + h, systemImage: "arrow.uturn.backward") }
            }
        }
        .sheet(isPresented: $moving) { MoveSheet(song: song) }
        .swipeActions(edge: .leading) {
            Button { library.toggleFavorite(song) } label: {
                Label("Preferito", systemImage: library.favorites.contains(song.id) ? "heart.slash" : "heart")
            }.tint(.pink)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { confirm = true } label: { Label("Elimina", systemImage: "trash") }.tint(.red)
        }
        .confirmationDialog("Eliminare \(song.title) dal telefono?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Elimina", role: .destructive) { player.stopIfPlaying(song.id); library.delete(song) }
        }
    }
}

struct SongsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @State private var query = ""

    private var shown: [Song] {
        let q = TextTools.key(query)
        return q.isEmpty ? library.songs : library.songs.filter { TextTools.key($0.title + $0.artist + $0.album).contains(q) }
    }

    var body: some View {
        let list = shown
        List {
            if library.songs.isEmpty && !library.busy { EmptyLibrary() }
            ForEach(list) { SongRow(song: $0, list: list) }
        }
        .listStyle(.plain)
        .glassPage()
        .navigationTitle("Canzoni")
        .searchable(text: $query, prompt: "Titolo o album")
        .refreshable { await library.refresh() }
        .toolbar {
            Button { player.shuffleAll(list) } label: { Image(systemName: "shuffle") }
                .disabled(list.isEmpty).accessibilityLabel("Riproduci in ordine casuale")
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

struct FavoritesView: View {
    @EnvironmentObject var library: Library
    var body: some View {
        let list = library.songs.filter { library.favorites.contains($0.id) }
        List {
            if list.isEmpty { Text("Scorri una canzone verso destra per aggiungerla.").foregroundStyle(.secondary) }
            ForEach(list) { SongRow(song: $0, list: list) }
        }
        .listStyle(.plain).glassPage().navigationTitle("Preferiti")
    }
}

struct ToolsView: View {
    @EnvironmentObject var library: Library
    @State private var picking = false

    var body: some View {
        List {
            Group {
            Section("Raccolta") {
                row("Canzoni", library.songs.count)
                row("Con testo a tempo", library.songs.filter { $0.lyrics == 2 }.count)
                row("Con testo semplice", library.songs.filter { $0.lyrics == 1 }.count)
            }
            ColorSection()
            Section {
                NavigationLink("Senza testo (\(library.songs.filter { $0.lyrics == 0 }.count))") { MissingView() }
                NavigationLink { CopiesView() } label: {
                    HStack {
                        Text("Rimuovi copie identiche")
                        Spacer()
                        if library.probableCopies > 0 { Text("\(library.probableCopies)").foregroundStyle(.orange) }
                    }
                }
                NavigationLink("Versioni simili") { DuplicatesView() }
                NavigationLink("Riordina Altre") { ArrangeView() }
            }
            Section {
                Button("Importa cartella o canzoni") { picking = true }.disabled(library.busy)
                Button("Aggiorna la raccolta") { Task { await library.refresh() } }.disabled(library.busy)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if !library.importNote.isEmpty { Text(library.importNote).foregroundStyle(.orange) }
                    Text("Le canzoni gia' presenti vengono saltate: puoi reimportare tutto senza creare doppioni.")
                }
            }
            }
            .listRowBackground(Color.white.opacity(0.08))
        }
        .glassPage()
        .navigationTitle("Gestione")
        .overlay(alignment: .top) { StatusPill() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder, .audio], allowsMultipleSelection: true) { r in
            if case .success(let urls) = r { Task { await library.importItems(urls) } }
        }
    }

    private func row(_ t: String, _ n: Int) -> some View {
        HStack { Text(t); Spacer(); Text("\(n)").foregroundStyle(.secondary) }
    }
}

struct MissingView: View {
    @EnvironmentObject var library: Library
    @State private var running = false
    @State private var note = ""

    var body: some View {
        let list = library.songs.filter { $0.lyrics == 0 }
        List {
            Section {
                Button(running ? "Cerco..." : "Cerca online per tutte") { Task { await search(list) } }.disabled(running || list.isEmpty)
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
            } footer: { Text("Per le altre: avvia la canzone, apri il player e tocca Cerca su Genius.") }
            ForEach(list) { SongRow(song: $0, list: list) }
        }
        .glassPage()
        .navigationTitle("Senza testo")
    }

    private func search(_ list: [Song]) async {
        running = true
        defer { running = false }
        var found = 0
        var fails = 0
        for (i, s) in list.enumerated() {
            if Task.isCancelled { return }
            do {
                if let t = try await OnlineLyrics.find(title: s.title, artist: s.artist, duration: s.duration) {
                    try library.setLyrics(t, for: s)
                    found += 1
                }
                fails = 0
            } catch {
                fails += 1
                if fails >= 3 { note = "Connessione non riuscita. Trovati \(found) testi."; return }
            }
            note = "\(i + 1) di \(list.count), trovati \(found)"
            try? await Task.sleep(nanoseconds: 600_000_000)
        }
    }
}

struct DuplicatesView: View {
    @EnvironmentObject var library: Library
    var body: some View {
        let groups = library.duplicates()
        List {
            if groups.isEmpty { Text("Nessuna versione simile.").foregroundStyle(.secondary) }
            ForEach(groups) { g in
                Section(g.reason) { ForEach(g.songs) { SongRow(song: $0, list: g.songs) } }
            }
        }
        .glassPage()
        .navigationTitle("Versioni simili").navigationBarTitleDisplayMode(.inline)
    }
}
