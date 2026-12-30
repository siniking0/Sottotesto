import SwiftUI
import SafariServices

@MainActor
final class NewsStore: ObservableObject {
    struct Fresh: Codable, Identifiable, Sendable {
        let t: String, v: String, e: String, s: Double, d: String, p: String
        let l: Int, av: String, q: String, k: [String], u: String
        // Aggiunti dopo: altri nomi, appunti, prima anteprima e post pubblico dello snippet.
        var n: [String]? = nil, o: String? = nil, a: String? = nil, w: String? = nil
        var id: String { u + t + v }
        var title: String { t + (v.isEmpty ? "" : " [\(v)]") }
        var full: Bool { ["og file", "full", "tagged"].contains(av.lowercased()) }
    }
    struct Post: Codable, Identifiable, Sendable {
        let t: String, f: String, d: String, u: String, c: String
        var id: String { u }
        var date: Date? { ISO8601DateFormatter().date(from: d) }
    }

    @Published private(set) var fresh: [Fresh] = []
    @Published private(set) var posts: [Post] = []
    @Published private(set) var missing: [Fresh] = []
    @Published private(set) var note = ""
    @Published private(set) var updated: Date? = UserDefaults.standard.object(forKey: "newsLette") as? Date
    private var loading = false

    private static let base = "https://raw.githubusercontent.com/siniking0/Sottotesto/main/tracker/"
    private static func file(_ n: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(n)
    }

    init() {
        if let d = try? Data(contentsOf: NewsStore.file("novita.json")), let x = try? JSONDecoder().decode([Fresh].self, from: d) { fresh = x }
        if let d = try? Data(contentsOf: NewsStore.file("notizie.json")), let x = try? JSONDecoder().decode([Post].self, from: d) { posts = x }
    }

    private static func get(_ n: String) async throws -> Data {
        var r = URLRequest(url: URL(string: base + n)!)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.timeoutInterval = 20
        let (d, a) = try await URLSession.shared.data(for: r)
        guard (a as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return d
    }

    func refresh(force: Bool = false) async {
        guard !loading, force || Date().timeIntervalSince(updated ?? .distantPast) > 1800 || posts.isEmpty else { return }
        loading = true
        defer { loading = false }
        do {
            let a = try await NewsStore.get("novita.json"), b = try await NewsStore.get("notizie.json")
            fresh = try JSONDecoder().decode([Fresh].self, from: a)
            posts = try JSONDecoder().decode([Post].self, from: b)
            try? a.write(to: NewsStore.file("novita.json"), options: .atomic)
            try? b.write(to: NewsStore.file("notizie.json"), options: .atomic)
            updated = Date()
            UserDefaults.standard.set(updated, forKey: "newsLette")
            note = ""
        } catch { note = posts.isEmpty ? "Connessione non riuscita." : "Senza connessione: vedi le ultime salvate." }
    }

    /// Toglie quelle che hai già: stesso titolo e durata.
    func compare(_ songs: [Song]) async {
        let list = fresh
        missing = await Task.detached(priority: .utility) {
            var have: [String: [Double]] = [:]
            for s in songs {
                let f = ((s.id as NSString).lastPathComponent as NSString).deletingPathExtension
                for k in Set(Periods.keys(s.title) + Periods.keys(f)) { have[k, default: []].append(s.duration) }
            }
            return list.filter { x in !x.k.contains { k in (have[k] ?? []).contains { x.s > 0 && abs($0 - x.s) <= 2.5 } } }
        }.value
    }
}

struct Link: Identifiable { let url: URL; var id: String { url.absoluteString } }

struct SafariPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ v: SFSafariViewController, context: Context) {}
}

struct NewsView: View {
    @EnvironmentObject var news: NewsStore
    @EnvironmentObject var library: Library
    @AppStorage("sezioneNews") private var tab = 0
    @State private var link: Link?
    @State private var card: NewsStore.Fresh?

