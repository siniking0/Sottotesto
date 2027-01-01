import SwiftUI

/// La barra in basso. Col dito: verso sinistra la canzone dopo, verso destra quella prima.
struct MiniPlayer: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var clock: Clock
    @State private var x: CGFloat = 0
    @State private var width: CGFloat = 1
    /// Da che parte sta arrivando l'altra canzone: resta finche' la barra non e' tornata ferma.
    @State private var side: CGFloat = 0
    /// La canzone sta gia' cambiando: un altro dito non conta.
    @State private var leaving = false
    @GestureState private var held = false

    var body: some View {
        HStack(spacing: 12) {
            strip
            Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title3).frame(width: 44, height: 44) }
                .accessibilityLabel(player.playing ? "Pausa" : "Riproduci")
        }
        .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 6)
        .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
        .highPriorityGesture(swipe)
        // Se il sistema interrompe il dito, la barra torna a posto da sola.
        .onChange(of: held) { h in if !h, !leaving, x != 0 { back() } }
        .padding(.horizontal, 10).padding(.bottom, 6)
        #if DEBUG
        .task { await sample() }
        #endif
    }

    private struct Panel: Identifiable { let id: String; let song: Song; let slot: CGFloat }

    /// La canzone di adesso e, mentre scorri, quella che sta arrivando.
    private var panels: [Panel] {
        guard let c = player.current else { return [] }
        var l = [Panel(id: c.id, song: c, slot: 0)]
        if side != 0, let s = side > 0 ? player.after : player.before { l.append(Panel(id: s.id == c.id ? s.id + "|2" : s.id, song: s, slot: side)) }
        return l
    }

    private var strip: some View {
        Color.clear.frame(height: 44).frame(maxWidth: .infinity)
            .overlay {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        ForEach(panels) { p in
                            label(p).frame(width: g.size.width, height: 44, alignment: .leading)
                                .offset(x: x + p.slot * (g.size.width + 16))
                                .transition(.identity)
                        }
                    }
                    .onAppear { width = g.size.width }
                    .onChange(of: g.size.width) { width = $0 }
                }
            }
            .clipped()
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Successiva") { player.next() }
            .accessibilityAction(named: "Precedente") { player.previous(skip: true) }
    }

    private func label(_ p: Panel) -> some View {
        HStack(spacing: 12) {
            SongThumb(song: p.song, side: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(p.slot == 0 ? line : p.song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($held) { _, h, _ in h = true }
            .onChanged { v in
                guard !leaving, x != 0 || abs(v.translation.width) > abs(v.translation.height) else { return }
                let d = v.translation.width
                // Prima della prima canzone non c'e' niente: la barra fa resistenza.
                x = d > 0 && player.before == nil ? d / 5 : d
                side = d < 0 ? 1 : -1
            }
            .onEnded { v in
                guard !leaving, x != 0 else { return }
                let d = v.translation.width, far = v.predictedEndTranslation.width
                // Tornare indietro col dito annulla, anche dopo aver superato il punto.
                let go = d * far > 0 && (abs(d) > width * 0.35 || abs(far) > width * 0.7)
                if go, d < 0 || player.before != nil { change(next: d < 0) } else { back() }
            }
    }

    private func back() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { x = 0 }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            if x == 0, !leaving { side = 0 }
        }
    }

    private func change(next: Bool) {
        let was = player.current?.id
        leaving = true
        side = next ? 1 : -1
        withAnimation(.easeOut(duration: 0.18)) { x = (next ? -1 : 1) * (width + 16) }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 190_000_000)
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) {
                // Se intanto la canzone e' finita da sola, non se ne salta un'altra.
                if player.current?.id == was { if next { player.next() } else { player.previous(skip: true) } }
                x = 0
                side = 0
                leaving = false
            }
        }
    }

    #if DEBUG
    /// Solo simulatore: la barra a meta' strada, oppure avanti e indietro con il controllo dell'esito.
    private func sample() async {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("scorri") || args.contains("scorriprova") else { return }
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        guard args.contains("scorriprova") else { side = 1; x = -width * 0.5; return }
        let a = player.current?.id, n = player.after?.id
        x = -40; change(next: true)
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        let b = player.current?.id, t = clock.time, p = player.before?.id
        x = 40; change(next: false)
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        try? "avanti \(b == n && b != a) indietro \(player.current?.id == a && p == a) dopo \(Int(t)) secondi, barra ferma \(x == 0 && !leaving)".write(to: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("esito.txt"), atomically: true, encoding: .utf8)
    }
    #endif

    private var line: String {
        if let i = player.lyrics.index(at: clock.time), !player.lyrics.lines[i].text.isEmpty { return player.lyrics.lines[i].text }
        return player.current?.artist ?? ""
    }
}

