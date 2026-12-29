import SwiftUI

struct AlbumMove: Identifiable {
    let song: Song
    let album: String
    var id: String { song.id }
}

extension Library {
    /// Per le canzoni in "Altre": cerca lo stesso titolo negli altri album.
    func suggestions() -> (sure: [AlbumMove], likely: [AlbumMove]) {
        func key(_ s: Song) -> String {
            var t = TextTools.cleanTitle(s.title).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased()
            t = t.replacingOccurrences(of: "\\b(tha|the|da)\\b", with: " ", options: .regularExpression)
            t = t.replacingOccurrences(of: "ing\\b", with: "in", options: .regularExpression)
            return TextTools.key(t)
        }
        var index: [String: [Song]] = [:]
        for s in songs where s.album != "Altre" && s.home == nil {
            let k = key(s)
            if k.count > 1 { index[k, default: []].append(s) }
        }
        var sure: [AlbumMove] = []
        var likely: [AlbumMove] = []
        for s in songs where s.album == "Altre" {
            let k = key(s)
            guard k.count > 1, let hits = index[k] else { continue }
            let close = Set(hits.filter { abs($0.duration - s.duration) <= 2.5 }.map { $0.album })
            let all = Set(hits.map { $0.album })
            if close.count == 1, let a = close.first { sure.append(AlbumMove(song: s, album: a)) }
            else if all.count == 1, k.count > 3, let a = all.first { likely.append(AlbumMove(song: s, album: a)) }
        }
        return (sure, likely)
    }
}

struct ArrangeView: View {
    @EnvironmentObject var library: Library
    @State private var confirmUndo = false

    var body: some View {
        let s = library.suggestions()
        let moved = library.songs.filter { $0.home != nil }.count
        List {
            Section {
                Button("Sposta le \(s.sure.count) sicure") { library.move(s.sure) }.disabled(s.sure.isEmpty)
                Button("Sposta le \(s.likely.count) probabili") { library.move(s.likely) }.disabled(s.likely.isEmpty)
                if moved > 0 { Button("Annulla i \(moved) spostamenti", role: .destructive) { confirmUndo = true } }
            } footer: {
                Text("Sicure: stesso titolo e durata di una canzone gia' in un album. Probabili: solo stesso titolo. Lo spostamento vale nell'app, i file non cambiano. Le altre le sposti tenendo premuto sulla canzone.")
            }
            list("Sicure", s.sure)
            list("Probabili", s.likely)
        }
        .glassPage()
        .navigationTitle("Riordina Altre").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Rimettere tutte le canzoni nel loro album di partenza?", isPresented: $confirmUndo, titleVisibility: .visible) {
            Button("Annulla gli spostamenti", role: .destructive) { library.undoMoves() }
        }
    }

    @ViewBuilder private func list(_ title: String, _ moves: [AlbumMove]) -> some View {
        if !moves.isEmpty {
            Section(title) {
                ForEach(moves) { m in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.song.title).lineLimit(1)
                        Text("va in " + m.album).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct MoveSheet: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    let song: Song
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Nuovo album") {
                    HStack {
                        TextField("Nome", text: $newName)
                        Button("Sposta") { go(newName.trimmingCharacters(in: .whitespaces)) }
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("I tuoi album") {
                    ForEach(library.albums) { a in
                        Button { go(a.name) } label: {
                            HStack { Text(a.name).foregroundStyle(.primary); Spacer(); if a.name == song.album { Image(systemName: "checkmark") } }
                        }
                    }
                }
            }
            .navigationTitle(song.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } } }
        }
    }

    private func go(_ album: String) {
        library.move([AlbumMove(song: song, album: album)])
        dismiss()
    }
}
