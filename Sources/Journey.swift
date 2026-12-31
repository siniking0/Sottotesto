import SwiftUI

/// Quando una canzone e' stata fatta e quando e' uscita: sono due date diverse, a volte di anni.
struct SongDates: Sendable {
    var born: [String: Int] = [:]   // canzone -> data di creazione
    var out: [String: Int] = [:]    // canzone -> data di uscita, solo per quelle uscite

    static func of(_ songs: [Song], _ p: Periods) -> SongDates {
        var made: [String: Int] = [:], shipped: [String: [(Int, Double)]] = [:]
        for e in p.entries where e.n > 10000 {
            for k in e.k {
                if e.r { shipped[k, default: []].append((e.n, e.s)) } else {
                    let id = k + "|" + p.group(of: e.e)
                    made[id] = min(made[id] ?? .max, e.n)
                }
            }
        }
        var d = SongDates()
        for s in songs {
            let own = (s.order ?? 0) > 10000 ? s.order : nil
            guard s.isReleased || s.isExtra || s.isExclusive else { d.born[s.id] = own; continue }
            let keys = Periods.keys(s.title)
            let day = keys.compactMap { shipped[$0] }.first?.min { abs($0.1 - s.duration) < abs($1.1 - s.duration) }?.0 ?? (s.released == true ? own : nil)
            d.out[s.id] = day
            // La prima versione conosciuta nella stessa era; se il tracker non ne ha, vale il giorno dell'uscita.
            let first = keys.compactMap { made[$0 + "|" + s.group] }.min()
            d.born[s.id] = [first, day ?? own].compactMap { $0 }.min()
        }
        return d
    }

    static let months = ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio", "agosto", "settembre", "ottobre", "novembre", "dicembre"]
    static func month(_ n: Int) -> String { let m = n / 100 % 100; return (1...12).contains(m) ? months[m - 1].capitalized : "Mese non indicato" }
}

/// Viaggio nel tempo: la raccolta in ordine di data, dalla prima canzone a oggi.
struct JourneyView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @AppStorage("viaggioDa") private var last = ""
    @AppStorage("viaggioSolo") private var only = 0
    @AppStorage("viaggioOrdine") private var byRelease = false
    @State private var dates: SongDates?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Ordine", selection: $byRelease) { Text("Quando è stata fatta").tag(false); Text("Quando è uscita").tag(true) }.pickerStyle(.segmented)
            Text(byRelease ? "Solo le canzoni uscite, nel giorno in cui sono uscite." : "Tutte, nel periodo in cui le ha fatte. Una canzone del 2022 uscita nel 2026 sta nel 2022.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !byRelease {
                Picker("Cosa ascoltare", selection: $only) { Text("Tutto").tag(0); Text("Released").tag(1); Text("Unreleased").tag(2) }.pickerStyle(.segmented)
            }
            if let dates { trip(dates) } else { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40) }
        }
        .task(id: "\(library.songs.count)|\(library.periods.version)|\(library.busy)") {
            let s = library.songs, p = library.periods
            dates = await Task.detached(priority: .userInitiated) { SongDates.of(s, p) }.value
        }
    }

    private func wanted(_ s: Song) -> Bool {
        if byRelease { return s.isReleased || s.isExtra || s.isExclusive }
        return only == 0 ? true : only == 1 ? s.isReleased : s.isUnreleased
    }

    private func road(_ pool: [Song], _ day: [String: Int]) -> [Song] {
        let dated = pool.filter { day[$0.id] != nil }.sorted { (a: Song, b: Song) -> Bool in
            let x = day[a.id] ?? 0, y = day[b.id] ?? 0
            return x == y ? a.title < b.title : x < y
        }
        return library.grouped(versionsOf: dated)
    }

    private func years(_ road: [Song], _ day: [String: Int]) -> [(key: Int, value: [Song])] {
        let g: [Int: [Song]] = Dictionary(grouping: road) { s in (day[s.id] ?? 0) / 10000 }
        return g.sorted { $0.key < $1.key }
    }

    @ViewBuilder private func trip(_ d: SongDates) -> some View {
        let day = byRelease ? d.out : d.born
        let pool = library.songs.filter(wanted)
        let road = self.road(pool, day)
        let years = self.years(road, day)
        if let f = road.first {
            if let i = road.firstIndex(where: { $0.id == last }), i > 0 {
                Button { player.playInOrder(road[i], in: road, journey: true) } label: {
                    VStack(spacing: 2) {
                        Label("Riprendi il viaggio", systemImage: "play.fill").font(.headline)
                        Text(road[i].title + ", " + String(day[road[i].id]! / 10000)).font(.caption).lineLimit(1)
                    }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                Button { player.playInOrder(f, in: road, journey: true) } label: { Text("Ricomincia dall'inizio").frame(maxWidth: .infinity) }.glassButton().controlSize(.large)
            } else {
                Button { player.playInOrder(f, in: road, journey: true) } label: { Label("Parti dal \(String(day[f.id]! / 10000))", systemImage: "play.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
            ForEach(years, id: \.key) { y in
                NavigationLink { JourneyYear(year: y.key, songs: y.value, road: road, day: day) } label: {
                    HStack(spacing: 14) {
                        Text(String(y.key)).font(.system(size: 34, weight: .heavy)).monospacedDigit()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(eras(y.value)).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                            Text(y.value.count == 1 ? "1 canzone" : "\(y.value.count) canzoni").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .padding(14).frame(minHeight: 64)
                    .background(Color.white.opacity(y.value.contains { $0.id == player.current?.id } ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Mostra le canzoni dell'anno")
            }
        } else { Text("Nessuna canzone con la data.").foregroundStyle(.secondary) }
        let lost = pool.filter { day[$0.id] == nil }.count
        if lost > 0 { Text(lost == 1 ? "1 canzone è senza data e resta fuori." : "\(lost) canzoni sono senza data e restano fuori.").font(.caption).foregroundStyle(.secondary) }
    }

    /// Le ere dell'anno, dalla piu' presente.
    private func eras(_ s: [Song]) -> String {
        Dictionary(grouping: s, by: { $0.group }).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.prefix(3)
            .map { $0.key == "COCOON e nuove" ? "COCOON" : $0.key }.joined(separator: ", ")
    }
}

/// Un anno del viaggio: le sue canzoni, mese per mese. Da qualsiasi canzone si va avanti negli anni dopo.
struct JourneyYear: View {
    private struct Month: Identifiable { let id: Int; let songs: [Song] }
    @EnvironmentObject var player: Player
    let year: Int
    let songs: [Song]
    let road: [Song]
    let day: [String: Int]

    /// Chi non ha il mese va in fondo.
    private var months: [Month] {
        var m: [Int: [Song]] = [:]
        for s in songs {
            let k: Int = (day[s.id] ?? 0) / 100 % 100
            m[k == 0 ? 99 : k, default: []].append(s)
        }
        return m.keys.sorted().map { k in Month(id: k, songs: m[k] ?? []) }
    }

    private func go() {
        guard let f = months.first?.songs.first else { return }
        player.playInOrder(f, in: road, journey: true)
    }

    var body: some View {
        List {
            Button(action: go) { Label("Parti da qui", systemImage: "play.fill").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large).listRowBackground(Color.clear).listRowSeparator(.hidden)
            ForEach(months) { m in
                Section { ForEach(m.songs) { s in SongRow(song: s, list: road, journey: true) } } header: { Text(SongDates.month(m.id * 100)) }
            }
        }
        .glassPage()
        .navigationTitle(String(year))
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
