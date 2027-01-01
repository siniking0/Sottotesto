import Foundation
import SwiftUI

struct Song: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var size: Int
    var modified: Double
    var lyrics: Int        // 0 nessuno, 1 semplice, 2 a tempo
    var fingerprint: String
    var home: String? = nil   // album di partenza, se spostata a mano
    var period: String? = nil // gruppo largo
    var era: String? = nil
    var made: String? = nil
    var order: Int? = nil
    var released: Bool? = nil
    var check: String? = nil
    var names: [String]? = nil
    var kind: String? = nil    // "u" inedita, "r" pubblicata, "x" extra a pagamento, "?" coincide con tutte e due
    var disc: String? = nil    // disco o gruppo tra le pubblicate
    var track: Int? = nil
    var prod: String? = nil
    var writers: [String]? = nil
    var outWriters: [String]? = nil // autori della versione uscita
    var badge: String? = nil        // sigla: dove si trova, se non e' in streaming ufficiale

    /// Disco, traccia e titolo per le canzoni della cartella "UNR Released": "2 Alivë/01 Poppin.mp3".
    var official: (disc: String, track: Int, title: String)? { Library.official(id) }

    /// Released vuol dire una cosa sola: e' nel catalogo ufficiale in streaming. Tutto il resto e' Unreleased.
    var isReleased: Bool { kind == "r" }
    /// Uscita solo nelle edizioni a pagamento (CD, vinile, digitale): sta negli Extra del suo album.
    var isExtra: Bool { kind == "x" }
    /// Uscita, ma fuori dallo streaming ufficiale: resta tra le Unreleased e compare anche in Esclusive.
    var isExclusive: Bool { kind == "u" && !(badge ?? "").isEmpty }
    var isUnreleased: Bool { kind != "r" && kind != "x" }

    var group: String { period ?? album }

    var url: URL { Library.root.appendingPathComponent(id) }
}

struct Album: Identifiable {
    let name: String
    let songs: [Song]
    var id: String { name }
}

struct SongGroup: Identifiable {
    let id: String
    let reason: String
    let songs: [Song]
}

@MainActor
final class Library: ObservableObject {
    @Published private(set) var songs: [Song] = [] { didSet { kin = nil; ranks = [:]; heads = nil; lost = nil } }
    private var kin: Families?
    private var ranks: [String: (Int, Int, Int)] = [:]
    private var heads: [Song]?
    private var lost: [(Scrapped, [Song])]?
    /// Gli album mai usciti di cui hai qualcosa: si ricalcolano solo quando cambia la raccolta.
    var neverOut: [(Scrapped, [Song])] {
        if let l = lost { return l }
        let l = Scrapped.all.map { a in (a, songs.filter { a.has($0) }) }.filter { !$0.1.isEmpty }
        lost = l
        return l
    }

    /// Posto della canzone tra le sue versioni: le espressioni regolari si fanno una volta sola.
    func rank(_ s: Song) -> (Int, Int, Int) {
        if let r = ranks[s.id] { return r }
        let r = s.versionRank
        ranks[s.id] = r
        return r
    }

    /// Tutta la raccolta, una riga per canzone.
    var headSongs: [Song] {
        guard UserDefaults.standard.object(forKey: "raggruppaVersioni") as? Bool ?? true else { return songs }
        if let h = heads { return h }
        let h = grouped(versionsOf: songs)
        heads = h
        return h
    }

    /// Versioni della stessa canzone: si ricalcola solo quando cambia la raccolta.
    var families: Families {
        if let k = kin { return k }
        let k = Families(songs)
        kin = k
        return k
    }
    @Published private(set) var status = ""
    @Published private(set) var busy = false
    @Published private(set) var coverVersion = 0
    @Published private(set) var periods = Periods.empty
    @Published private(set) var importNote = ""
    @Published private(set) var fixes = Fixes.load().ready()
    @Published private(set) var fixesNote = ""
    @Published var favorites: Set<String> = [] {
        didSet { UserDefaults.standard.set(Array(favorites), forKey: "preferiti") }
    }