/// A tutto schermo: copertina, titolo e comandi in basso. Sotto, scorrendo, testo e crediti.
/// Si chiude trascinando giu' dall'alto.
struct PlayerView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var album = false
    @State private var adding = false
    @State private var choosing = false
    @State private var queueing = false
    @State private var big = false
    @State private var pull: CGFloat = 0
    @State private var atTop = true
    @State private var below = false

    var body: some View {
        GeometryReader { g in
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        first(g.size)
                            .background { GeometryReader { x in Color.clear.preference(key: PlayerScroll.self, value: x.frame(in: .named("lettore")).minY) } }
                        LyricsBox(editing: $editing, big: $big).padding(.horizontal, 16).id("testo")
                        if let p = player.current {
                            let s = library.songs.first { $0.id == p.id } ?? p
                            CreditsView(song: s).padding(.horizontal, 16)
                            NotesView(song: s).padding(.horizontal, 16).id("note")
                        }
                    }
                    .padding(.bottom, 24)
                }
                .coordinateSpace(name: "lettore")
                // Scorrendo, il contenuto sfuma prima dell'orologio.
                .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16); Color.black }.ignoresSafeArea(edges: .bottom) }
                .scrollDisabled(pull > 0)
                .onPreferenceChange(PlayerScroll.self) { y in
                    let t = y > -4, b = y < -g.size.height * 0.45
                    if t != atTop { atTop = t }
                    if b != below { withAnimation(.easeOut(duration: 0.2)) { below = b } }
                }
                #if DEBUG
                .task {
                    let args = ProcessInfo.processInfo.arguments
                    guard args.contains("testo") || args.contains("italiano") || args.contains("note") else { return }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if args.contains("note") { proxy.scrollTo("note", anchor: .bottom); return }
                    if args.contains("italiano") {
                        Italian.shared.sample(player.lyrics)
                        UserDefaults.standard.set(true, forKey: "testoItaliano")
                        proxy.scrollTo("testo", anchor: UnitPoint(x: 0.5, y: 0.25))
                    } else { UserDefaults.standard.set(false, forKey: "testoItaliano"); big = true }
                }
                #endif
            }
            .safeAreaInset(edge: .top, spacing: 0) { grab }
            .overlay(alignment: .top) { if below { head.padding(.top, 30).transition(.opacity) } }
        }
        .background { Backdrop().clipShape(RoundedRectangle(cornerRadius: pull > 0 ? 40 : 0, style: .continuous)).ignoresSafeArea() }
        .offset(y: pull)
        .clearCover()
        .sheet(isPresented: $editing) { if let s = player.current { LyricsEditor(song: s) } }
        .sheet(isPresented: $queueing) { QueueView().tint(theme.color).preferredColorScheme(.dark) }
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("coda") { player.toggleShuffle(); player.toggleShuffle(); for s in library.songs.suffix(3) { player.enqueue(s) }; try? await Task.sleep(nanoseconds: 1_500_000_000); queueing = true } }
        #endif
        .sheet(isPresented: $adding) { if let s = player.current { AddToPlaylist(song: s) } }
        .sheet(isPresented: $choosing) { if let s = player.current { VersionsView(song: s, keepQueue: true) } }
        .fullScreenCover(isPresented: $big) { BigLyrics().tint(theme.color).preferredColorScheme(.dark) }
        .onChange(of: player.current == nil) { gone in if gone { dismiss() } }
    }

    /// La prima schermata: finisce dove comincia il riquadro del testo, cosi' i comandi restano in basso senza vuoti.
    private func first(_ size: CGSize) -> some View {
        let h = max(480, size.height - 74)
        let side = min(size.width - 48, h * 0.52)
        return VStack(spacing: 0) {
            Spacer(minLength: 8)
            cover(side).simultaneousGesture(closing(always: false))
            Spacer(minLength: 16)
            titles.padding(.bottom, 8)
            VersionStrip().padding(.bottom, 8)
            ControlsView()
        }
        .padding(.horizontal, 24)
        .frame(height: h)
    }

    private var grab: some View {
        Capsule().fill(.white.opacity(0.5)).frame(width: 40, height: 5)
            .frame(maxWidth: .infinity).frame(height: 30)
            .contentShape(Rectangle())
            .gesture(closing(always: true))
            .onTapGesture { dismiss() }
            .accessibilityLabel("Chiudi il lettore").accessibilityAddTraits(.isButton)
            .accessibilityAction { dismiss() }
            .overlay(alignment: .topTrailing) {
                Button { queueing = true } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "list.bullet").font(.title3)
                        if !player.waiting.isEmpty { Text("\(player.waiting.count)").font(.subheadline.weight(.semibold).monospacedDigit()) }
                    }
                    .foregroundStyle(.white).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .padding(.trailing, 16)
                .accessibilityLabel(player.waiting.isEmpty ? "Coda" : "Coda, \(player.waiting.count) canzoni")
            }
            .overlay(alignment: .topLeading) { SleepButton().padding(.leading, 16) }
    }

    private func closing(always: Bool) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { v in
                guard always || pull > 0 || (atTop && v.translation.height > abs(v.translation.width)) else { return }
                pull = max(0, v.translation.height)
            }
            .onEnded { v in
                guard pull > 0 else { return }
                if pull > 130 || v.predictedEndTranslation.height > 420 { dismiss() } else { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { pull = 0 } }
            }
    }

    /// Mentre leggi il testo i comandi restano a portata.
    private var head: some View {
        HStack(spacing: 10) {
            if let s = player.current { SongThumb(song: s, side: 44) }
            Text(player.current?.title ?? "").font(.headline).lineLimit(1)
            Spacer(minLength: 4)
            Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title2).frame(width: 44, height: 44) }
                .accessibilityLabel(player.playing ? "Pausa" : "Riproduci")
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.title2).frame(width: 44, height: 44) }
                .accessibilityLabel("Successiva")
        }
        .foregroundStyle(.white)
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 6)
        .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var place: String {
        guard let p = player.current else { return "" }
        let s = library.songs.first { $0.id == p.id } ?? p
        let kind = s.isExtra ? "Extra" : s.kind == "r" ? "Released" : s.kind == "?" ? "Da confermare" : "Unreleased"
        return [kind, s.isReleased || s.isExtra ? (s.disc ?? s.group) : (s.era ?? s.group), s.badge.flatMap { Badge.meaning[$0] } ?? "", s.made ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func cover(_ side: CGFloat) -> some View {
        Color.white.opacity(0.07).frame(width: side, height: side)
            .overlay {
                if let a = player.artwork { Image(uiImage: a).resizable().scaledToFill() } else {
                    Image(systemName: "music.note").font(.system(size: 80, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 24, y: 14)
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }

    private var titles: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(player.current?.title ?? "").font(.title2.bold()).lineLimit(2)
                if let a = player.current?.artist, a != "Yeat" { Text(a).font(.subheadline) }
                Button { album = true } label: {
                    (Text(place + "  ") + Text(Image(systemName: "chevron.right")).font(.caption.weight(.semibold))).font(.subheadline).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                        .frame(minHeight: 32, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHint("Apre l'album")
                #if DEBUG
                .task { if ProcessInfo.processInfo.arguments.contains("provaalbum") { try? await Task.sleep(nanoseconds: 3_000_000_000); album = true } }
                #endif
                .sheet(isPresented: $album) { if let p = player.current { SongAlbum(song: library.songs.first { $0.id == p.id } ?? p) } }
                if let e = player.error { Text(e).font(.caption).foregroundStyle(.orange) }
            }
            Spacer(minLength: 4)
            if let s = player.current {
                let n = library.versionCount(s)
                if n > 1 { Button { choosing = true } label: { VersionsChip(count: n) } }
                Button { adding = true } label: { Image(systemName: "text.badge.plus").font(.title3).frame(width: 40, height: 44) }.accessibilityLabel("Aggiungi a una playlist")
                Button { library.toggleFavorite(s) } label: {
                    Image(systemName: library.favorites.contains(s.id) ? "heart.fill" : "heart").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("Preferito")
            }
        }
    }
}

/// Le versioni della canzone che suona: un tocco e senti la stessa frase nell'altra.
struct VersionStrip: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme

    var body: some View {
        if let c = player.current, library.versionCount(c) > 1 {
            let list = library.versions(c), names = list.map(short)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                        let on = s.id == c.id, twice = names.filter { $0 == names[i] }.count > 1
                        Button { player.swap(to: s) } label: {
                            Text(twice && names[i] != TextTools.time(s.duration) ? names[i] + " " + TextTools.time(s.duration) : names[i])
                                .font(.footnote.weight(.semibold)).foregroundStyle(on ? theme.color : Color.white.opacity(0.75))
                                .padding(.horizontal, 12).frame(minHeight: 30)
                                .background(Color.white.opacity(on ? 0.18 : 0.08), in: Capsule())
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func short(_ s: Song) -> String {
        if s.isReleased { return "Uscita" }
        if s.isExtra { return s.badge == "DG" ? "Digitale" : "CD" }
        if s.isRemix { return s.versionNumber.map { "Remix V\($0)" } ?? "Remix" }
        return s.versionNumber.map { "V\($0)" } ?? TextTools.time(s.duration)
    }
}

/// Timer di spegnimento, in alto a sinistra nel lettore.
struct SleepButton: View {
    @EnvironmentObject var player: Player

    var body: some View {
        let on = player.sleepAt != nil || player.sleepAtEnd
        Menu {
            ForEach([15, 30, 45, 60], id: \.self) { m in Button("\(m) minuti") { player.sleep(minutes: m) } }
            Button("A fine canzone") { player.sleepAfterSong() }
            if on { Button("Annulla il timer", role: .destructive) { player.sleep(minutes: nil) } }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: on ? "moon.fill" : "moon").font(.title3)
                if let d = player.sleepAt { Text(d, style: .timer).font(.subheadline.monospacedDigit()).frame(maxWidth: 64, alignment: .leading) }
            }
            .foregroundStyle(.white).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Timer di spegnimento")
        .accessibilityValue(player.sleepAtEnd ? "A fine canzone" : on ? "Acceso" : "Spento")
    }
}

private struct PlayerScroll: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

extension View {
    /// Trascinando giu' il lettore si vede l'app dietro, non il nero.
    @ViewBuilder fileprivate func clearCover() -> some View {
        if #available(iOS 16.4, *) { self.presentationBackground(.clear) } else { self }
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

/// L'album della canzone che suona, aperto dal lettore.
struct SongAlbum: View {
    @Environment(\.dismiss) private var dismiss
    /// Fissato all'apertura: se la canzone cambia, la pagina resta.
    @State private var song: Song
    init(song: Song) { _song = State(initialValue: song) }

    var body: some View {
        NavigationStack {
            Group { if song.isReleased || song.isExtra, let d = song.disc { DiscView(name: d) } else { AlbumView(name: song.group) } }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
        }
    }
}

struct CreditsView: View {
    let song: Song
    @State private var link: Link?
    @State private var producer: Producer?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Crediti").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if let p = song.prod {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Prodotta da").font(.caption).foregroundStyle(.secondary)
                    ForEach(ProducerView.split(p), id: \.self) { n in
                        Button { producer = Producer(name: n) } label: {
                            HStack(spacing: 6) { Text(n); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }.frame(minHeight: 36).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityHint("Mostra le sue canzoni")
                    }
                }
            } else { row("Prodotta da", nil) }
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
        .sheet(item: $producer) { ProducerView(name: $0.name) }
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
    @State private var felt = Date.distantPast

    /// La frase cantata nel punto sotto il dito.
    private var phrase: (id: Int, text: String)? {
        guard let d = dragging, let i = player.lyrics.index(at: d), !player.lyrics.lines[i].text.isEmpty else { return nil }
        return (i, player.lyrics.lines[i].text)
    }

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
            .overlay(alignment: .bottom) {
                if let p = phrase {
                    Text(p.text).font(.title3.weight(.bold)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .fixedSize(horizontal: false, vertical: true)
                        .offset(y: -40)
                        .allowsHitTesting(false)
                }
            }
            // Un tocco leggero a ogni frase, non piu' di dodici al secondo.
            .onChange(of: phrase?.id) { i in
                guard i != nil, Date().timeIntervalSince(felt) > 0.08 else { return }
                felt = Date()
                UISelectionFeedbackGenerator().selectionChanged()
            }
            #if DEBUG
            .task { if ProcessInfo.processInfo.arguments.contains("barra") { try? await Task.sleep(nanoseconds: 4_000_000_000); dragging = 28 } }
            #endif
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
    @ObservedObject private var italian = Italian.shared
    @AppStorage("testoItaliano") private var inItalian = false
    let big: Bool
    @State private var active: Int?
    @State private var waitUntil = Date.distantPast

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: big ? 20 : 12) {
                    ForEach(player.lyrics.lines) { l in
                        Text(words(l))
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
                if i != active { active = i } else if waitUntil != .distantPast, Date() > waitUntil {
                    // Finita l'attesa si torna alla riga giusta, anche se non e' ancora cambiata.
                    waitUntil = .distantPast
                    go(i, proxy)
                }
            }
            .onChange(of: active) { i in go(i, proxy) }
            .onChange(of: player.lyrics) { l in
                active = l.index(at: player.clock.time)
                if let i = active { proxy.scrollTo(i, anchor: .center) } else if let f = l.lines.first { proxy.scrollTo(f.id, anchor: .top) }
            }
            .task { active = player.lyrics.index(at: player.clock.time); if let active { proxy.scrollTo(active, anchor: .center) } }
        }
    }

    private func words(_ l: LyricLine) -> String {
        if inItalian, let t = italian.lines[l.id] { return t }
        return l.text.isEmpty ? " " : l.text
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

/// Testo o italiano, con lo stato della traduzione.
struct LanguageSwitch: View {
    @EnvironmentObject var player: Player
    @ObservedObject private var italian = Italian.shared
    @AppStorage("testoItaliano") private var inItalian = false

    var body: some View {
        HStack(spacing: 10) {
            Picker("Lingua del testo", selection: $inItalian) { Text("Testo").tag(false); Text("Italiano").tag(true) }
                .pickerStyle(.segmented).frame(width: 186)
            if inItalian {
                switch italian.state {
                case .working: ProgressView().accessibilityLabel("Traduco")
                case .failed: Button("Riprova") { italian.retry() }.font(.footnote).frame(minHeight: 44)
                case .old: Text("Serve iOS 18").font(.footnote).foregroundStyle(.secondary)
                case .idle: EmptyView()
                }
            }
        }
        .onAppear { if inItalian { italian.show(player.lyrics) } }
        .onChange(of: inItalian) { on in if on { italian.show(player.lyrics) } }
        .onChange(of: player.lyrics) { l in if inItalian { italian.show(l) } }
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
            if player.lyrics.isEmpty {
                Text("Testo").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(minHeight: 44)
                Text("Nessun testo per questa canzone").foregroundStyle(.secondary)
                Button { genius = true } label: { Label("Cerca il testo", systemImage: "magnifyingglass").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Button { editing = true } label: { Text("Scrivi o incolla").frame(maxWidth: .infinity) }.glassButton()
            } else {
                HStack(spacing: 0) {
                    LanguageSwitch()
                    Spacer(minLength: 4)
                    TempoButton()
                    Button { editing = true } label: { Image(systemName: "pencil").frame(width: 40, height: 44) }.accessibilityLabel("Modifica il testo")
                    Button { big = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 40, height: 44) }.accessibilityLabel("Ingrandisci il testo")
                }
                if LyricsDoc.isOther(player.lyrics.raw) {
                    Text("Preso da un'altra versione: qualche riga può cambiare").font(.caption).foregroundStyle(.secondary)
                }
                LyricLines(big: false).frame(height: 340)
                    .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1), .init(color: .black, location: 0.88), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                    .contentShape(Rectangle())
                    .onTapGesture { big = true }
            }
        }
        .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .translatesLyrics()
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
                    LanguageSwitch()
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44) }.accessibilityLabel("Riduci il testo")
                }.padding(.horizontal, 16)
            }
            .safeAreaInset(edge: .bottom) { CompactControls() }
            .background { Backdrop().ignoresSafeArea() }
            .onChange(of: player.current == nil) { gone in if gone { dismiss() } }
            // Mentre leggi lo schermo resta acceso.
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = TempoHunt.shared.running }
    }
}

