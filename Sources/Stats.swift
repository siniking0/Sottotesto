import SwiftUI

/// Minuti e numero di ascolti, giorno per giorno. Restano solo sul telefono.
@MainActor
final class Stats: ObservableObject {
    struct Count: Codable { var seconds = 0.0; var plays = 0 }
    struct Info: Codable { var title: String; var album: String }
    private struct Saved: Codable {
        var days: [String: [String: Count]] = [:]
        var info: [String: Info] = [:]
    }
    struct Row: Identifiable {
        let id: String
        let title: String
        let song: Song?
        let seconds: Double
        let plays: Int
    }

    private var data = Saved()
    private var song: Song?
    private var last = 0.0
    private var heard = 0.0
    private var counted = false
    private var unsaved = 0.0

    private static var file: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ascolti.json")
    }
    private static let format: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init() {
        if let d = try? Data(contentsOf: Stats.file), let s = try? JSONDecoder().decode(Saved.self, from: d) { data = s }
    }

    /// Tutte le canzoni ascoltate almeno una volta.
    var everHeard: Set<String> { data.days.values.reduce(into: Set<String>()) { out, day in for (id, c) in day where c.plays > 0 { out.insert(id) } } }

    func reload() {
        data = (try? Data(contentsOf: Stats.file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        unsaved = 0
        objectWillChange.send()
    }

    /// Il file ha cambiato posto: i minuti seguono la canzone.
    func follow(_ a: String, _ b: String) {
        if song?.id == a { song?.id = b } // sta suonando: anche i prossimi minuti vanno al nome nuovo
        guard a != b, data.info[a] != nil || data.days.values.contains(where: { $0[a] != nil }) else { return }
        for day in Array(data.days.keys) {
            guard let c = data.days[day]?.removeValue(forKey: a) else { continue }
            data.days[day]?[b, default: Count()].seconds += c.seconds
            data.days[day]?[b, default: Count()].plays += c.plays
        }
        if let i = data.info.removeValue(forKey: a), data.info[b] == nil { data.info[b] = i }
        unsaved = max(unsaved, 0.01)
        save()
    }

    func open(_ s: Song) {
        song = s
        last = 0
        heard = 0
        counted = false
        data.info[s.id] = Info(title: s.title, album: s.isReleased || s.isExtra ? (s.disc ?? s.group) : s.group)
    }

    /// Conta solo il tempo ascoltato davvero: i salti avanti e indietro non valgono.
    func tick(_ t: Double) {
        let d = t - last
        last = t
        guard let s = song, d > 0, d < 1.5 else { return }
        heard += d
        unsaved += d
        let day = Stats.format.string(from: Date())
        var c = data.days[day]?[s.id] ?? Count()
        c.seconds += d
        // Un ascolto conta dopo 30 secondi, o a metà delle canzoni corte.
        if !counted, heard >= min(30, max(5, s.duration / 2)) { counted = true; c.plays += 1 }
        data.days[day, default: [:]][s.id] = c
        if unsaved > 60 { save() }
    }

    func close(now: Bool = false) { save(now: now); song = nil }

    /// Una scrittura alla volta, fuori dal main thread.
    nonisolated private static let disk = DispatchQueue(label: "unr.ascolti", qos: .utility)
    nonisolated private static func write(_ s: Saved, to u: URL) {
        if let d = try? JSONEncoder().encode(s) { try? d.write(to: u, options: .atomic) }
    }

    /// "now": aspetta che sia scritto. Serve in pausa, uscendo dall'app e prima di un ripristino.
    func save(now: Bool = false) {
        if unsaved > 0 {
            unsaved = 0
            objectWillChange.send()
            let copy = data, u = Stats.file
            Stats.disk.async { Stats.write(copy, to: u) }
        }
        if now { Stats.disk.sync {} }
    }

    private func totals(days: Int?) -> [String: Count] {
        var from = ""
        if let days { from = Stats.format.string(from: Calendar.current.date(byAdding: .day, value: 1 - days, to: Date()) ?? Date()) }
        var out: [String: Count] = [:]
        for (day, list) in data.days where day >= from {
            for (id, c) in list {
                out[id, default: Count()].seconds += c.seconds
                out[id, default: Count()].plays += c.plays
            }
        }
        return out
    }

    func rows(byAlbum: Bool, days: Int?, songs: [Song]) -> [Row] {
        let now = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [String: (title: String, song: Song?, c: Count)] = [:]
        for (id, c) in totals(days: days) {
            let s = now[id]
            let title: String
            if byAlbum {
                title = s.map { $0.isReleased || $0.isExtra ? ($0.disc ?? $0.group) : $0.group } ?? data.info[id]?.album ?? "Altre"
            } else {
                title = s?.title ?? data.info[id]?.title ?? "Canzone tolta"
            }
            var x = out[byAlbum ? title : id] ?? (title, s, Count())
            if x.song == nil { x.song = s }
            x.c.seconds += c.seconds
            x.c.plays += c.plays
            out[byAlbum ? title : id] = x
        }
        return out.map { Row(id: $0.key, title: $0.value.title, song: $0.value.song, seconds: $0.value.c.seconds, plays: $0.value.c.plays) }
            .sorted { $0.seconds == $1.seconds ? $0.title < $1.title : $0.seconds > $1.seconds }
    }

    #if DEBUG
    func fill(_ songs: [Song]) {
        let day = Stats.format.string(from: Date())
        for (i, s) in songs.prefix(9).enumerated() { data.days[day, default: [:]][s.id] = Count(seconds: Double(2700 - i * 280), plays: 14 - i) }
        objectWillChange.send()
    }
    #endif
}

struct StatsView: View {
    @EnvironmentObject var stats: Stats
    @EnvironmentObject var library: Library
    @EnvironmentObject var theme: Theme
    @State private var byAlbum = true
    @State private var span = 7

    private static func minutes(_ s: Double) -> String { Int((s / 60).rounded()).formatted() }

    var body: some View {
        let rows = stats.rows(byAlbum: byAlbum, days: span == 0 ? nil : span, songs: library.songs)
        let total = rows.reduce(0) { $0 + $1.seconds }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(StatsView.minutes(total)).font(.system(size: 60, weight: .bold)).foregroundStyle(theme.color).monospacedDigit()
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text(span == 7 ? "minuti in 7 giorni" : span == 30 ? "minuti in 30 giorni" : "minuti in tutto").foregroundStyle(.secondary)
                }
                Picker("Periodo", selection: $span) { Text("Settimana").tag(7); Text("Mese").tag(30); Text("Sempre").tag(0) }.pickerStyle(.segmented)
                Picker("Vista", selection: $byAlbum) { Text("Per album").tag(true); Text("Per canzone").tag(false) }.pickerStyle(.segmented)
                if rows.isEmpty { Text("Il conteggio parte da ora: ascolta qualcosa e torna qui.").foregroundStyle(.secondary).padding(.top, 8) }
                LazyVStack(spacing: 16) {
                    ForEach(rows.prefix(100)) { r in
                        HStack(spacing: 12) {
                            if let s = r.song { SongThumb(song: s, side: 52) } else {
                                RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.1)).frame(width: 52, height: 52)
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                HStack { Text(r.title).lineLimit(1); Spacer(); Text(StatsView.minutes(r.seconds) + " min").monospacedDigit() }.fontWeight(.medium)
                                GeometryReader { g in
                                    Capsule().fill(Color.white.opacity(0.12))
                                    Capsule().fill(theme.color).frame(width: max(6, g.size.width * r.seconds / max(rows[0].seconds, 1)))
                                }
                                .frame(height: 6).accessibilityHidden(true)
                                Text(r.plays == 1 ? "1 ascolto" : "\(r.plays) ascolti").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(16)
        }
        .glassPage()
        .navigationTitle("Ascolti")
    }
}
