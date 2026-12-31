import SwiftUI

/// Playlist fatte da te. Le canzoni si riconoscono da nome e dimensione del file: restano anche se cambiano cartella.
@MainActor
final class Playlists: ObservableObject {
    static let shared = Playlists()
    struct Item: Codable, Identifiable, Hashable {
        var id = UUID().uuidString
        var name: String
        var songs: [String] = []
    }

    @Published var list: [Item] = Playlists.read() {
        didSet { if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: "playlist") } }
    }

    private static func read() -> [Item] { UserDefaults.standard.data(forKey: "playlist").flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? [] }
    func reload() { list = Playlists.read() }

    @discardableResult func create(_ name: String, _ songs: [Song] = []) -> String? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return nil }
        let p = Item(name: n, songs: songs.map { Library.moveKey($0) })
        list.append(p)
        return p.id
    }

    /// Il file e' cambiato (sostituito, spostato o tolto perche' doppio): la canzone resta al suo posto nelle playlist.
    func replace(_ old: String, with new: String) {
        guard old != new, list.contains(where: { $0.songs.contains(old) }) else { return }
        list = list.map { p in
            var p = p, seen = Set<String>()
            p.songs = p.songs.map { $0 == old ? new : $0 }.filter { seen.insert($0).inserted }
            return p
        }
    }

    func contains(_ s: Song, in id: String) -> Bool { list.first { $0.id == id }?.songs.contains(Library.moveKey(s)) ?? false }

    func toggle(_ s: Song, in id: String) {
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        let k = Library.moveKey(s)
        if let j = list[i].songs.firstIndex(of: k) { list[i].songs.remove(at: j) } else { list[i].songs.append(k) }
    }

    func songs(_ id: String, _ library: Library) -> [Song] {
        guard let p = list.first(where: { $0.id == id }) else { return [] }
        let by = Dictionary(library.songs.map { (Library.moveKey($0), $0) }, uniquingKeysWith: { a, _ in a })
        return p.songs.compactMap { by[$0] }
    }
}

struct FavoritesView: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var lists = Playlists.shared
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        let loved = library.songs.filter { library.favorites.contains($0.id) }
        List {
            HStack {
                Text("Playlist").font(.title3.bold())
                Spacer()
                Button { name = ""; naming = true } label: { Label("Nuova", systemImage: "plus") }.glassButton()
            }
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
            if lists.list.isEmpty { Text("Creane una, per esempio Macchina o Palestra.").font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden) }
            ForEach(lists.list) { p in
                let songs = lists.songs(p.id, library)
                NavigationLink { PlaylistView(id: p.id) } label: {
                    HStack(spacing: 12) {
                        if let s = songs.first { SongThumb(song: s, side: 52) } else {
                            Image(systemName: "music.note.list").font(.title3).foregroundStyle(.tint).frame(width: 52, height: 52)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.name).font(.headline).lineLimit(1)
                            Text(songs.count == 1 ? "1 canzone" : "\(songs.count) canzoni").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .glassCard()
            }
            Text("Canzoni preferite").font(.title3.bold()).padding(.top, 12).listRowBackground(Color.clear).listRowSeparator(.hidden)
            if loved.isEmpty { Text("Scorri una canzone verso destra per aggiungerla.").font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear) }
            ForEach(loved) { SongRow(song: $0, list: loved) }
        }
        .listStyle(.plain).glassPage().navigationTitle("Preferiti")
        .alert("Nuova playlist", isPresented: $naming) {
            TextField("Nome", text: $name)
            Button("Crea") { lists.create(name) }
            Button("Annulla", role: .cancel) {}
        }
    }
}

