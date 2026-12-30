import SwiftUI

/// Accende e spegne la modalita' casuale. Non fa partire niente: vale per la prossima canzone che scegli e per quelle che seguono.
struct ShuffleToggle: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme
    var small = false

    var body: some View {
        Button { UISelectionFeedbackGenerator().selectionChanged(); player.toggleShuffle() } label: {
            if small { Image(systemName: "shuffle").foregroundStyle(player.shuffle ? theme.color : Color.secondary) } else {
                Label("Casuale", systemImage: player.shuffle ? "checkmark" : "shuffle").frame(maxWidth: .infinity)
                    .foregroundStyle(player.shuffle ? theme.color : Color.primary)
            }
        }
        .accessibilityLabel("Casuale").accessibilityValue(player.shuffle ? "Acceso" : "Spento")
        .accessibilityAddTraits(player.shuffle ? .isSelected : [])
    }
}

/// "In coda: ..." per un attimo, in alto.
struct NoticePill: View {
    @EnvironmentObject var player: Player
    var body: some View {
        ZStack {
            if let n = player.notice {
                Label(n, systemImage: "text.append").font(.subheadline.weight(.semibold)).lineLimit(1)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .glass(Capsule()).padding(.horizontal, 24).padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: player.notice)
        .allowsHitTesting(false)
    }
}

/// Cosa suona dopo: prima quelle messe in coda da te, poi il resto dell'elenco.
struct QueueView: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let next = player.following
        NavigationStack {
            List {
                if let s = player.current { title("Adesso"); row(s) }
                HStack {
                    Text("In coda").font(.title3.bold())
                    Spacer()
                    if !player.waiting.isEmpty { Button("Svuota") { player.clearWaiting() }.buttonStyle(.borderless) }
                }
                .padding(.top, 8).listRowBackground(Color.clear).listRowSeparator(.hidden)
                if player.waiting.isEmpty {
                    Text("Tieni premuta una canzone e scegli Metti in coda.").font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                ForEach(Array(player.waiting.enumerated()), id: \.offset) { _, s in row(s) }
                    .onMove { player.moveWaiting(from: $0, to: $1) }
                    .onDelete { player.removeWaiting(at: $0) }
                if !next.isEmpty {
                    title(player.shuffle ? "Poi, a caso" : "Poi")
                    ForEach(Array(next.enumerated()), id: \.offset) { n, s in
                        Button { player.jump(n) } label: { row(s).contentShape(Rectangle()) }.buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.plain).glassPage()
            // Sempre pronta da riordinare: solo le canzoni in coda hanno le maniglie.
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Coda").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { ShuffleToggle(small: true) }
                ToolbarItem(placement: .confirmationAction) { Button("Chiudi") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func title(_ t: String) -> some View {
        Text(t).font(.title3.bold()).padding(.top, 8).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }

    private func row(_ s: Song) -> some View {
        HStack(spacing: 12) {
            SongThumb(song: s)
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title).lineLimit(1)
                Text(s.disc ?? s.era ?? s.group).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(TextTools.time(s.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .listRowBackground(Color.clear)
    }
}

#if DEBUG
extension Player {
    /// Prova vera della coda e del casuale, sul simulatore.
    func selfTest(_ all: [Song]) async -> String {
        guard all.count > 8 else { return "poche canzoni" }
        var bad: [String] = []
        func check(_ n: String, _ s: Song?) { if current?.id != s?.id { bad.append(n) } }
        let l = Array(all.prefix(5)), x = all[5], y = all[6], z = all[7]
        if shuffle { toggleShuffle() }
        clearWaiting()
        repeatMode = .all
        playAll(l); check("riproduci in ordine", l[0])
        enqueue(x); enqueue(y)
        check("la coda non interrompe", l[0])
        next(); check("prima in coda", x)
        previous(); check("indietro dalla coda", l[0])
        next(); check("seconda in coda", y)
        toggleShuffle(); toggleShuffle(); check("casuale non cambia canzone", y)
        next(); check("riprende l'elenco", l[1])
        enqueue(x); enqueue(y); enqueue(z)
        moveWaiting(from: IndexSet(integer: 2), to: 0); removeWaiting(at: IndexSet(integer: 1))
        if waiting.map({ $0.id }) != [z.id, y.id] { bad.append("riordina e togli") }
        jump(1); check("salta avanti", l[3])
        if waiting.count != 2 { bad.append("la coda resta dopo il salto") }
        next(); check("ancora in coda", z)
        clearWaiting(); next(); check("svuotata", l[4])
        next(); check("ricomincia", l[0])
        toggleShuffle()
        if !shuffle || current?.id != l[0].id { bad.append("modalita' casuale") }
        if Set(following.map { $0.id }) != Set(l.dropFirst().map { $0.id }) { bad.append("casuale: tutte una volta") }
        playAll(l)
        if !l.contains(where: { $0.id == current?.id }) || following.count != 4 { bad.append("riproduci a caso") }
        toggleShuffle()
        return bad.isEmpty ? "coda e casuale: 14 controlli su 14" : "ERRORI: " + bad.joined(separator: ", ")
    }
}
#endif
