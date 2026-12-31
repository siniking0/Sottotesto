import SwiftUI
import Translation

/// Il testo in italiano, tradotto dall'iPhone stesso e salvato: dopo la prima volta c'e' anche senza rete.
@MainActor
final class Italian: ObservableObject {
    static let shared = Italian()
    enum State: Equatable { case idle, working, failed, old }

    @Published private(set) var lines: [Int: String] = [:]
    @Published private(set) var state = State.idle
    /// Cambia ogni volta che serve una traduzione nuova.
    @Published private(set) var request = 0
    private var doc = LyricsDoc()
    /// Sale a ogni testo: una traduzione arrivata tardi non tocca quella di un'altra canzone.
    private var turn = 0

    private func file(_ d: LyricsDoc) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Italiano", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Il nome dipende dalle parole: se correggi il testo, si ritraduce.
        var h: UInt64 = 14695981039346656037
        for b in d.lines.map({ $0.text }).joined(separator: "\n").utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return dir.appendingPathComponent(String(h, radix: 16) + ".json")
    }

    /// Le righe con parole vere: vuote e titoletti non contano.
    private static func real(_ d: LyricsDoc) -> [String] {
        d.lines.map { $0.text }.filter { t in
            t.contains(where: { $0.isLetter }) && t.range(of: "^\\[[^\\]]*\\]$", options: .regularExpression) == nil
        }
    }

    /// Stesse parole, stesso file: messo a tempo, il testo ritrova la sua traduzione.
    private func words(_ d: LyricsDoc) -> URL {
        var h: UInt64 = 14695981039346656037
        for b in Italian.real(d).joined(separator: "\n").utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return file(d).deletingLastPathComponent().appendingPathComponent("p" + String(h, radix: 16) + ".json")
    }

    private func store(_ map: [String: String]) {
        if let x = try? JSONEncoder().encode(map) { try? x.write(to: words(doc), options: .atomic) }
    }

    /// Prepara l'italiano per questo testo: prima quello salvato, altrimenti lo chiede all'iPhone.
    func show(_ d: LyricsDoc) {
        guard !d.isEmpty else { turn += 1; doc = d; lines = [:]; state = .idle; return }
        if d.lines.map({ $0.text }) == doc.lines.map({ $0.text }), state == .working || !lines.isEmpty { return }
        turn += 1
        doc = d
        lines = [:]
        if let x = try? Data(contentsOf: words(d)), let m = try? JSONDecoder().decode([String: String].self, from: x), !m.isEmpty {
            for l in d.lines { if let t = m[l.text] { lines[l.id] = t } }
            state = .idle
            return
        }
        // Traduzioni salvate prima: si leggono ancora e si copiano nel formato nuovo.
        if let x = try? Data(contentsOf: file(d)), let l = try? JSONDecoder().decode([Int: String].self, from: x), !l.isEmpty {
            lines = l
            state = .idle
            var m: [String: String] = [:]
            for r in d.lines { if let t = l[r.id] { m[r.text] = t } }
            store(m)
            return
        }
        if #available(iOS 18.0, *) { state = .working; request += 1 } else { state = .old }
    }

    func retry() { let d = doc; doc = LyricsDoc(); show(d) }

    /// Le righe da tradurre, una volta sola anche se si ripetono.
    func todo() -> (key: Int, texts: [String]) {
        var seen = Set<String>()
        return (turn, doc.lines.map { $0.text }.filter { $0.contains(where: { $0.isLetter }) && seen.insert($0).inserted })
    }

    func finish(_ key: Int, _ found: [String: String]) {
        // Se nel frattempo e' cambiata canzone, questa traduzione non serve piu'.
        guard key == turn else { return }
        var out: [Int: String] = [:]
        for l in doc.lines { if let t = found[l.text] { out[l.id] = t } }
        guard !out.isEmpty else { state = .failed; return }
        lines = out
        state = .idle
        store(found)
    }

    func fail(_ key: Int) { if key == turn { state = .failed } }

    #if DEBUG
    func sample(_ d: LyricsDoc) { doc = d; lines = Dictionary(uniqueKeysWithValues: d.lines.map { ($0.id, "Riga di prova tradotta, numero \($0.id + 1)") }); state = .idle }
    #endif
}

extension View {
    @ViewBuilder func translatesLyrics() -> some View {
        if #available(iOS 18.0, *) { modifier(Translating()) } else { self }
    }
}

@available(iOS 18.0, *)
private struct Translating: ViewModifier {
    @ObservedObject private var italian = Italian.shared
    @State private var config: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .onAppear { if italian.state == .working { start() } }
            .onChange(of: italian.request) { _, _ in start() }
            .translationTask(config) { session in
                let job = await Italian.shared.todo()
                do {
                    let r = try await session.translations(from: job.texts.map { TranslationSession.Request(sourceText: $0) })
                    var out: [String: String] = [:]
                    for x in r { out[x.sourceText] = x.targetText }
                    await Italian.shared.finish(job.key, out)
                } catch { await Italian.shared.fail(job.key) }
            }
    }

    private func start() {
        if config == nil { config = .init(source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "it")) } else { config?.invalidate() }
    }
}