struct LyricsEditor: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    /// Fissata all'apertura: se intanto la musica va avanti, si resta sulla canzone giusta.
    @State private var song: Song
    init(song: Song) { _song = State(initialValue: song) }
    @State private var text = ""
    @State private var note = ""
    @State private var searching = false
    @State private var genius = false
    /// Il testo com'era all'apertura, per sapere se c'e' qualcosa da perdere.
    @State private var start = ""
    @State private var ready = false
    /// Quello che c'era prima di Incolla, Cerca online o di un testo salvato dai siti: si torna indietro un passo alla volta.
    @State private var before: [String] = []
    /// Una bozza mai salvata e' finita qui sopra: prima di chiudere si chiede.
    @State private var draft = false
    @State private var leaving = false
    @State private var emptying = false

    private var changed: Bool { ready && (text != start || draft && !before.isEmpty) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button("Cerca online") { Task { await search() } }.disabled(searching || !ready)
                    Spacer()
                    Button("Apri i siti") { genius = true }
                    Spacer()
                    PasteButton(payloadType: String.self) { s in
                        let joined = s.joined(separator: "\n")
                        Task { @MainActor in replace(joined) }
                    }.disabled(!ready)
                }.buttonStyle(.bordered)
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
                if !before.isEmpty { Button("Torna al testo di prima") { text = before.removeLast(); note = "" }.font(.footnote).frame(minHeight: 44) }
                let loose = LyricsDoc.parse(text).loose
                if loose > 0 { Text(loose == 1 ? "1 riga senza tempo: non si vedrà. Metti [mm:ss] davanti." : "\(loose) righe senza tempo: non si vedranno. Metti [mm:ss] davanti.").font(.footnote).foregroundStyle(.orange) }
                TextEditor(text: $text).autocorrectionDisabled().scrollContentBackground(.hidden).disabled(!ready)
                    .padding(8).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
            .padding()
            .navigationTitle(song.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { if changed { leaving = true } else { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") { if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !start.isEmpty { emptying = true } else { save() } }.disabled(!ready)
                }
            }
            .interactiveDismissDisabled(changed)
            .alert("Buttare le modifiche?", isPresented: $leaving) {
                Button("Butta", role: .destructive) { dismiss() }
                Button("Continua a scrivere", role: .cancel) {}
            }
            .alert("Togliere il testo?", isPresented: $emptying) {
                Button("Togli", role: .destructive) { save() }
                Button("Annulla", role: .cancel) {}
            } message: { Text("La canzone resta senza testo.") }
            .task {
                guard !ready else { return }
                let t = await LyricsStore.load(id: song.id, url: song.url).raw
                text = t; start = t; ready = true
            }
            .sheet(isPresented: $genius, onDismiss: { Task { await afterSites() } }) { GeniusView(song: song) }
        }
    }

    /// Mette un testo nuovo e tiene da parte quello di prima.
    private func replace(_ t: String) {
        guard t != text else { return }
        if !text.isEmpty { before.append(text) }
        text = t
    }

    /// Tornando dai siti si rilegge solo se li' hai salvato qualcosa: quello che stavi scrivendo resta.
    private func afterSites() async {
        let t = await LyricsStore.load(id: song.id, url: song.url).raw
        guard t != start else { return }
        if text != start, !text.isEmpty { draft = true }
        replace(t)
        start = t
    }

    private func search() async {
        searching = true
        defer { searching = false }
        do {
            if let t = try await OnlineLyrics.find(title: song.title, artist: song.artist, duration: song.duration, other: song.names ?? []) { replace(t); note = "Trovato. Controlla e salva." }
            else { note = "Non trovato: prova con i siti." }
        } catch { note = "Connessione non riuscita." }
    }

    private func save() {
        // Hai corretto solo le parole: il ritocco dei tempi resta.
        let nudge = Nudge.of(song.id), same = LyricsDoc.parse(text).lines.map { $0.time } == LyricsDoc.parse(start).lines.map { $0.time }
        do { try library.setLyrics(text, for: song); if same { Nudge.set(song.id, nudge) }; HandMade.add(song.id); player.reloadLyrics(); dismiss() }
        catch { note = "Salvataggio non riuscito." }
    }
}
