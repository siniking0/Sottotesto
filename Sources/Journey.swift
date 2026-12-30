import SwiftUI

/// Viaggio nel tempo: tutta la raccolta in ordine di data, dalla prima canzone a oggi.
struct JourneyView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme
    @AppStorage("viaggioDa") private var last = ""
    @AppStorage("viaggioSolo") private var only = 0

    var body: some View {
        let all = library.songs.filter { ($0.order ?? 0) > 10000 && (only == 0 || only == 1 && $0.isReleased || only == 2 && $0.isUnreleased) }
        let road = library.grouped(versionsOf: all.sorted { ($0.order ?? 0, $0.title) < ($1.order ?? 0, $1.title) })
        let years = Dictionary(grouping: road, by: { ($0.order ?? 0) / 10000 }).sorted { $0.key < $1.key }
        VStack(alignment: .leading, spacing: 16) {
            Text("Dalla prima canzone a oggi, in ordine di data").font(.subheadline).foregroundStyle(.secondary)
            Picker("Cosa ascoltare", selection: $only) { Text("Tutto").tag(0); Text("Released").tag(1); Text("Unreleased").tag(2) }.pickerStyle(.segmented)
            if let f = road.first {
                if let i = road.firstIndex(where: { $0.id == last }), i > 0 {
                    Button { player.playInOrder(road[i], in: road, journey: true) } label: {
                        VStack(spacing: 2) {
                            Label("Riprendi il viaggio", systemImage: "play.fill").font(.headline)
                            Text(road[i].title + " · " + (road[i].made ?? "")).font(.caption).lineLimit(1)
                        }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    Button { player.playInOrder(f, in: road, journey: true) } label: { Text("Ricomincia dall'inizio").frame(maxWidth: .infinity) }.glassButton().controlSize(.large)
                } else {
                    Button { player.playInOrder(f, in: road, journey: true) } label: { Label("Parti dal \(String((f.order ?? 0) / 10000))", systemImage: "play.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
                ForEach(years, id: \.key) { y in
                    Button { player.playInOrder(y.value[0], in: road, journey: true) } label: {
                        HStack(spacing: 14) {
                            Text(String(y.key)).font(.system(size: 34, weight: .heavy)).monospacedDigit()
                            VStack(alignment: .leading, spacing: 2) {
                                Text(eras(y.value)).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                                Text(y.value.count == 1 ? "1 canzone" : "\(y.value.count) canzoni").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "play.circle").font(.title2).foregroundStyle(theme.color)
                        }
                        .padding(14).frame(minHeight: 64)
                        .background(Color.white.opacity(y.value.contains { $0.id == player.current?.id } ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Parti dal \(String(y.key))")
                }
            } else { Text("Nessuna canzone con la data.").foregroundStyle(.secondary) }
            let lost = library.songs.filter { ($0.order ?? 0) <= 10000 }.count
            if lost > 0 { Text(lost == 1 ? "1 canzone è senza data e resta fuori." : "\(lost) canzoni sono senza data e restano fuori.").font(.caption).foregroundStyle(.secondary) }
        }
    }

    /// Le ere dell'anno, dalla piu' presente.
    private func eras(_ s: [Song]) -> String {
        Dictionary(grouping: s, by: { $0.group }).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.prefix(3)
            .map { $0.key == "COCOON e nuove" ? "COCOON" : $0.key }.joined(separator: ", ")
    }
}

/// Riscoperta: suona a caso solo quello che non hai mai ascoltato.
struct DiscoverButton: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var stats: Stats

    var body: some View {
        let heard = stats.everHeard
        let fresh = library.songs.filter { !heard.contains($0.id) && $0.duration > 40 }
        if !fresh.isEmpty {
            Button { player.shuffleAll(fresh) } label: {
                HStack(spacing: 14) {
                    Image(systemName: "sparkles").font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Riscoperta").font(.headline)
                        Text(fresh.count == 1 ? "1 canzone mai ascoltata" : "\(fresh.count) canzoni mai ascoltate").font(.subheadline).opacity(0.8)
                    }
                    Spacer()
                    Image(systemName: "shuffle")
                }
                .padding(.horizontal, 18).frame(minHeight: 68)
                .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain).padding(.horizontal, 16)
        }
    }
}

/// Accadde oggi: le canzoni uscite o create in questo giorno.
struct TodayView: View {
    @EnvironmentObject var library: Library
    @State private var days: [Day] = []

    struct Hit: Identifiable { let id: Int; let title: String; let years: Int; let released: Bool; let era: String; let song: Song? }
    struct Day: Identifiable { let id: Int; let name: String; let hits: [Hit] }

    var body: some View {
        Group {
            if days.isEmpty { Text("Niente in questi giorni.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
            ForEach(days) { d in
                Text(d.name).font(.title3.bold()).padding(.top, 8).listRowBackground(Color.clear).listRowSeparator(.hidden)
                ForEach(d.hits) { h in
                    VStack(alignment: .leading, spacing: 6) {
                        Text((h.released ? "Uscita " : "Creata ") + (h.years == 1 ? "1 anno fa" : "\(h.years) anni fa")).font(.caption.weight(.semibold)).foregroundStyle(.tint)
                        if let s = h.song { SongRow(song: s, list: days.flatMap { $0.hits.compactMap { $0.song } }) } else {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(h.title)
                                Text(h.era + " · non ce l'hai").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)).listRowSeparator(.hidden).listRowBackground(Color.clear)
                }
            }
        }
        .task(id: "\(library.songs.count)|\(library.periods.version)|\(Calendar.current.component(.day, from: Date()))") { days = find() }
    }

    /// Oggi; se oggi non c'e' niente, il primo giorno utile delle prossime due settimane.
    private func find() -> [Day] {
        let cal = Calendar(identifier: .gregorian), now = Date(), year = cal.component(.year, from: now)
        var own: [String: [Song]] = [:]
        for s in library.songs { for k in Set(Periods.keys(s.title)) { own[k, default: []].append(s) } }
        for n in 0..<15 {
            guard let d = cal.date(byAdding: .day, value: n, to: now) else { continue }
            let c = cal.dateComponents([.year, .month, .day], from: d), code = (c.month ?? 0) * 100 + (c.day ?? 0)
            let hits = self.hits(code, before: c.year ?? year, own)
            if !hits.isEmpty {
                let f = DateFormatter(); f.locale = Locale(identifier: "it_IT"); f.dateFormat = "d MMMM"
                return [Day(id: code, name: n == 0 ? "Oggi, " + f.string(from: d) : "Oggi niente. Il prossimo: " + f.string(from: d), hits: hits)]
            }
        }
        return []
    }

    private func hits(_ code: Int, before year: Int, _ own: [String: [Song]]) -> [Hit] {
        var out: [Hit] = []
        for (i, e) in library.periods.entries.enumerated() {
            let y = e.n / 10000
            guard e.n > 10000, e.n % 10000 == code, y < year else { continue }
            var mine: Song?
            var gap = 4.0
            for k in e.k {
                for s in own[k] ?? [] {
                    let d = e.s == 0 ? 0 : abs(s.duration - e.s)
                    if d <= gap, mine == nil || d < gap { mine = s; gap = d }
                }
            }
            let title = (e.a.first ?? "") + (e.v.isEmpty ? "" : " [\(e.v)]")
            out.append(Hit(id: i, title: title, years: year - y, released: e.r, era: e.e, song: mine))
        }
        return out.sorted { a, b in a.released != b.released ? a.released : a.years < b.years }
    }
}
