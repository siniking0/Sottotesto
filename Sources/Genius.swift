import SwiftUI
import WebKit

@MainActor
final class GeniusPage: NSObject, ObservableObject {
    let web: WKWebView
    @Published private(set) var text = ""

    override init() {
        web = WKWebView(frame: .zero)
        super.init()
        web.allowsBackForwardNavigationGestures = true
    }

    func open(_ song: Song) {
        var c = URLComponents(string: "https://genius.com/search")!
        let artist = song.artist.isEmpty ? "Yeat" : song.artist
        c.queryItems = [URLQueryItem(name: "q", value: artist + " " + TextTools.cleanTitle(song.title))]
        if let u = c.url { web.load(URLRequest(url: u)) }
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

    /// Legge il testo solo dalla pagina di Genius che hai aperto.
    func check() async {
        guard let host = web.url?.host, host == "genius.com" || host.hasSuffix(".genius.com") else {
            if !text.isEmpty { text = "" }
            return
        }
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
    let song: Song
    @State private var note = ""

    private var lines: Int { page.text.split(separator: "\n").count }

    var body: some View {
        NavigationStack {
            WebPage(web: page.web)
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .bottom) { bar }
                .navigationTitle(song.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } } }
        }
        .tint(theme.color)
        .task {
            page.open(song)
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
                    Label("Salva testo (\(lines) righe)", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Text("Apri la pagina della canzone: qui compare Salva testo").font(.footnote).frame(maxWidth: .infinity)
            }
        }
        .padding(12)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private func save() {
        do {
            try library.setLyrics(page.text, for: song)
            if player.current?.id == song.id { player.reloadLyrics() }
            dismiss()
        } catch { note = "Salvataggio non riuscito." }
    }
}
