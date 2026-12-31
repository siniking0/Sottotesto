import SwiftUI

/// Correzioni scaricate da GitHub (online/correzioni.json) e salvate sul telefono: valgono anche senza rete.
/// Le canzoni si indicano con il nome del file. I testi non sono nel file: c'e' solo quale scheda di LRCLIB usare e di quanto spostarla.
struct Fixes: Codable, Sendable {
    struct Song: Codable, Sendable {
        var kind: String?      // "r" Released, "u" Unreleased
        var title: String?
        var disc: String?
        var track: Int?
        var lrclib: Int?       // scheda di testo da scaricare
        var shift: Double?     // secondi da aggiungere ai tempi
    }
    var v = 0
    var date = ""
    var note = ""
    var songs: [String: Song] = [:]
    /// Che tipo sono le canzoni secondo i fan: tipo -> titoli.
    var aria: [String: [String]]?

    static func parse(_ d: Data) -> Fixes? { try? JSONDecoder().decode(Fixes.self, from: d) }
    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("correzioni.json")
    }
    static func load() -> Fixes { (try? Data(contentsOf: file)).flatMap { parse($0) } ?? Fixes() }
    static func key(_ id: String) -> String { Library.plain((id as NSString).lastPathComponent) }

    /// Le chiavi si confrontano senza differenze di maiuscole e accenti composti.
    func ready() -> Fixes {
        var f = self
        f.songs = Dictionary(songs.map { (Library.plain($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })
        return f
    }

    static func download() async throws -> Fixes {
        var r = URLRequest(url: URL(string: "https://raw.githubusercontent.com/siniking0/Sottotesto/main/online/correzioni.json")!)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.timeoutInterval = 20
        let (d, a) = try await URLSession.shared.data(for: r)
        guard (a as? HTTPURLResponse)?.statusCode == 200, let f = parse(d) else { throw URLError(.badServerResponse) }
        try d.write(to: file, options: .atomic)
        return f.ready()
    }
}

/// Testi scritti o salvati a mano: le correzioni online non li toccano mai.
enum HandMade {
    static var ids: Set<String> { Set(UserDefaults.standard.stringArray(forKey: "testiMiei") ?? []) }
    static func add(_ id: String) { UserDefaults.standard.set(Array(ids.union([Fixes.key(id)])), forKey: "testiMiei") }
}

struct FixesSection: View {
    @EnvironmentObject var library: Library
    @State private var working = false

    var body: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(library.fixes.v > 0 ? "Correzione \(library.fixes.v)" : "Nessuna correzione")
                    if !library.fixes.date.isEmpty { Text(library.fixes.date).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if working { ProgressView() } else {
                    Button("Controlla") { Task { working = true; await library.updateFixes(force: true); working = false } }.glassButton()
                }
            }
            if !library.fixesNote.isEmpty { Text(library.fixesNote).font(.caption).foregroundStyle(.secondary) }
        } header: { Text("Correzioni online") } footer: {
            Text(library.fixes.note.isEmpty ? "Arrivano da sole quando apri l'app con la rete e restano salvate anche offline." : library.fixes.note)
        }
    }
}