struct PlaylistView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @ObservedObject private var lists = Playlists.shared
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var mode = EditMode.inactive
    @State private var adding = false
    @State private var naming = false
    @State private var name = ""
    @State private var removing = false

    var body: some View {
        let songs = lists.songs(id, library)
        List {
            HStack(spacing: 12) {
                Button { player.playAll(songs) } label: { Label("Riproduci", systemImage: "play.fill").frame(maxWidth: .infinity) }
                ShuffleToggle()
            }
            .glassButton().controlSize(.large).disabled(songs.isEmpty)
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
            Button { adding = true } label: { Label("Aggiungi canzoni", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44) }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            ForEach(songs) { SongRow(song: $0, list: songs).deleteDisabled(mode != .active) }
                .onMove { from, to in
                    var k = songs.map { Library.moveKey($0) }
                    k.move(fromOffsets: from, toOffset: to)
                    set(k, songs)
                }
                .onDelete { at in
                    var k = songs.map { Library.moveKey($0) }
                    k.remove(atOffsets: at)
                    set(k, songs)
                }
            if mode != .active, let p = lists.list.first(where: { $0.id == id }) { SuggestedSongs(playlist: p, songs: songs) }
        }
        .listStyle(.plain).glassPage()
        .environment(\.editMode, $mode)
        .navigationTitle(lists.list.first { $0.id == id }?.name ?? "").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(mode == .active ? "Fine" : "Modifica") { withAnimation { mode = mode == .active ? .inactive : .active } }.disabled(songs.isEmpty && mode == .inactive)
            Menu {
                Button { name = lists.list.first { $0.id == id }?.name ?? ""; naming = true } label: { Label("Rinomina", systemImage: "pencil") }
                Button(role: .destructive) { removing = true } label: { Label("Elimina la playlist", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Altro")
        }
        .sheet(isPresented: $adding) { PlaylistPicker(id: id) }
        .alert("Rinomina", isPresented: $naming) {
            TextField("Nome", text: $name)
            Button("Salva") {
                let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !n.isEmpty, let i = lists.list.firstIndex(where: { $0.id == id }) { lists.list[i].name = n }
            }
            Button("Annulla", role: .cancel) {}
        }
        .alert("Eliminare la playlist?", isPresented: $removing) {
            Button("Elimina", role: .destructive) { dismiss(); lists.list.removeAll { $0.id == id } }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Le canzoni restano nell'app.") }
    }

    /// Le canzoni non trovate sul telefono non si perdono: restano in fondo alla playlist.
    private func set(_ keys: [String], _ shown: [Song]) {
        guard let i = lists.list.firstIndex(where: { $0.id == id }) else { return }
        let seen = Set(shown.map { Library.moveKey($0) })
        lists.list[i].songs = keys + lists.list[i].songs.filter { !seen.contains($0) }
    }
}

/// Scelta di piu' canzoni da mettere in una playlist.
struct PlaylistPicker: View {
    @EnvironmentObject var library: Library
    @ObservedObject private var lists = Playlists.shared
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var query = ""

    var body: some View {
        let q = TextTools.key(query)
        let songs = q.isEmpty ? library.songs : library.songs.filter { TextTools.key($0.title + $0.group + ($0.names ?? []).joined()).contains(q) }
        let inside = Set(lists.list.first { $0.id == id }?.songs ?? [])
        NavigationStack {
            List(songs) { s in
                Button { lists.toggle(s, in: id) } label: {
                    HStack(spacing: 12) {
                        SongThumb(song: s)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.title).lineLimit(1)
                            Text(s.versionName + " · " + (s.disc ?? s.group)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: inside.contains(Library.moveKey(s)) ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(.tint)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).glassCard()
                .accessibilityAddTraits(inside.contains(Library.moveKey(s)) ? .isSelected : [])
            }
            .listStyle(.plain).glassPage()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Titolo o album")
            .navigationTitle("Aggiungi canzoni").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fatto") { dismiss() } } }
        }
    }
}

/// Da una canzone: in quali playlist metterla.
struct AddToPlaylist: View {
    @ObservedObject private var lists = Playlists.shared
    @Environment(\.dismiss) private var dismiss
    /// Fissata all'apertura: se intanto la musica va avanti, si resta sulla canzone giusta.
    @State private var song: Song
    init(song: Song) { _song = State(initialValue: song) }
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(lists.list) { p in
                    Button { lists.toggle(song, in: p.id) } label: {
                        HStack {
                            Text(p.name)
                            Spacer()
                            Image(systemName: lists.contains(song, in: p.id) ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(.tint)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                HStack {
                    TextField("Nuova playlist", text: $name).onSubmit(add)
                    Button("Crea", action: add).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }.frame(minHeight: 44)
            }
            .navigationTitle(song.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fatto") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func add() { if lists.create(name, [song]) != nil { name = "" } }
}

/// Tutte le canzoni di un produttore.
struct ProducerView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    let name: String

    static func split(_ s: String) -> [String] {
        s.replacingOccurrences(of: "(?i)\\s*(,|&|\\+|/|\\bx\\b|\\band\\b)\\s*", with: "\n", options: .regularExpression)
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var body: some View {
        let k = TextTools.key(name)
        let songs = library.grouped(versionsOf: library.songs.filter { ProducerView.split($0.prod ?? "").contains { TextTools.key($0) == k } })
            .sorted { ($0.order ?? 0, $0.title) > ($1.order ?? 0, $1.title) }
        NavigationStack {
            List {
                Text(songs.count == 1 ? "1 canzone nella tua raccolta" : "\(songs.count) canzoni nella tua raccolta").font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden)
                ForEach(songs) { SongRow(song: $0, list: songs) }
            }
            .listStyle(.plain).glassPage()
            .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { ShuffleToggle(small: true) }
            }
        }
    }
}

struct Producer: Identifiable { let name: String; var id: String { name } }