    nonisolated static var root: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    nonisolated static let audio: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "aif", "aiff"]

    private var cacheFile: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("libreria.json")
    }

    /// L'elenco gia' salvato: serve ai widget, quando l'app riparte in sfondo.
    nonisolated static func cached() -> [Song] {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("libreria.json")
        return (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode([Song].self, from: $0) } ?? []
    }

    /// Una riga per canzone anche senza la raccolta aperta: serve ai widget.
    static func heads(_ list: [Song]) -> [Song] {
        guard UserDefaults.standard.object(forKey: "raggruppaVersioni") as? Bool ?? true else { return list }
        let f = Families(list)
        var best: [String: ((Int, Int, Int), String)] = [:]
        for s in list {
            let k = f.of[s.id] ?? s.id, r = s.versionRank
            if let b = best[k], b.0 <= r { continue }
            best[k] = (r, s.id)
        }
        return list.filter { $0.isReleased || best[f.of[$0.id] ?? $0.id]?.1 == $0.id }
    }

    init() {
        favorites = Set(UserDefaults.standard.stringArray(forKey: "preferiti") ?? [])
        if let d = try? Data(contentsOf: cacheFile), let s = try? JSONDecoder().decode([Song].self, from: d) { songs = Library.sorted(s) }
    }

    /// Pochi gruppi larghi, in ordine di tempo; poi gli album creati a mano; "Altre" in fondo.
    var albums: [Album] { grouped(songs) }
    var unreleased: [Album] { grouped(songs.filter { $0.isUnreleased }) }

    private func grouped(_ songs: [Song]) -> [Album] {
        func rank(_ n: String) -> Int { n == "Altre" ? 9999 : (periods.position(n) ?? 999) }
        return Dictionary(grouping: songs, by: { $0.group })
            .map { Album(name: $0.key, songs: $0.value) }
            .sorted { a, b in
                let x = rank(a.name), y = rank(b.name)
                return x == y ? a.name.localizedStandardCompare(b.name) == .orderedAscending : x < y
            }
    }

    func arrange(force: Bool = false) async {
        if periods.entries.isEmpty { periods = await Task.detached(priority: .userInitiated) { Periods.load() }.value }
        let p = periods
        // Si ricalcola tutto con un elenco nuovo, con una versione nuova dell'app o se arriva l'elenco dal PC.
        let app = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let all = force || UserDefaults.standard.integer(forKey: "versionePeriodi") != p.version
            || UserDefaults.standard.string(forKey: "versioneRiordino") != app
            || Library.marks().stamp != UserDefaults.standard.double(forKey: "segnateLette")
        let todo = songs.filter { all || $0.period == nil || $0.kind == nil }
        guard !todo.isEmpty else { return }
        let choices = kindChoices
        let marks = Library.marks()
        let marked2 = marks.names
        let fix = fixes.songs
        UserDefaults.standard.set(marks.stamp, forKey: "segnateLette")
        let places = await Task.detached(priority: .userInitiated) { () -> [String: Song] in
            var out: [String: Song] = [:]
            for s in todo {
                var s = s
                var file = ((s.id as NSString).lastPathComponent as NSString).deletingPathExtension
                var o = s.official
                // Arrivata senza le sue cartelle: "01 EARNËD IT" si riconosce da numero, titolo e durata.
                if o == nil, let cut = file.range(of: "^\\d{2} ", options: .regularExpression), let nn = Int(file[cut].dropLast()) {
                    let name = String(file[cut.upperBound...]).replacingOccurrences(of: " \\(\\d\\)$", with: "", options: .regularExpression)
                    if let e = p.release(title: name, file: name, duration: s.duration), let d = e.x, let t = e.tr, t > 0, t % 100 == nn {
                        o = (d, t, name)
                        s.title = name
                        file = name
                    }
                }
                var n = s
                let x = p.place(title: s.title, file: file, duration: s.duration, album: s.album)
                n.period = x?.period ?? (s.home != nil ? s.album : "Altre")
                n.era = x?.era
                n.made = x?.date
                n.order = x?.order
                n.released = x?.released
                n.check = x?.check
                n.names = x?.names
                n.prod = x?.prod
                n.writers = x?.writers
                let r = p.release(title: s.title, file: file, duration: s.duration)
                let label = (s.title + " " + file).lowercased()
                // Una versione scritta nel nome ([V2], leak, demo) vuol dire inedita.
                let marked = Periods.versionTag(s.title + " " + file) != nil
                    || label.range(of: "\\b(leak|leaked|unreleased|snippet|demo|og)\\b", options: .regularExpression) != nil
                n.kind = r == nil || Library.altered(label) ? "u" : (marked && !(x?.released == true && r?.v == Periods.versionTag(s.title + " " + file)) ? "u" : (x?.released == true ? "r" : "?"))
                let known = marked2.contains(Library.plain((s.id as NSString).lastPathComponent))
                if known { n.kind = "r" }
                let mine = choices[Library.moveKey(s)]
                if let mine, r != nil || known { n.kind = mine == "x" ? "r" : mine }
                n.disc = r?.x
                n.track = r?.tr
                // Cartella preparata dal PC: disco e traccia sono gia' controllati.
                if let o {
                    n.kind = "r"
                    // Le deluxe stanno per conto loro anche se nella cartella sono dentro al disco.
                    n.disc = r?.x.map { $0.hasPrefix(o.disc + " (") ? $0 : o.disc } ?? o.disc
                    n.track = o.track > 0 ? (r?.x == n.disc ? r?.tr ?? o.track : p.trackNumber(o.disc, o.title) ?? o.track) : 0
                }
                var code = r?.st ?? ""
                if s.official != nil, let i = s.id.range(of: "UNR Released/"), let c = marks.codes[Library.plain(String(s.id[i.upperBound...]))], true {
                    // Il controllo fatto sul PC vale piu' della durata; solo NV lo corregge.
                    code = c.isEmpty && r?.st == "NV" ? "NV" : c
                } else if r == nil {
                    code = "?"
                    // Nella cartella giusta e con la durata quasi uguale (fino a 4 secondi): e' lei.
                    if let o, let t = p.trackNumber(o.disc, o.title), let len = p.discs.first(where: { $0.name == o.disc })?.tracks.first(where: { $0.id == t })?.seconds, abs(len - s.duration) <= 4 { code = "" }
                }
                let paid = ["CD", "DG"]
                if mine == "x", !paid.contains(code) { code = "CD" }
                if mine == "r", paid.contains(code) { code = "" }
                // Uscita solo altrove (SoundCloud, YouTube, CD...) o non trovata nel catalogo: resta tra le Unreleased, con la sua sigla.
                n.badge = n.kind == "r" && !code.isEmpty && code != "?" ? code : nil
                if paid.contains(code), n.kind == "r", n.disc != nil {
                    n.kind = "x"
                    if !p.discs.contains(where: { $0.name == n.disc }) { n.disc = n.disc == "Collaborazioni" ? n.disc : "Singoli" }
                } else if !code.isEmpty {
                    n.kind = "u"
                    n.disc = nil
                    n.track = nil
                } else if ["SoundCloud e altro", "Da controllare"].contains(n.disc ?? "") { n.disc = "Singoli" }
                // Le correzioni online valgono piu' di tutto, tranne che della scelta fatta a mano.
                if let f = fix[Fixes.key(s.id)] {
                    if let t = f.title { n.title = t }
                    if let k = f.kind, choices[Library.moveKey(s)] == nil {
                        n.kind = k
                        if k == "r" { n.badge = nil; n.disc = f.disc ?? n.disc ?? r?.x ?? "Singoli"; n.track = f.track ?? n.track ?? r?.tr }
                        else if k == "x" { n.badge = n.badge ?? "CD"; n.disc = f.disc ?? n.disc ?? r?.x ?? "Singoli" }
                        else { n.disc = nil; n.track = nil }
                    }
                }
                if n.kind == "r" || n.kind == "x", let r { n.prod = r.p ?? n.prod; n.writers = r.w; n.made = r.d.isEmpty ? n.made : r.d; n.released = true }
                n.outWriters = n.writers == nil ? p.releasedWriters(title: s.title, file: file) : nil
                out[s.id] = n
            }
            return out
        }.value
        songs = songs.map { s in
            guard let n = places[s.id], n.album == s.album else { return s }
            var m = s
            m.period = n.period; m.era = n.era; m.made = n.made; m.order = n.order
            m.released = n.released; m.check = n.check; m.names = n.names
            m.kind = n.kind; m.disc = n.disc; m.track = n.track
            m.prod = n.prod; m.writers = n.writers; m.outWriters = n.outWriters
            m.badge = n.badge
            m.title = n.title
            return m
        }
        // Tra le Released una sola canzone per nome: quella piu' vicina all'uscita originale. Le altre tornano tra le Unreleased.
        var length: [String: Double] = [:]
        for d in p.discs { for t in d.tracks { length[d.name + "|\(t.id)"] = t.seconds } }
        func name(_ s: Song) -> String { TextTools.key(TextTools.cleanTitle(s.title)) }
        func slot(_ s: Song) -> String { (s.disc ?? "") + "|" + ((s.track ?? 0) > 0 ? "\(s.track!)" : name(s)) }
        func rank(_ s: Song) -> (Int, Int, Int, Double, Int, Int) {
            let mine = choices[Library.moveKey(s)] == "r" ? 0 : 1
            let checked = s.official != nil ? 0 : marked2.contains(Library.plain((s.id as NSString).lastPathComponent)) ? 1 : 2
            let far = length[slot(s)].map { $0 > 0 ? (abs($0 - s.duration) * 2).rounded() : 0 } ?? 0
            return (mine, checked, 0, far, -s.lyrics, -s.size)
        }
        let out = songs.filter { $0.isReleased }.sorted { a, b in
            let x = rank(a), y = rank(b)
            return x == y ? a.id < b.id : x < y
        }
        var taken = Set<String>()
        var tracks: [String: [Double]] = [:]
        var extra = Set<String>()
        for s in out where (s.track ?? 0) > 0 {
            if taken.insert(slot(s)).inserted { tracks[name(s), default: []].append(s.duration) } else { extra.insert(s.id) }
        }
        for s in out where (s.track ?? 0) == 0 {
            let twin = (tracks[name(s)] ?? []).contains { abs($0 - s.duration) <= 6 }
            if twin || !taken.insert(slot(s)).inserted { extra.insert(s.id) }
        }
        // Anche tra gli Extra una sola copia per canzone: la prima e' quella controllata sul PC.
        var paidTaken = Set<String>()
        for s in songs.filter({ $0.isExtra }).sorted(by: { a, b in
            let x = (a.official == nil ? 1 : 0, -a.lyrics, -a.size), y = (b.official == nil ? 1 : 0, -b.lyrics, -b.size)
            return x == y ? a.id < b.id : x < y
        }) where !paidTaken.insert((s.disc ?? "") + "|" + name(s)).inserted { extra.insert(s.id) }
        if !extra.isEmpty {
            songs = songs.map { s in
                guard extra.contains(s.id) else { return s }
                var m = s
                m.kind = "u"
                m.badge = nil
                return m
            }
        }
        UserDefaults.standard.set(p.version, forKey: "versionePeriodi")
        UserDefaults.standard.set(app, forKey: "versioneRiordino")
        store()
    }

    /// Scarica le correzioni e le applica: niente versione nuova, niente cavo.
    func updateFixes(force: Bool = false) async {
        let last = UserDefaults.standard.double(forKey: "correzioniLette"), now = Date().timeIntervalSince1970
        guard !busy, force || now - last > 900 else { return }
        do {
            let f = try await Fixes.download()
            UserDefaults.standard.set(now, forKey: "correzioniLette")
            if f.v != fixes.v {
                fixes = f
                _ = try? await updatePeriods()
                await arrange(force: true)
                fixesNote = "Correzione \(f.v) applicata."
            } else {
                if force { _ = try? await updatePeriods() }
                fixesNote = force ? "Hai già l'ultima." : ""
            }
            await fixLyrics()
        } catch { if force { fixesNote = "Senza rete: restano quelle salvate." } }
    }

    /// Scarica da LRCLIB i testi indicati nelle correzioni e li salva sul telefono.
    private func fixLyrics() async {
        var done = UserDefaults.standard.dictionary(forKey: "testiCorretti") as? [String: Int] ?? [:]
        let mine = HandMade.ids
        for s in songs {
            let k = Fixes.key(s.id)
            guard let n = fixes.songs[k]?.lrclib, done[s.id] != n, !mine.contains(k) else { continue }
            guard let t = try? await OnlineLyrics.record(n), !t.isEmpty else { continue }
            try? setLyrics(t, for: s)
            done[s.id] = n
            UserDefaults.standard.set(done, forKey: "testiCorretti")
        }
    }

    func updatePeriods() async throws -> Bool {
        let p = try await Periods.download()
        guard p.version > periods.version else { return false }
        periods = p
        await arrange(force: true)
        return true
    }

    /// Ordine alfabetico che ignora emoji e simboli iniziali; i titoli senza lettere vanno in fondo.
    nonisolated static func sorted(_ list: [Song]) -> [Song] {
        list.map { s -> (key: String, song: Song) in
            (s.title.replacingOccurrences(of: "^[^\\p{L}\\p{N}]+", with: "", options: .regularExpression), s)
        }
        .sorted { a, b in
            if a.key.isEmpty != b.key.isEmpty { return b.key.isEmpty }
            let r = a.key.localizedStandardCompare(b.key)
            return r == .orderedSame ? a.song.id < b.song.id : r == .orderedAscending
        }
        .map { $0.song }
    }

    // Gli spostamenti sono legati a nome e dimensione del file: valgono anche se la musica viene ricopiata.
    nonisolated static func plain(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }

    nonisolated static func official(_ id: String) -> (disc: String, track: Int, title: String)? {
        let parts = id.precomposedStringWithCanonicalMapping.split(separator: "/").map(String.init)
        // Il telefono puo' rinominare la cartella in "UNR Released 2".
        guard let i = parts.firstIndex(where: { $0.hasPrefix("UNR Released") }), parts.count == i + 3 else { return nil }
        // "05 COMË N GO (2)": il numero lo aggiunge il telefono quando il nome c'e' gia'.
        let file = (parts[i + 2] as NSString).deletingPathExtension.replacingOccurrences(of: " \\(\\d\\)$", with: "", options: .regularExpression)
        guard let r = file.range(of: "^\\d{2} ", options: .regularExpression), !["Singoli", "Collaborazioni", "SoundCloud e altro", "Da controllare"].contains(parts[i + 1]) else { return (parts[i + 1], 0, file) }
        return (parts[i + 1], Int(file[r].dropLast()) ?? 0, String(file[r.upperBound...]))
    }

    /// "_released.txt" arriva dal PC: canzoni che erano gia' nella raccolta e sono identiche alla versione uscita.
    /// "_sigle.txt": disco/file|sigla, gia' controllata sul PC.
    nonisolated static func marks() -> (names: Set<String>, codes: [String: String], stamp: Double) {
        var codes: [String: String] = [:]
        for f in ["UNR Released/_sigle.txt", "Da iCloud/UNR Released/_sigle.txt", "_sigle.txt"] {
            guard let t = try? String(contentsOf: root.appendingPathComponent(f), encoding: .utf8) else { continue }
            for l in t.components(separatedBy: .newlines) {
                let x = l.components(separatedBy: "|")
                if x.count == 2 { codes[plain(x[0])] = x[1].trimmingCharacters(in: .whitespaces) }
            }
            break
        }
        for f in ["UNR Released/_released.txt", "Da iCloud/UNR Released/_released.txt", "_released.txt"] {
            let u = root.appendingPathComponent(f)
            guard let t = try? String(contentsOf: u, encoding: .utf8) else { continue }
            let d = (try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 1
            return (Set(t.components(separatedBy: .newlines).map { plain($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }), codes, d)
        }
        return ([], codes, 0)
    }

    /// Versioni modificate da altri: mai tra le Released, anche se titolo e durata coincidono.
    nonisolated static func altered(_ label: String) -> Bool {
        label.range(of: "bass ?boost|boosted|slowed|sped ?up|speed ?up|nightcore|reverb|8d audio|mashup|extended|snippet|pitch(ed)?\\b|muffled|reprod|type beat|karaoke|chopped|screwed|\\bedit\\b|carti remix", options: [.regularExpression, .caseInsensitive]) != nil
    }

    nonisolated static func moveKey(_ s: Song) -> String { (s.id as NSString).lastPathComponent + "|\(s.size)" }
    private var moves: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "spostamenti") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "spostamenti") }
    }

    /// Scelta a mano tra inedita e pubblicata: vale anche se la musica viene ricopiata.
    private var kindChoices: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "versioneScelta") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "versioneScelta") }
    }

    func setKind(_ list: [Song], _ kind: String) {
        var c = kindChoices
        for s in list { c[Library.moveKey(s)] = kind }
        kindChoices = c
        let ids = Set(list.map { $0.id })
        songs = songs.map { s in
            guard ids.contains(s.id) else { return s }
            var n = s
            n.kind = nil
            return n
        }
        store()
        Task { await arrange() }
    }

    func move(_ list: [AlbumMove]) {
        var m = moves
        var target: [String: String] = [:]
        for x in list { target[x.song.id] = x.album }
        songs = songs.map { s in
            guard let to = target[s.id] else { return s }
            var n = s
            let start = s.home ?? s.album
            n.album = to
            n.home = start == to ? nil : start
            n.period = nil
            m[Library.moveKey(s)] = start == to ? nil : to
            return n
        }
        moves = m
        store()
        Task { await arrange() }
    }

    func undoMoves() {
        songs = songs.map { s in
            guard let h = s.home else { return s }
            var n = s
            n.album = h
            n.home = nil
            n.period = nil
            return n
        }
        moves = [:]
        store()
        Task { await arrange() }
    }

    func forget(_ ids: Set<String>) {
        songs.removeAll { ids.contains($0.id) }
        store()
    }

    func coverChanged() { coverVersion += 1 }

    /// Dopo un ripristino: rilegge tutto da capo, file compresi.
    func reloadAll() async {
        for _ in 0..<240 where busy { try? await Task.sleep(nanoseconds: 500_000_000) }
        favorites = Set(UserDefaults.standard.stringArray(forKey: "preferiti") ?? [])
        UserDefaults.standard.removeObject(forKey: "versioneRiordino")
        try? FileManager.default.removeItem(at: cacheFile)
        songs = []
        Covers.forget()
        coverChanged()
        await refresh()
    }

    /// Copertine ufficiali: se ne arriva una nuova si aggiornano album, elenchi e colori.
    func updateCovers() async {
        if await OfficialCovers.fetch() { Covers.forget(); coverChanged() }
    }

    func album(_ name: String) -> Album { Album(name: name, songs: songs.filter { $0.group == name }) }

    /// Le canzoni di un disco pubblicato, in ordine di traccia.
    func released(_ disc: String) -> [Song] {
        songs.filter { $0.isReleased && $0.disc == disc }.sorted { ($0.track ?? 0, $0.title) < ($1.track ?? 0, $1.title) }
    }

    /// Le canzoni uscite solo nelle edizioni a pagamento di un disco.
    func extras(_ disc: String) -> [Song] {
        songs.filter { $0.isExtra && $0.disc == disc }.sorted { ($0.track ?? 0, $0.title) < ($1.track ?? 0, $1.title) }
    }

    func toggleFavorite(_ s: Song) {
        if favorites.contains(s.id) { favorites.remove(s.id) } else { favorites.insert(s.id) }
    }

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false; status = "" }
        status = "Cerco le canzoni..."
        let known = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let files = await Task.detached(priority: .userInitiated) { Library.listFiles() }.value
        var result: [Song] = []
        result.reserveCapacity(files.count)
        for (i, f) in files.enumerated() {
            if let old = known[f.id], old.size == f.size, old.modified == f.modified {
                result.append(old)
                continue
            }
            if i % 10 == 0 { status = "Leggo \(i + 1) di \(files.count)" }
            var fresh = await Library.read(f)
            if let to = moves[Library.moveKey(fresh)], to != fresh.album { fresh.home = fresh.album; fresh.album = to }
            result.append(fresh)
        }
        songs = Library.sorted(result)
        store()
        status = "Riordino..."
        await arrange()
    }

    struct FileEntry: Sendable {
        let id: String
        let size: Int
        let modified: Double
    }

    nonisolated static func listFiles() -> [FileEntry] {
        let base = root.resolvingSymlinksInPath()
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let e = FileManager.default.enumerator(at: base, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        var out: [FileEntry] = []
        for case let u as URL in e {
            guard audio.contains(u.pathExtension.lowercased()),
                  let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true, (v.fileSize ?? 0) > 0 else { continue }
            let path = u.resolvingSymlinksInPath().path
            guard path.hasPrefix(base.path + "/") else { continue }
            out.append(FileEntry(id: String(path.dropFirst(base.path.count + 1)), size: v.fileSize ?? 0,
                                 modified: v.contentModificationDate?.timeIntervalSince1970 ?? 0))
        }
        return out
    }

    nonisolated static func read(_ f: FileEntry) async -> Song {
        let url = root.appendingPathComponent(f.id)
        let tag = await TagReader.info(url)
        let doc = await LyricsStore.load(id: f.id, url: url)
        let folder = url.deletingLastPathComponent().lastPathComponent
        let parts = f.id.split(separator: "/")
        return Song(id: f.id,
                    title: official(f.id)?.title ?? (tag.title.isEmpty ? url.deletingPathExtension().lastPathComponent : tag.title),
                    artist: tag.artist.isEmpty ? "Yeat" : tag.artist,
                    album: official(f.id)?.disc ?? (!tag.album.isEmpty ? tag.album : (parts.count > 1 ? folder : "Altre")),
                    duration: tag.duration, size: f.size, modified: f.modified,
                    lyrics: doc.isEmpty ? 0 : (doc.isSynced ? 2 : 1), fingerprint: doc.fingerprint)
    }

    func setLyrics(_ text: String, for song: Song) throws {
        try LyricsStore.save(text, for: song.id)
        Nudge.set(song.id, 0) // testo nuovo, tempi nuovi
        if !text.hasPrefix(TempoHunt.tag) { TempoHunt.shared.reset(song.id) }
        guard let i = songs.firstIndex(where: { $0.id == song.id }) else { return }
        let d = LyricsDoc.parse(text)
        songs[i].lyrics = d.isEmpty ? 0 : (d.isSynced ? 2 : 1)
        songs[i].fingerprint = d.fingerprint
        store()
    }

    func delete(_ song: Song) {
        do { try FileManager.default.removeItem(at: song.url) } catch { return }
        LyricsStore.remove(song.id)
        favorites.remove(song.id)
        songs.removeAll { $0.id == song.id }
        store()
    }

    private func store() {
        if let d = try? JSONEncoder().encode(songs) { try? d.write(to: cacheFile, options: .atomic) }
    }

    /// Doppioni: stesso titolo e durata, oppure stesso testo e durata.
    func duplicates() -> [SongGroup] {
        var out: [SongGroup] = []
        var seen = Set<Set<String>>()
        func scan(_ dict: [String: [Song]], _ reason: String) {
            for (k, list) in dict where !k.isEmpty && list.count > 1 {
                let s = list.sorted { $0.duration < $1.duration }
                var run: [Song] = [s[0]]
                func close() {
                    let ids = Set(run.map { $0.id })
                    if run.count > 1, seen.insert(ids).inserted { out.append(SongGroup(id: reason + run[0].id, reason: reason, songs: run)) }
                }
                for x in s.dropFirst() {
                    if x.duration - run[run.count - 1].duration <= 1.5 { run.append(x) } else { close(); run = [x] }
                }
                close()
            }
        }
        scan(Dictionary(grouping: songs, by: { TextTools.key(TextTools.cleanTitle($0.title)) }), "Stesso titolo e durata")
        scan(Dictionary(grouping: songs, by: { $0.fingerprint }), "Stesso testo e durata")
        return out.sorted { $0.songs[0].title < $1.songs[0].title }
    }

    @discardableResult
    func importItems(_ urls: [URL]) async -> (copied: Int, skipped: Int, failed: Int)? {
        guard !busy else { return nil }
        busy = true
        importNote = ""
        status = "Preparo..."
        var copied = 0
        var skipped = 0
        var failed = 0
        for u in urls {
            let access = u.startAccessingSecurityScopedResource()
            let r = await Task.detached(priority: .userInitiated) {
                Library.copyIn(u) { done, total in
                    Task { @MainActor [weak self] in self?.status = "Copio \(done) di \(total)" }
                }
            }.value
            if access { u.stopAccessingSecurityScopedResource() }
            for c in r.changed { follow(c) }
            copied += r.copied
            skipped += r.skipped
            failed += r.failed
        }
        busy = false
        await refresh()
        importNote = "Aggiunte \(copied)" + (skipped > 0 ? ", già presenti \(skipped)" : "") + (failed > 0 ? ", non copiate \(failed)" : "")
        return (copied, skipped, failed)
    }

    /// Un file che c'era gia', sostituito o spostato durante l'importazione.
    struct Changed: Sendable { let from: String; let to: String; let fromSize: Int; let toSize: Int }

    /// Cuore, playlist, testo, segni e scelte fatte a mano seguono la canzone.
    private func follow(_ c: Changed) {
        func key(_ id: String, _ size: Int) -> String { (id as NSString).lastPathComponent + "|\(size)" }
        let old = key(c.from, c.fromSize), new = key(c.to, c.toSize)
        // Il file e' cambiato: se prima non si riusciva ad ascoltarlo, si riprova.
        TempoHunt.shared.retry(c.from)
        TempoHunt.shared.retry(c.to)
        if c.from != c.to {
            if favorites.contains(c.from) { favorites.insert(c.to); favorites.remove(c.from) }
            // Un testo scritto da te resta tuo: la ricerca online non lo tocca.
            if HandMade.ids.contains(Fixes.key(c.from)) { HandMade.add(c.to) }
            Player.shared.stats.follow(c.from, c.to)
            if LyricsStore.saved(c.to) == nil {
                let mine = LyricsStore.saved(c.from) != nil
                if let t = LyricsStore.saved(c.from), (try? LyricsStore.save(t, for: c.to)) != nil {
                    if let k = LyricsStore.kept(c.from) { LyricsStore.keep(k, for: c.to) }
                    LyricsStore.remove(c.from)
                }
                // Con il testo dentro la canzone vale solo se il file e' lo stesso: un altro file puo' avere un altro testo.
                if mine || c.fromSize == c.toSize {
                    TempoHunt.shared.follow(c.from, c.to)
                    Nudge.set(c.to, Nudge.of(c.from))
                } else { TempoHunt.shared.reset(c.from) }
                Nudge.set(c.from, 0)
            }
        }
        guard old != new else { return }
        Playlists.shared.replace(old, with: new)
        Energy.shared.replace(old, with: new)
        if let m = moves[old] { var all = moves; all[old] = nil; if all[new] == nil { all[new] = m }; moves = all }
        if let k = kindChoices[old] { var all = kindChoices; all[old] = nil; if all[new] == nil { all[new] = k }; kindChoices = all }
    }

    /// Copia solo quello che manca: un file già presente, anche in un'altra cartella, viene saltato.
    nonisolated private static func copyIn(_ source: URL, progress: @Sendable (Int, Int) -> Void) -> (copied: Int, skipped: Int, failed: Int, changed: [Changed]) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: source.path, isDirectory: &isDir) else { return (0, 0, 1, []) }

        var jobs: [(from: URL, to: URL)] = []
        let target = root.appendingPathComponent(source.lastPathComponent)
        if isDir.boolValue {
            let e = fm.enumerator(at: source, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])
            while let f = e?.nextObject() as? URL {
                let ext = f.pathExtension.lowercased()
                guard audio.contains(ext) || ext == "lrc" || f.lastPathComponent.hasPrefix("_") && ext == "txt" else { continue }
                let rel = f.pathComponents.dropFirst(source.pathComponents.count).joined(separator: "/")
                jobs.append((f, target.appendingPathComponent(rel)))
            }
        } else {
            jobs.append((source, target))
        }

        func size(_ u: URL) -> Int { (try? fm.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0 }
        // Indice dell'audio già presente: titolo, copertina e testo non contano.
        var bySpan: [UInt64: [(url: URL, span: AudioData.Span)]] = [:]
        for f in listFiles() {
            let u = root.appendingPathComponent(f.id)
            if let sp = AudioData.span(u) { bySpan[sp.length, default: []].append((u, sp)) }
        }
        var hashes: [String: String] = [:]
        func hash(_ u: URL, _ sp: AudioData.Span) -> String? {
            if let h = hashes[u.path] { return h }
            let h = AudioData.hash(u, sp)
            hashes[u.path] = h
            return h
        }

        var copied = 0
        var skipped = 0
        var failed = 0
        var changed: [Changed] = []
        for (i, j) in jobs.enumerated() {
            if i % 10 == 0 { progress(i + 1, jobs.count) }
            let isSong = audio.contains(j.from.pathExtension.lowercased())
            let n = size(j.from)
            let span = isSong ? AudioData.span(j.from) : nil
            if let span, let near = bySpan[span.length], let mine = AudioData.hash(j.from, span),
               let old = near.first(where: { hash($0.url, $0.span) == mine }) {
                let was = size(old.url)
                var now = old.url
                // Stesso audio: se il file nuovo ha più dati (di solito il testo) prende il posto del vecchio.
                if n > size(old.url) {
                    let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + old.url.pathExtension)
                    if (try? fm.copyItem(at: j.from, to: temp)) != nil { _ = try? fm.replaceItemAt(old.url, withItemAt: temp) }
                }
                // C'era gia' ma fuori posto: va nella cartella del suo album.
                let base = root.resolvingSymlinksInPath().path + "/"
                func id(_ u: URL) -> String { u.resolvingSymlinksInPath().path.replacingOccurrences(of: base, with: "") }
                if official(id(old.url)) == nil, official(j.to.path.replacingOccurrences(of: root.path + "/", with: "")) != nil, !fm.fileExists(atPath: j.to.path) {
                    try? fm.createDirectory(at: j.to.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let from = id(old.url)
                    if (try? fm.moveItem(at: old.url, to: j.to)) != nil {
                        now = j.to
                        changed.append(Changed(from: from, to: id(j.to), fromSize: was, toSize: size(j.to)))
                    }
                }
                if now == old.url, size(now) != was { changed.append(Changed(from: id(now), to: id(now), fromSize: was, toSize: size(now))) }
                skipped += 1
                continue
            }
            var to = j.to
            if fm.fileExists(atPath: to.path) {
                // Stesso nome ma contenuto diverso: si tengono entrambe.
                if !isSong {
                    if j.from.pathExtension == "txt" { _ = try? fm.removeItem(at: to) } else { continue }
                }
                let base = to.deletingPathExtension().lastPathComponent
                let ext = to.pathExtension
                var k = 2
                while isSong && fm.fileExists(atPath: to.path) {
                    to = j.to.deletingLastPathComponent().appendingPathComponent("\(base) (\(k)).\(ext)")
                    k += 1
                }
            }
            do {
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: j.from, to: to)
                if isSong { copied += 1 }
                if let span { bySpan[span.length, default: []].append((to, span)) }
            } catch {
                if isSong { failed += 1 }
            }
        }
        return (copied, skipped, failed, changed)
    }
}
