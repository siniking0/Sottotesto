import SwiftUI
import UniformTypeIdentifiers

/// Copia di sicurezza di tutto quello che hai fatto nell'app. I file audio non ci sono: quelli stanno sul PC.
enum Backup {
    struct Pack: Codable { var version = 1; var date = Date(); var defaults: Data; var files: [String: Data] }
    enum Problem: Error { case wrong }

    private static let keys = ["preferiti", "spostamenti", "versioneScelta", "testiMiei", "testiCorretti", "testiCercati", "colore", "coloreMio", "coloreEra", "coloreEraBase",
                               "fotoEre", "playlist", "ultimiAscolti", "ordineAlbum", "misuraAlbum", "tieniVersioni", "raggruppaVersioni", "testoItaliano", "viaggioDa", "viaggioSolo", "viaggioOrdine", "copertinaTesto", "segni", "testiTempo"]
    /// Aggiunte dopo: una copia vecchia non le contiene, e ripristinandola non si devono perdere.
    private static let later: Set<String> = ["rigaLettore", "ripeti", "tempoMio"]
    /// Il tipo scelto a mano per ogni playlist.
    private static func isLater(_ k: String) -> Bool { later.contains(k) || k.hasPrefix("aria-") }
    private static let folders = ["Testi", "Copertine", "Foto ere", "Italiano"]
    static let fileName = "UNR copia di sicurezza.unr"
    private static var base: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }

    static func make() throws -> Data {
        var all = UserDefaults.standard.dictionaryRepresentation().filter { keys.contains($0.key) || isLater($0.key) }
        // Anche vuoto: ripristinando, i ritocchi fatti dopo non restano su testi diversi.
        if all["tempoMio"] == nil { all["tempoMio"] = [String: Double]() }
        var files: [String: Data] = [:]
        for f in folders {
            for n in (try? FileManager.default.contentsOfDirectory(atPath: base.appendingPathComponent(f).path)) ?? [] {
                if let d = try? Data(contentsOf: base.appendingPathComponent(f).appendingPathComponent(n)) { files[f + "/" + n] = d }
            }
        }
        if let d = try? Data(contentsOf: base.appendingPathComponent("ascolti.json")) { files["ascolti.json"] = d }
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        return try e.encode(Pack(defaults: PropertyListSerialization.data(fromPropertyList: all, format: .binary, options: 0), files: files))
    }

    static func open(_ d: Data) throws -> Pack {
        guard let p = try? PropertyListDecoder().decode(Pack.self, from: d), p.version == 1 else { throw Problem.wrong }
        return p
    }

    /// Prima di ripristinare tiene da parte com'era adesso.
    static func restore(_ p: Pack) throws {
        guard let all = try PropertyListSerialization.propertyList(from: p.defaults, format: nil) as? [String: Any] else { throw Problem.wrong }
        try make().write(to: base.appendingPathComponent("Prima del ripristino.unr"), options: .atomic)
        for k in keys { if let v = all[k] { UserDefaults.standard.set(v, forKey: k) } else { UserDefaults.standard.removeObject(forKey: k) } }
        for (k, v) in all where isLater(k) { UserDefaults.standard.set(v, forKey: k) }
        for (n, d) in p.files {
            let parts = n.split(separator: "/").map(String.init)
            // Solo le cartelle previste: un file rovinato non puo' scrivere altrove.
            guard n == "ascolti.json" || parts.count == 2 && folders.contains(parts[0]) && !parts[1].hasPrefix(".") else { continue }
            let u = parts.reduce(base) { $0.appendingPathComponent($1) }
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try d.write(to: u, options: .atomic)
        }
    }

    struct Doc: FileDocument {
        static var readableContentTypes: [UTType] { [.data] }
        let data: Data
        init(_ d: Data) { data = d }
        init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
        func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
    }
}

