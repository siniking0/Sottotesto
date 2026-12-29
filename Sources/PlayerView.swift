import SwiftUI

struct MiniPlayer: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: Clock
    var body: some View {
        HStack(spacing: 12) {
            if let s = player.current { SongThumb(song: s, side: 40) }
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
        .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 8)
        .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
        .padding(.horizontal, 10).padding(.bottom, 6)
    }

    private var line: String {
        if let i = player.lyrics.index(at: clock.time), !player.lyrics.lines[i].text.isEmpty { return player.lyrics.lines[i].text }
        return player.current?.artist ?? ""
    }
}

/// Copertina, comandi, riquadro del testo e crediti. Il testo intero si apre a parte.
struct PlayerView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var big = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                hero
                ControlsView().padding(16).glass(RoundedRectangle(cornerRadius: 28, style: .continuous))
                LyricsBox(editing: $editing, big: $big)
                if let s = player.current { CreditsView(song: library.songs.first { $0.id == s.id } ?? s) }
            }
            .padding(20)
        }
        .background { Backdrop().ignoresSafeArea() }
        .sheet(isPresented: $editing) { if let s = player.current { LyricsEditor(song: s) } }
        .fullScreenCover(isPresented: $big) { BigLyrics().tint(theme.color).preferredColorScheme(.dark) }
        .presentationDragIndicator(.visible)
        .onChange(of: player.current == nil) { gone in if gone { dismiss() } }
        #if DEBUG
        .task {
            guard ProcessInfo.processInfo.arguments.contains("testo") else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            big = true
        }
        #endif
    }

    private var place: String {
        guard let p = player.current else { return "" }
        let s = library.songs.first { $0.id == p.id } ?? p
        let kind = s.isExtra ? "Extra" : s.kind == "r" ? "Released" : s.kind == "?" ? "Da confermare" : "Unreleased"
        return [kind, s.isReleased || s.isExtra ? (s.disc ?? s.group) : (s.era ?? s.group), s.badge.flatMap { Badge.meaning[$0] } ?? "", s.made ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var hero: some View {
        VStack(spacing: 18) {
            Color.white.opacity(0.07).aspectRatio(1, contentMode: .fit).frame(maxWidth: 320)
                .overlay {
                    if let a = player.artwork { Image(uiImage: a).resizable().scaledToFill() } else {
                        Image(systemName: "music.note").font(.system(size: 80, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 24, y: 14)
                .accessibilityHidden(true)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(player.current?.title ?? "").font(.title2.bold()).lineLimit(2)
                    if let a = player.current?.artist, a != "Yeat" { Text(a).font(.subheadline) }
                    Text(place).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    if let e = player.error { Text(e).font(.caption).foregroundStyle(.orange) }
                }
                Spacer(minLength: 4)
                if let s = player.current {
                    Button { library.toggleFavorite(s) } label: {
                        Image(systemName: library.favorites.contains(s.id) ? "heart.fill" : "heart").font(.title2).frame(width: 44, height: 44)
                    }.accessibilityLabel("Preferito")
                }
            }
        }
        .padding(.top, 24)
    }
}

/// Comandi piccoli, mentre leggi il testo.
struct CompactControls: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: Clock
    @EnvironmentObject var theme: Theme

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(player.current?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(TextTools.time(clock.time) + " / " + TextTools.time(player.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                button("backward.fill", "Precedente") { player.previous() }
                button(player.playing ? "pause.fill" : "play.fill", player.playing ? "Pausa" : "Riproduci") { player.toggle() }
                button("forward.fill", "Successiva") { player.next() }
            }
            ProgressView(value: min(max(clock.time, 0), max(player.duration, 1)), total: max(player.duration, 1)).tint(theme.color).accessibilityHidden(true)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 14).padding(.bottom, 6)
    }

    private func button(_ icon: String, _ label: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: icon).font(.title3).frame(width: 44, height: 44) }.accessibilityLabel(label)
    }
}

struct CreditsView: View {
    let song: Song
    @State private var link: Link?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Crediti").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            row("Prodotta da", song.prod)
            row("Scritta da", song.writers?.joined(separator: ", "))
            if song.writers == nil, let w = song.outWriters { row("Autori della versione uscita", w.joined(separator: ", ")) }
            if let d = song.made { row(song.released == true ? "Uscita" : "Creata", d) }
            Button("Fonte: Yeat Tracker") { link = Link(url: URL(string: "https://docs.google.com/spreadsheets/d/1FUzAZyTCgFTVxQ--qbCAS2bUk4dsAw6ASxwjURPHbyI")!) }.font(.footnote)
            if song.writers != nil || song.outWriters != nil {
                Button("Autori: Wikipedia") { link = Link(url: URL(string: "https://en.wikipedia.org/wiki/Yeat_discography")!) }.font(.footnote)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .sheet(item: $link) { SafariPage(url: $0.url).ignoresSafeArea() }
    }

    private func row(_ t: String, _ v: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.caption).foregroundStyle(.secondary)
            Text(v ?? "Non indicato").foregroundStyle(v == nil ? Color.secondary : Color.primary).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Barra della posizione. Mentre trascini si ridisegna solo lei; l'audio si sposta una volta, quando lasci.
struct SeekBar: View {
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: Clock
    @State private var dragging: Double?
    @State private var from = 0.0

