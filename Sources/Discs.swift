import SwiftUI

/// Un disco pubblicato: le tracce che hai e quelle che mancano.
struct DiscView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let name: String
    @State private var onlyMissing = false

    var body: some View {
        let songs = library.released(name)
        let disc = library.periods.discs.first { $0.name == name }
        let have = Dictionary(grouping: songs, by: { $0.track ?? 0 })
        let tracks = disc?.tracks ?? []
        let missing = tracks.filter { have[$0.id] == nil }
        FindIn(songs: songs + library.extras(name)) {
        List {
            VStack(spacing: 14) {
                AlbumCover(album: Album(name: name, songs: songs)).frame(maxWidth: 230)
                VStack(spacing: 4) {
                    Text(name).font(.title2.bold()).multilineTextAlignment(.center)
                    if let d = disc {
                        Text("Uscito il " + d.date).font(.subheadline).foregroundStyle(.secondary)
                        Text("Ne hai \(tracks.count - missing.count) su \(tracks.count)").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("\(songs.count) canzoni").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 12) {
                    Button { player.playAll(songs) } label: { Label("Riproduci", systemImage: "play.fill").frame(maxWidth: .infinity) }
                    ShuffleToggle()
                }
                .glassButton().controlSize(.large).disabled(songs.isEmpty)
                if !tracks.isEmpty && !missing.isEmpty {
                    Picker("Tracce", selection: $onlyMissing) { Text("Tutte \(tracks.count)").tag(false); Text("Mancanti \(missing.count)").tag(true) }.pickerStyle(.segmented)
                }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .listRowSeparator(.hidden).listRowBackground(Color.clear)
            if tracks.isEmpty {
                ForEach(songs) { SongRow(song: $0, list: songs, inDisc: true, dated: disc == nil) }
            } else {
                ForEach(onlyMissing ? missing : tracks) { t in
                    if let mine = have[t.id] { ForEach(mine) { SongRow(song: $0, list: songs, inDisc: true) } } else { gap(t) }
                }
                if !onlyMissing, let more = have[0] { ForEach(more) { SongRow(song: $0, list: songs, inDisc: true, dated: true) } }
            }
            // Fuori dal totale: uscite solo su CD, vinile o in vendita digitale.
            let extras = library.extras(name)
            let owned = Set(extras.flatMap { Periods.keys($0.title) })
            let lost = tracks.isEmpty ? [] : library.periods.paid(name).filter { t in !Periods.keys(t.title).contains { owned.contains($0) } }
            if !extras.isEmpty || !lost.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Extra").font(.title3.bold())
                    Text("Solo nelle edizioni a pagamento, non contano nel totale").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.top, 14).listRowBackground(Color.clear).listRowSeparator(.hidden)
                if !onlyMissing { ForEach(extras) { SongRow(song: $0, list: extras, inDisc: true, dated: true) } }
                ForEach(lost) { gap($0) }
            }
        }
        .listStyle(.plain).glassPage()
        }.navigationBarTitleDisplayMode(.inline)
    }

    private func gap(_ t: Periods.Track) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "plus").foregroundStyle(.secondary).frame(width: 46, height: 46)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(t.title).lineLimit(1).foregroundStyle(.secondary)
                Text("Manca").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if t.seconds > 0 { Text(TextTools.time(t.seconds)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [5, 4])) }
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
        .listRowSeparator(.hidden).listRowBackground(Color.clear)
        .accessibilityElement(children: .combine)
    }
}

/// Canzoni che coincidono sia con un'inedita sia con una pubblicata.
struct KindView: View {
    @EnvironmentObject var library: Library
    @State private var ask = false
    @State private var kind = "r"

    var body: some View {
        let list = library.songs.filter { $0.kind == "?" }
        List {
            Section {
                if list.isEmpty { Text("Niente da confermare.").foregroundStyle(.secondary) } else {
                    Button("Sono tutte Released") { kind = "r"; ask = true }
                    Button("Sono tutte Unreleased") { kind = "u"; ask = true }
                }
            } footer: {
                Text("Titolo e durata sono uguali a una canzone uscita, ma potrebbe essere il file originale. Finché non scegli restano tra le Unreleased. Per una sola canzone tieni premuto.")
            }
            .listRowBackground(Color.white.opacity(0.08))
            ForEach(list) { SongRow(song: $0, list: list) }
        }
        .glassPage().navigationTitle("Da confermare: \(list.count)").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Segnare \(list.count) canzoni come \(kind == "r" ? "Released" : "Unreleased")?", isPresented: $ask, titleVisibility: .visible) {
            Button("Conferma") { library.setKind(list, kind) }
        }
    }
}