    var body: some View {
        List {
            Group {
                Picker("Sezione", selection: $tab) { Text("Canzoni").tag(0); Text("Notizie").tag(1); Text("Accadde oggi").tag(2) }.pickerStyle(.segmented)
                if !news.note.isEmpty { Text(news.note).font(.footnote).foregroundStyle(.orange) }
            }
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
            if tab == 0 { songs } else if tab == 1 { posts } else { TodayView() }
        }
        .listStyle(.plain)
        .glassPage()
        .navigationTitle("News")
        .refreshable { await news.refresh(force: true); await news.compare(library.songs) }
        .task(id: library.songs.count) { await news.refresh(); await news.compare(library.songs) }
        .sheet(item: $card) { FreshCard(x: $0) }
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("scheda") { for _ in 0..<20 where news.fresh.isEmpty { try? await Task.sleep(nanoseconds: 500_000_000) }; card = news.fresh.first { !$0.full } } }
        #endif
        .sheet(item: $link) { SafariPage(url: $0.url).ignoresSafeArea() }
    }

    @ViewBuilder private var songs: some View {
        CloudCard().glassCard()
        let full = news.missing.filter { $0.full }, part = news.missing.filter { !$0.full }
        if full.isEmpty && part.isEmpty { Text("Hai già tutte le canzoni uscite nell'ultimo mese.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
        if !full.isEmpty { head("Intere, non le hai ancora"); ForEach(full) { row($0) } }
        if !part.isEmpty { head("Parziali e snippet"); ForEach(part) { row($0) } }
        if news.updated != nil { Text("Dal tracker, ultimi 30 giorni. Tocca una canzone per la sua scheda.").font(.caption).foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden) }
    }

    @ViewBuilder private var posts: some View {
        if news.posts.isEmpty { Text("Nessuna notizia per ora.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
        ForEach(news.posts) { p in
            Button { open(p.u) } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: p.c == "video" ? "play.rectangle" : "newspaper").font(.title3).foregroundStyle(.tint).frame(width: 28)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p.t).multilineTextAlignment(.leading)
                        Text(p.f + (p.date.map { " · " + $0.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "it_IT"))) } ?? "")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).glassCard()
        }
    }

    private func head(_ t: String) -> some View {
        Text(t).font(.title3.bold()).padding(.top, 8).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }

    private func row(_ x: NewsStore.Fresh) -> some View {
        Button { card = x } label: { HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(x.title).lineLimit(1)
                Text([x.e, x.s > 0 ? TextTools.time(x.s) : "", x.d.isEmpty ? "" : "creata " + x.d, x.q].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if !x.p.isEmpty { Text("prod. " + x.p).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }.contentShape(Rectangle()) }
        .buttonStyle(.plain).glassCard()
    }

    private func open(_ s: String) { if let u = URL(string: s), u.scheme == "https" { link = Link(url: u) } }
}

/// Tutto quello che si sa di una canzone nuova, senza aprire siti.
struct FreshCard: View {
    @Environment(\.dismiss) private var dismiss
    let x: NewsStore.Fresh
    @State private var link: Link?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if let n = x.n, !n.isEmpty { line("Altri nomi", n.joined(separator: ", ")) }
                    line("Era", x.e)
                    if x.s > 0 { line("Durata", TextTools.time(x.s)) }
                    line("Creata", x.d)
                    line("Si è sentita la prima volta", x.a ?? "")
                    line("Uscita fuori", day)
                    line("Cosa c'è", [x.full ? "Intera" : "Solo una parte (\(x.av))", x.q].filter { !$0.isEmpty }.joined(separator: " · "))
                    line("Prodotta da", x.p)
                    if let o = x.o, !o.isEmpty { line("Appunti del tracker", o) }
                    if let w = x.w, let u = URL(string: w), u.scheme == "https" {
                        Button { link = Link(url: u) } label: { Label("Senti lo snippet, " + site(u), systemImage: "play.circle.fill").frame(minHeight: 44) }
                    }
                    if let u = URL(string: x.u), u.scheme == "https" {
                        Button { link = Link(url: u) } label: { Label("La sua riga nel tracker", systemImage: "tablecells").frame(minHeight: 44) }
                    }
                }
                .listRowBackground(Color.white.opacity(0.08))
            }
            .glassPage()
            .navigationTitle(x.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Chiudi") { dismiss() } } }
            .sheet(item: $link) { SafariPage(url: $0.url).ignoresSafeArea() }
        }
        .presentationDetents([.medium, .large])
    }

    private var day: String {
        let c = DateComponents(calendar: Calendar(identifier: .gregorian), year: x.l / 10000, month: x.l / 100 % 100, day: x.l % 100)
        return c.date.map { $0.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "it_IT"))) } ?? ""
    }

    private func site(_ u: URL) -> String {
        let h = u.host?.lowercased() ?? ""
        for (k, n) in [("youtu", "YouTube"), ("instagram", "Instagram"), ("tiktok", "TikTok"), ("twitch", "Twitch"), ("streamable", "Streamable"), ("twitter", "X"), ("x.com", "X")] where h.contains(k) { return n }
        return h
    }

    @ViewBuilder private func line(_ t: String, _ v: String) -> some View {
        if !v.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(t).font(.caption).foregroundStyle(.secondary)
                Text(v).textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