    var body: some View {
        let total = max(player.duration, 1)
        let now = min(max(dragging ?? clock.time, 0), total)
        VStack(spacing: 2) {
            GeometryReader { g in
                let w = max(g.size.width, 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(theme.color).frame(width: w * now / total)
                }
                .frame(height: dragging == nil ? 6 : 12)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if dragging == nil {
                                // Toccando la barra si va subito li'; poi si segue il dito.
                                from = v.startLocation.x / w * total
                            }
                            dragging = min(max(from + v.translation.width / w * total, 0), total)
                        }
                        .onEnded { _ in if let d = dragging { player.seek(d); dragging = nil } }
                )
                .animation(.easeOut(duration: 0.15), value: dragging == nil)
            }
            .frame(height: 34)
            HStack {
                Text(TextTools.time(now))
                Spacer()
                Text(TextTools.time(player.duration))
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Posizione")
        .accessibilityValue(TextTools.time(now))
        .accessibilityAdjustableAction { d in player.seek(now + (d == .increment ? 10 : -10)) }
    }
}

struct ControlsView: View {
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var player: Player

    var body: some View {
        VStack(spacing: 12) {
            SeekBar()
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

/// Le righe del testo. Si ridisegnano solo quando cambia la riga, non cinque volte al secondo.
struct LyricLines: View {
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var player: Player
    let big: Bool
    @State private var active: Int?
    @State private var waitUntil = Date.distantPast

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: big ? 20 : 12) {
                    ForEach(player.lyrics.lines) { l in
                        Text(l.text.isEmpty ? " " : l.text)
                            .font(big ? (player.lyrics.isSynced ? .largeTitle.bold() : .title2) : .title3.bold())
                            .foregroundStyle(color(l.id))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { if big, let t = l.time { waitUntil = .distantPast; player.seek(t) } }
                            .allowsHitTesting(big)
                            .id(l.id)
                    }
                }
                .padding(.vertical, big ? 160 : 8)
            }
            .scrollDisabled(!big)
            // Se scorri a mano, aspetta 4 secondi prima di tornare alla riga giusta.
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in waitUntil = Date().addingTimeInterval(4) }, including: big ? .all : .subviews)
            .onReceive(player.clock.$time) { t in
                let i = player.lyrics.index(at: t)
                if i != active { active = i }
            }
            .onChange(of: active) { i in go(i, proxy) }
            .onChange(of: player.lyrics) { _ in active = nil; if let f = player.lyrics.lines.first { proxy.scrollTo(f.id, anchor: .top) } }
            .task { active = player.lyrics.index(at: player.clock.time); if let active { proxy.scrollTo(active, anchor: .center) } }
        }
    }

    private func go(_ i: Int?, _ proxy: ScrollViewProxy) {
        guard let i, Date() > waitUntil else { return }
        withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(i, anchor: .center) }
    }

    private func color(_ id: Int) -> Color {
        guard player.lyrics.isSynced else { return .primary }
        return id == active ? theme.color : Color.white.opacity(0.45)
    }
}

/// Il testo nel player: un riquadro di altezza fissa che segue la voce. Toccandolo si ingrandisce.
struct LyricsBox: View {
    @EnvironmentObject var player: Player
    @Binding var editing: Bool
    @Binding var big: Bool
    @State private var genius = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Testo").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if !player.lyrics.isEmpty {
                    Button("Modifica") { editing = true }.font(.footnote).frame(minHeight: 44)
                    Button { big = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 44, height: 44) }.accessibilityLabel("Ingrandisci il testo")
                }
            }
            if player.lyrics.isEmpty {
                Text("Nessun testo per questa canzone").foregroundStyle(.secondary)
                Button { genius = true } label: { Label("Cerca il testo", systemImage: "magnifyingglass").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Button { editing = true } label: { Text("Scrivi o incolla").frame(maxWidth: .infinity) }.glassButton()
            } else {
                LyricLines(big: false).frame(height: 230)
                    .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12), .init(color: .black, location: 0.85), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                    .contentShape(Rectangle())
                    .onTapGesture { big = true }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .sheet(isPresented: $genius) { if let s = player.current { GeniusView(song: s) } }
    }
}

/// Testo a tutto schermo, con la copertina sfocata dietro.
struct BigLyrics: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        LyricLines(big: true).padding(.horizontal, 24)
            .safeAreaInset(edge: .top) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44) }.accessibilityLabel("Riduci il testo")
                }.padding(.horizontal, 16)
            }
            .safeAreaInset(edge: .bottom) { CompactControls() }
            .background { Backdrop().ignoresSafeArea() }
            .onChange(of: player.current == nil) { gone in if gone { dismiss() } }
    }
}

struct LyricsEditor: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    let song: Song
    @State private var text = ""
    @State private var note = ""
    @State private var searching = false
    @State private var genius = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button("Cerca online") { Task { await search() } }.disabled(searching)
                    Spacer()
                    Button("Apri i siti") { genius = true }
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
            .sheet(isPresented: $genius, onDismiss: { Task { text = await LyricsStore.load(id: song.id, url: song.url).raw } }) { GeniusView(song: song) }
        }
    }

    private func search() async {
        searching = true
        defer { searching = false }
        do {
            if let t = try await OnlineLyrics.find(title: song.title, artist: song.artist, duration: song.duration, other: song.names ?? []) { text = t; note = "Trovato. Controlla e salva." }
            else { note = "Non trovato: prova con i siti." }
        } catch { note = "Connessione non riuscita." }
    }

    private func save() {
        do { try library.setLyrics(text, for: song); HandMade.add(song.id); player.reloadLyrics(); dismiss() }
        catch { note = "Salvataggio non riuscito." }
    }
}
