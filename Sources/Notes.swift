import SwiftUI
import Translation

/// Le note sulla canzone. Si scaricano dal tracker una volta a settimana, poi ci sono anche senza rete.
@MainActor
final class TrackNotes: ObservableObject {
    static let shared = TrackNotes()
    @Published private(set) var ready = false
    @Published private(set) var loading = false
    private var rows: [TrackRow] = []
    private var index: [String: [Int]] = [:]
    /// Note gia' tradotte dall'iPhone.
    @Published private(set) var italian: [String: String] = [:]

    private static let sheet = "https://docs.google.com/spreadsheets/d/1FUzAZyTCgFTVxQ--qbCAS2bUk4dsAw6ASxwjURPHbyI"
    nonisolated private static func file(_ n: String) -> URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(n) }

    /// Legge quelle salvate; se mancano o hanno piu' di 7 giorni le riscarica.
    func open() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        if !ready {
            let (r, t) = await Task.detached(priority: .utility) {
                ((try? Data(contentsOf: TrackNotes.file("note.json"))).flatMap { try? JSONDecoder().decode([TrackRow].self, from: $0) } ?? [],
                 (try? Data(contentsOf: TrackNotes.file("note-it.json"))).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:])
            }.value
            italian = t
            use(r)
        }
        let last = UserDefaults.standard.object(forKey: "noteLette") as? Date ?? .distantPast
        guard rows.isEmpty || Date().timeIntervalSince(last) > 7 * 86400 else { return }
        guard let fresh = try? await TrackNotes.download(), fresh.count > 1000 else { return }
        use(fresh)
        UserDefaults.standard.set(Date(), forKey: "noteLette")
        Task.detached(priority: .utility) { if let d = try? JSONEncoder().encode(fresh) { try? d.write(to: TrackNotes.file("note.json"), options: .atomic) } }
    }

    private func use(_ r: [TrackRow]) {
        guard !r.isEmpty else { return }
        rows = r
        index = [:]
        for (i, x) in r.enumerated() { for k in x.k { index[k, default: []].append(i) } }
        ready = true
    }

    nonisolated private static func get(_ path: String) async throws -> Data {
        var r = URLRequest(url: URL(string: sheet + path)!)
        r.timeoutInterval = 60
        let (d, a) = try await URLSession.shared.data(for: r)
        guard (a as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return d
    }

    nonisolated private static func download() async throws -> [TrackRow] {
        let page = String(decoding: try await get("/htmlview"), as: UTF8.self)
        var out: [TrackRow] = []
        for (name, released) in [("Unreleased", false), ("Released", true)] {
            guard let a = page.range(of: "items.push({name: \"" + name + "\""), let b = page.range(of: "gid: \"", range: a.upperBound..<page.endIndex),
                  let c = page.range(of: "\"", range: b.upperBound..<page.endIndex) else { throw URLError(.cannotParseResponse) }
            let part = NotesData.rows(try await get("/export?format=csv&gid=" + page[b.upperBound..<c.lowerBound]), released: released)
            guard !part.isEmpty else { throw URLError(.cannotParseResponse) }
            out += part
        }
        return out
    }

    func find(_ s: Song) -> TrackRow? {
        let f = ((s.id as NSString).lastPathComponent as NSString).deletingPathExtension
        var seen = Set<Int>()
        for k in Periods.keys(s.title) + Periods.keys(f) + (s.names ?? []).map({ Periods.key($0) }) { for i in index[k] ?? [] { seen.insert(i) } }
        return NotesData.pick(seen.sorted().map { rows[$0] }, seconds: s.duration, released: s.isReleased || s.isExtra, version: Periods.versionTag(s.title + " " + f), disc: s.disc, era: s.era)
    }

    func keep(_ from: String, _ to: String) {
        italian[from] = to
        let all = italian
        Task.detached(priority: .utility) { if let d = try? JSONEncoder().encode(all) { try? d.write(to: TrackNotes.file("note-it.json"), options: .atomic) } }
    }

    #if DEBUG
    /// Solo per le schermate di prova: nota inventata.
    func sample(_ s: Song) {
        let t = "OG Filename: prova 1\nTrack 1 on the test album. Previewed in a live stream. This leaked later."
        use([TrackRow(k: [Periods.key(s.title)], v: "", e: "2 Alivë", r: false, s: s.duration, t: t)])
        italian[NotesData.story(t).text] = "Traccia 1 dell'album di prova. Fatta sentire in diretta."
    }
    #endif
}

/// Sotto ai crediti: la storia della canzone.
struct NotesView: View {
    let song: Song
    @ObservedObject private var notes = TrackNotes.shared
    @State private var original = false

    var body: some View {
        let row = notes.find(song), story = row.map { NotesData.story($0.t) }, text = story?.text ?? ""
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Note").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if !text.isEmpty, notes.italian[text] != nil { Button(original ? "Italiano" : "Originale") { original.toggle() }.font(.footnote).frame(minHeight: 44) }
            }
            if let e = row?.e ?? song.era { line("Fatta nel periodo", e) }
            if let f = story?.file { line("Nome del file originale", f) }
            if !text.isEmpty {
                Text(original ? text : notes.italian[text] ?? text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Text(notes.italian[text] != nil && !original ? "Dal Yeat Tracker, tradotto dall'iPhone" : "Dal Yeat Tracker").font(.caption).foregroundStyle(.secondary)
            } else if notes.loading { ProgressView().accessibilityLabel("Cerco le note") } else {
                Text(notes.ready ? "Nessuna nota per questa versione" : "La prima volta serve internet, poi le note restano sul telefono").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .modifier(NoteTranslation(text: notes.italian[text] == nil ? text : ""))
        .task { await notes.open() }
        .onChange(of: song.id) { _ in original = false }
    }

    private func line(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.caption).foregroundStyle(.secondary)
            Text(v).textSelection(.enabled)
        }.accessibilityElement(children: .combine)
    }
}

private struct NoteTranslation: ViewModifier {
    let text: String
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *) { content.modifier(NoteTranslator(text: text)) } else { content }
    }
}

@available(iOS 18.0, *)
private struct NoteTranslator: ViewModifier {
    let text: String
    @State private var ask = false
    @State private var config: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .task(id: text) {
                ask = false
                guard !text.isEmpty else { return }
                // Da sola solo se le lingue ci sono gia': altrimenti iOS chiederebbe di scaricarle a ogni canzone.
                let s = await LanguageAvailability().status(from: Locale.Language(identifier: "en"), to: Locale.Language(identifier: "it"))
                guard !Task.isCancelled else { return }
                if s == .installed { start() } else { ask = s == .supported }
            }
            .overlay(alignment: .topTrailing) {
                if ask, !text.isEmpty { Button("Traduci") { start() }.font(.footnote).frame(minHeight: 44).padding(.trailing, 20).padding(.top, 14) }
            }
            .translationTask(config) { session in
                let t = text
                guard !t.isEmpty, let r = try? await session.translate(t) else { return }
                await TrackNotes.shared.keep(t, r.targetText)
            }
    }

    private func start() {
        guard !text.isEmpty else { return }
        if config == nil { config = .init(source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "it")) } else { config?.invalidate() }
    }
}
