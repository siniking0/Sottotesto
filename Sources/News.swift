import SwiftUI
import SafariServices

@MainActor
final class NewsStore: ObservableObject {
    struct Fresh: Codable, Identifiable, Sendable {
        let t: String, v: String, e: String, s: Double, d: String, p: String
        let l: Int, av: String, q: String, k: [String], u: String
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
        .sheet(item: $link) { SafariPage(url: $0.url).ignoresSafeArea() }
    }

    @ViewBuilder private var songs: some View {
        CloudCard().glassCard()
        let full = news.missing.filter { $0.full }, part = news.missing.filter { !$0.full }
        if full.isEmpty && part.isEmpty { Text("Hai già tutte le canzoni uscite nell'ultimo mese.").foregroundStyle(.secondary).listRowBackground(Color.clear) }
        if !full.isEmpty { head("Intere, non le hai ancora"); ForEach(full) { row($0) } }
        if !part.isEmpty { head("Parziali e snippet"); ForEach(part) { row($0) } }
        if news.updated != nil { Text("Dal tracker, ultimi 30 giorni. Tocca Fonte per controllare.").font(.caption).foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden) }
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
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(x.title).lineLimit(1)
                Text([x.e, x.s > 0 ? TextTools.time(x.s) : "", x.d.isEmpty ? "" : "creata " + x.d, x.q].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if !x.p.isEmpty { Text("prod. " + x.p).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 4)
            Button { open(x.u) } label: { Label("Fonte", systemImage: "arrow.up.right").labelStyle(.titleAndIcon).font(.footnote) }
                .glassButton().accessibilityLabel("Fonte di " + x.title)
        }
        .glassCard()
    }

    private func open(_ s: String) { if let u = URL(string: s), u.scheme == "https" { link = Link(url: u) } }
}
