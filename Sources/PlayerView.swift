import SwiftUI

struct MiniPlayer: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: Clock
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.current?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 40, height: 40) }
                .accessibilityLabel(player.playing ? "Pausa" : "Riproduci")
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.title3).frame(width: 40, height: 40) }
                .accessibilityLabel("Successiva")
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.regularMaterial)
        .contentShape(Rectangle())
    }

    private var line: String {
        if let i = player.lyrics.index(at: clock.time), !player.lyrics.lines[i].text.isEmpty { return player.lyrics.lines[i].text }
        return player.current?.artist ?? ""
    }
}

struct PlayerView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false

    var body: some View {
        VStack(spacing: 16) {
            header
            LyricsView(editing: $editing).frame(maxHeight: .infinity)
            ControlsView()
        }
        .padding(20)
        .background { background }
        .sheet(isPresented: $editing) { if let s = player.current { LyricsEditor(song: s) } }
        .presentationDragIndicator(.visible)
        .onChange(of: player.current == nil) { gone in if gone { dismiss() } }
    }

    private var background: some View {
        ZStack {
            Color.black
            if let a = player.artwork { Image(uiImage: a).resizable().scaledToFill().blur(radius: 60).opacity(0.35) }
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 14) {
            if let a = player.artwork {
                Image(uiImage: a).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(player.current?.title ?? "").font(.title3.bold()).lineLimit(2)
                Text((player.current?.artist ?? "") + " · " + (player.current?.album ?? "")).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                if let e = player.error { Text(e).font(.caption).foregroundStyle(.orange) }
            }
            Spacer()
            if let s = player.current {
                Button { library.toggleFavorite(s) } label: {
                    Image(systemName: library.favorites.contains(s.id) ? "heart.fill" : "heart").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("Preferito")
            }
        }
        .padding(.top, 12)
    }
}

struct ControlsView: View {
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: Clock
    @State private var dragging: Double?

    var body: some View {
        VStack(spacing: 12) {
            Slider(value: Binding(get: { dragging ?? clock.time }, set: { dragging = $0 }), in: 0...max(player.duration, 1)) { active in
                if !active, let d = dragging { player.seek(d); dragging = nil }
            }.accessibilityLabel("Posizione")
            HStack {
                Text(TextTools.time(dragging ?? clock.time))
                Spacer()
                Text(TextTools.time(player.duration))
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            HStack {
                icon("shuffle", "Casuale", on: player.shuffle) { player.toggleShuffle() }
                Spacer()
                icon("backward.fill", "Precedente") { player.previous() }
                Spacer()
                Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 64)) }
                    .accessibilityLabel(player.playing ? "Pausa" : "Riproduci")
                Spacer()
                icon("forward.fill", "Successiva") { player.next() }
                Spacer()
                icon(player.repeatMode == .one ? "repeat.1" : "repeat", "Ripeti", on: player.repeatMode != .off) { player.cycleRepeat() }
            }
        }
    }

    private func icon(_ n: String, _ label: String, on: Bool = true, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: n).font(.title2).frame(width: 44, height: 44) }
            .foregroundStyle(on ? theme.color : Color.secondary).accessibilityLabel(label)
    }
}

struct LyricsView: View {
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: Clock
    @Binding var editing: Bool
    @State private var manualUntil = Date.distantPast

    var body: some View {
        if player.lyrics.isEmpty {
            VStack(spacing: 14) {
                Text("Nessun testo per questa canzone").foregroundStyle(.secondary)
                Button("Aggiungi testo") { editing = true }.buttonStyle(.borderedProminent)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                let active = player.lyrics.index(at: clock.time)
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(player.lyrics.lines) { l in
                            Text(l.text.isEmpty ? " " : l.text)
                                .font(player.lyrics.isSynced ? .title2.bold() : .title3)
                                .foregroundStyle(color(l.id, active))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture { if let t = l.time { manualUntil = .distantPast; player.seek(t) } }
                                .id(l.id)
                        }
                        Button("Modifica testo") { editing = true }.font(.footnote).padding(.top, 20)
                    }
                    .padding(.vertical, 40)
                }
                // Se scorri a mano, il testo aspetta 4 secondi prima di tornare alla riga giusta.
                .simultaneousGesture(DragGesture().onChanged { _ in manualUntil = Date().addingTimeInterval(4) })
                .onChange(of: active) { i in
                    guard let i, Date() > manualUntil else { return }
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(i, anchor: .center) }
                }
                .onAppear { if let a = active { proxy.scrollTo(a, anchor: .center) } }
            }
            .id(player.current?.id)
        }
    }

    private func color(_ id: Int, _ active: Int?) -> Color {
        guard player.lyrics.isSynced else { return .primary }
        return id == active ? theme.color : Color.white.opacity(0.45)
    }
}

struct LyricsEditor: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let song: Song
    @State private var text = ""
    @State private var note = ""
    @State private var searching = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button("Cerca online") { Task { await search() } }.disabled(searching)
                    Spacer()
                    Button("Apri Genius") { genius() }
                    Spacer()
                    PasteButton(payloadType: String.self) { s in
                        let joined = s.joined(separator: "\n")
                        Task { @MainActor in text = joined }
                    }
                }.buttonStyle(.bordered)
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
                TextEditor(text: $text).autocorrectionDisabled().scrollContentBackground(.hidden)
                    .padding(8).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
            .padding()
            .navigationTitle(song.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salva") { save() } }
            }
            .task { text = await LyricsStore.load(id: song.id, url: song.url).raw }
        }
    }

    private func search() async {
        searching = true
        defer { searching = false }
        do {
            if let t = try await OnlineLyrics.find(title: song.title, artist: song.artist, duration: song.duration) { text = t; note = "Trovato. Controlla e salva." }
            else { note = "Non trovato: prova con Genius." }
        } catch { note = "Connessione non riuscita." }
    }

    private func genius() {
        var c = URLComponents(string: "https://genius.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: song.artist + " " + TextTools.cleanTitle(song.title))]
        if let u = c.url { openURL(u) }
    }

    private func save() {
        do { try library.setLyrics(text, for: song); player.reloadLyrics(); dismiss() }
        catch { note = "Salvataggio non riuscito." }
    }
}
