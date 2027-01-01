import SwiftUI

struct AlbumMove: Identifiable {
    let song: Song
    let album: String
    var id: String { song.id }
}

struct PeriodsView: View {
    @EnvironmentObject var library: Library
    @State private var note = ""
    @State private var working = false
    @State private var confirmUndo = false

    var body: some View {
        let doubt = library.songs.filter { $0.check != nil && $0.home == nil }
        let moved = library.songs.filter { $0.home != nil }.count
        List {
            Section {
                Button(working ? "Aggiorno..." : "Aggiorna l'elenco dei periodi") { Task { await update() } }.disabled(working || library.busy)
                if moved > 0 { Button("Annulla i \(moved) spostamenti a mano", role: .destructive) { confirmUndo = true } }
                if !note.isEmpty { Text(note).foregroundStyle(.secondary) }
            } footer: {
                Text("Periodi e date vengono dal tracker: è la data di creazione, non quella del leak. Per le canzoni pubblicate è la data di uscita.")
            }
            .listRowBackground(Color.white.opacity(0.08))
            PhotoCluesSection()
            if !doubt.isEmpty {
                Section {
                    ForEach(doubt) { s in
                        VStack(alignment: .leading, spacing: 4) {
                            SongRow(song: s, list: doubt)
                            Text((s.period ?? "") + ": " + (s.check ?? "")).font(.caption2).foregroundStyle(.orange).padding(.leading, 8)
                        }
                        .listRowSeparator(.hidden).listRowBackground(Color.clear)
                    }
                } header: { Text("Da controllare: \(doubt.count)") } footer: { Text("Se il periodo è sbagliato tieni premuto sulla canzone e scegli Sposta in un album.") }
            }
        }
        .glassPage()
        .task { await PhotoClues.shared.look(library.songs) }
        .navigationTitle("Periodi").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Annullare gli spostamenti fatti a mano?", isPresented: $confirmUndo, titleVisibility: .visible) {
            Button("Annulla gli spostamenti", role: .destructive) { library.undoMoves() }
        }
    }

    private func update() async {
        working = true
        defer { working = false }
        do {
            let new = try await library.updatePeriods()
            note = new ? "Elenco aggiornato." : "Hai già l'elenco più recente."
        } catch { note = "Aggiornamento non riuscito." }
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
                            HStack { Text(a.name).foregroundStyle(.primary); Spacer(); if a.name == song.group { Image(systemName: "checkmark") } }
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
