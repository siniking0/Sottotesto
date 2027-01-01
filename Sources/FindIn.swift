import SwiftUI

/// Una pagina con la sua barra di ricerca: cerca solo tra queste canzoni, tutte le versioni comprese.
struct FindIn<Page: View>: View {
    let songs: [Song]
    var prompt = "Cerca qui dentro"
    @ViewBuilder let page: () -> Page
    @State private var query = ""
    @State private var index: [SearchRow] = []

    private var active: Bool { !TextTools.key(query).isEmpty }

    var body: some View {
        ZStack {
            if active { results } else { page() }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        .autocorrectionDisabled()
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("trova") { try? await Task.sleep(nanoseconds: 2_000_000_000); query = "popin" } }
        #endif
        // L'indice si prepara solo quando serve.
        .task(id: active ? "\(songs.count)|\(songs.first?.id ?? "")" : "") {
            guard active else { return }
            let all = songs
            index = await Task.detached(priority: .userInitiated) { Finder.rows(all) }.value
        }
    }

    private var results: some View {
        let by = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let list = Finder.find(query, index).compactMap { by[$0] }
        return List {
            if list.isEmpty, !index.isEmpty || songs.isEmpty { Text("Nessuna canzone per \"\(query)\".").foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden) }
            ForEach(list) { SongRow(song: $0, list: list) }
        }
        .listStyle(.plain).glassPage().scrollDismissesKeyboard(.immediately)
    }
}