extension CloudFolder {
    /// Una volta al giorno, nella cartella collegata.
    func autoBackup() async {
        let last = UserDefaults.standard.double(forKey: "ultimaCopia"), now = Date().timeIntervalSince1970
        guard linked, now - last > 86400, let mark = UserDefaults.standard.data(forKey: "cartella") else { return }
        let ok = await Task.detached(priority: .utility) { () -> Bool in
            var stale = false
            guard let dir = try? URL(resolvingBookmarkData: mark, bookmarkDataIsStale: &stale), let d = try? Backup.make() else { return false }
            let access = dir.startAccessingSecurityScopedResource()
            defer { if access { dir.stopAccessingSecurityScopedResource() } }
            var done = false, error: NSError?
            NSFileCoordinator().coordinate(writingItemAt: dir.appendingPathComponent(Backup.fileName), options: .forReplacing, error: &error) { u in done = (try? d.write(to: u, options: .atomic)) != nil }
            return done && error == nil
        }.value
        if ok { UserDefaults.standard.set(now, forKey: "ultimaCopia") }
    }
}

struct BackupSection: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var cloud: CloudFolder
    @AppStorage("ultimaCopia") private var last = 0.0
    @State private var doc: Backup.Doc?
    @State private var saving = false
    @State private var picking = false
    @State private var found: Backup.Pack?
    @State private var note = ""
    @State private var working = false

    var body: some View {
        Section {
            Button {
                working = true
                Task {
                    let d = await Task.detached { try? Backup.make() }.value
                    working = false
                    if let d { doc = Backup.Doc(d); saving = true } else { note = "Non riesco a preparare la copia." }
                }
            } label: { HStack { Text("Salva una copia"); Spacer(); if working { ProgressView() } } }.disabled(working)
            .fileExporter(isPresented: $saving, document: doc, contentType: .data, defaultFilename: Backup.fileName) { r in
                if case .success = r { last = Date().timeIntervalSince1970; note = "Copia salvata." } else { note = "Copia non salvata." }
                doc = nil
            }
            Button("Ripristina da una copia") { picking = true }.disabled(working || library.busy)
                .fileImporter(isPresented: $picking, allowedContentTypes: [.data, .item]) { r in
                    guard case .success(let u) = r else { return }
                    let access = u.startAccessingSecurityScopedResource()
                    defer { if access { u.stopAccessingSecurityScopedResource() } }
                    if let d = try? Data(contentsOf: u), let p = try? Backup.open(d) { found = p } else { note = "Questo file non è una copia di UNR." }
                }
            if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
        } header: { Text("Copia di sicurezza") } footer: {
            Text(info)
        }
        .alert("Ripristinare la copia?", isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }), presenting: found) { p in
            Button("Ripristina", role: .destructive) { Task { await bring(p) } }
            Button("Annulla", role: .cancel) {}
        } message: { p in Text(warning(p)) }
    }

    private var info: String {
        var t = "Contiene preferiti, playlist, ascolti, testi, traduzioni, copertine, foto delle ere e canzoni spostate. Non contiene la musica. "
        t += cloud.linked ? "Una copia va da sola ogni giorno nella cartella collegata." : "Salvala su iCloud Drive. Se colleghi una cartella, si fa da sola ogni giorno."
        if last > 0 { t += " Ultima: " + BackupSection.day(Date(timeIntervalSince1970: last), "d MMMM, HH:mm") + "." }
        return t
    }

    private func warning(_ p: Backup.Pack) -> String {
        "Copia del " + BackupSection.day(p.date, "d MMMM yyyy") + ". Preferiti, playlist, ascolti e scelte di adesso vengono sostituiti. La musica non cambia."
    }

    private static func day(_ d: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.dateFormat = format
        return f.string(from: d)
    }

    private func bring(_ p: Backup.Pack) async {
        working = true
        defer { working = false }
        LyricsHunt.shared.pause()
        guard await TempoHunt.shared.pause() else { note = "Sto ancora mettendo a tempo un testo: riprova tra poco."; return }
        do {
            player.stats.close(now: true)
            try Backup.restore(p)
            TempoHunt.shared.reload()
            player.stats.reload()
            player.reloadRepeat()
            Playlists.shared.reload(); Energy.shared.reloadMarks()
            EraPhotos.shared.reload()
            theme.reload()
            await library.reloadAll()
            note = "Copia ripristinata."
        } catch { note = "Non riesco a ripristinare: non è cambiato niente." }
    }
}
