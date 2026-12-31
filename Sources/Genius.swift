import SwiftUI
import WebKit

enum LyricSite: String, CaseIterable, Identifiable {
    case genius = "Genius", letras = "Letras", musixmatch = "Musixmatch", web = "Web"
    var id: String { rawValue }

    func address(_ song: Song) -> URL? {
        let artist = song.artist.isEmpty ? "Yeat" : song.artist
        let what = artist + " " + TextTools.cleanTitle(song.title)
        var c = URLComponents(string: self == .genius ? "https://genius.com/search" : "https://duckduckgo.com/")!
        let q: String
        switch self {
        case .genius: q = what
        case .letras: q = what + " site:letras.com"
        case .musixmatch: q = what + " site:musixmatch.com"
        case .web: q = what + " lyrics"
        }
        c.queryItems = [URLQueryItem(name: "q", value: q)]
        return c.url
    }
}

@MainActor
final class GeniusPage: NSObject, ObservableObject {
    let web: WKWebView
    @Published private(set) var text = ""
    @Published private(set) var selected = false
    private var page = ""

    override init() {
        web = WKWebView(frame: .zero)
        super.init()
        web.allowsBackForwardNavigationGestures = true
    }

    func open(_ song: Song, on site: LyricSite) {
        text = ""
        selected = false
        if let u = site.address(song) { web.load(URLRequest(url: u)) }
    }

    private static let script = #"""
    (function () {
        var parts = document.querySelectorAll('[data-lyrics-container="true"]');
        var out = [];
        parts.forEach(function (n) {
            var k = n.cloneNode(true);
            k.querySelectorAll('[data-exclude-from-selection="true"]').forEach(function (e) { e.remove(); });
            k.querySelectorAll('br').forEach(function (b) { b.replaceWith('\n'); });
            out.push(k.textContent);
        });
        return out.join('\n');
    })()
    """#

    /// Su Genius riconosce il testo da solo; sugli altri siti usa quello che selezioni con il dito.
    func check() async {
        let now = web.url?.absoluteString ?? ""
        if now != page { page = now; text = ""; selected = false }
        let pick = ((try? await web.evaluateJavaScript("window.getSelection().toString()")) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if pick.split(separator: "\n").count >= 2 {
            if pick != text { text = pick }
            selected = true
            return
        }
        // La selezione resta valida anche se toccando il pulsante si toglie.
        if selected { return }
        guard let host = web.url?.host, host == "genius.com" || host.hasSuffix(".genius.com") else { return }
        let value = try? await web.evaluateJavaScript(GeniusPage.script)
        let found = ((value as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if found != text { text = found }
    }
}

struct WebPage: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct GeniusView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme
    @Environment(\.dismiss) private var dismiss
    @StateObject private var page = GeniusPage()
    /// Fissata all'apertura: se intanto la musica va avanti, si resta sulla canzone giusta.
    @State private var song: Song
    init(song: Song) { _song = State(initialValue: song) }
    @State private var note = ""
    @AppStorage("sitoTesti") private var site = LyricSite.genius

    private var lines: Int { page.text.split(separator: "\n").count }

    var body: some View {
        NavigationStack {
            WebPage(web: page.web)
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .top) {
                    Picker("Sito", selection: $site) { ForEach(LyricSite.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented).padding(.horizontal, 12).padding(.vertical, 8).background(.bar)
                }
                .safeAreaInset(edge: .bottom) { bar }
                .navigationTitle(song.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
        }
        .tint(theme.color)
        .onChange(of: site) { s in page.open(song, on: s) }
        .task {
            page.open(song, on: site)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 800_000_000)
                await page.check()
            }
        }
    }

    private var bar: some View {
        VStack(spacing: 6) {
            if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.orange) }
            if lines >= 2 {
                Button { save() } label: {
                    Label(page.selected ? "Salva le \(lines) righe scelte" : "Salva testo (\(lines) righe)", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Text(site == .genius ? "Apri la pagina della canzone: qui compare Salva testo" : "Apri la pagina e seleziona il testo con il dito: qui compare Salva").font(.footnote).frame(maxWidth: .infinity)
            }
        }
        .padding(12)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private func save() {
        do {
            try library.setLyrics(page.text, for: song); HandMade.add(song.id)
            if player.current?.id == song.id { player.reloadLyrics() }
            dismiss()
        } catch { note = "Salvataggio non riuscito." }
    }
}
