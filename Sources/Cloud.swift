import SwiftUI
import UniformTypeIdentifiers

/// Cartella collegata (iCloud Drive o altra app File): quello che ci metti dal PC entra da solo nella raccolta.
@MainActor
final class CloudFolder: ObservableObject {
    @Published private(set) var name = UserDefaults.standard.string(forKey: "cartellaNome") ?? ""
    @Published private(set) var status = ""
    @Published private(set) var working = false
    @Published private(set) var problem = false

    var linked: Bool { !name.isEmpty }

    /// File già presi: percorso e dimensione. Così una canzone eliminata dall'app non torna da sola.
    private var taken: [String: Int] {
        get { UserDefaults.standard.dictionary(forKey: "cartellaPresi") as? [String: Int] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "cartellaPresi") }
    }

    func link(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            UserDefaults.standard.set(try url.bookmarkData(), forKey: "cartella")
            UserDefaults.standard.set(url.lastPathComponent, forKey: "cartellaNome")
            name = url.lastPathComponent
            taken = [:]
            say("Cartella collegata.")
        } catch { say("Non riesco a collegare questa cartella.", problem: true) }
    }

    func unlink() {
        for k in ["cartella", "cartellaNome", "cartellaPresi"] { UserDefaults.standard.removeObject(forKey: k) }
        name = ""
        say("")
    }

    private func say(_ s: String, problem p: Bool = false) { status = s; problem = p }

    private struct Item: Sendable { let url: URL; let path: String; let size: Int }

    nonisolated private static func list(_ base: URL) -> [Item]? {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard (try? FileManager.default.contentsOfDirectory(atPath: base.path)) != nil,
              let e = FileManager.default.enumerator(at: base, includingPropertiesForKeys: keys) else { return nil }
        var out: [Item] = []
        let start = base.pathComponents.count
        while let u = e.nextObject() as? URL {
            var file = u
            let n = u.lastPathComponent
            if n.hasPrefix(".") {
                // I file non ancora scaricati da iCloud si chiamano ".nome.mp3.icloud".
                guard n.hasSuffix(".icloud") else { continue }
                file = u.deletingLastPathComponent().appendingPathComponent(String(n.dropFirst().dropLast(7)))
            }
            guard Library.audio.contains(file.pathExtension.lowercased()) || file.pathExtension.lowercased() == "lrc" || (n.hasPrefix("_") && n.hasSuffix(".txt")) else { continue }
            let size = file == u ? ((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) : 0
            out.append(Item(url: file, path: file.pathComponents.dropFirst(start).joined(separator: "/"), size: size))
        }
        return out.sorted { $0.path < $1.path }
    }

    /// Scarica da iCloud se serve e copia in una cartella temporanea.
    nonisolated private static func fetch(_ item: Item, to folder: URL) -> Int? {
        try? FileManager.default.startDownloadingUbiquitousItem(at: item.url)
        var size: Int?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: item.url, options: [], error: &error) { u in
            let to = folder.appendingPathComponent(item.path)
            try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: to)
            if (try? FileManager.default.copyItem(at: u, to: to)) != nil {
                size = (try? FileManager.default.attributesOfItem(atPath: to.path)[.size] as? Int) ?? 0
            }
        }
        return error == nil ? size : nil
    }

    func sync(_ library: Library) async {
        guard linked, !working, let data = UserDefaults.standard.data(forKey: "cartella") else { return }
        working = true
        defer { working = false }
        var stale = false
        guard let base = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else {
            say("La cartella non c'è più: collegala di nuovo.", problem: true)
            return
        }
        let access = base.startAccessingSecurityScopedResource()
        defer { if access { base.stopAccessingSecurityScopedResource() } }
        if stale, let d = try? base.bookmarkData() { UserDefaults.standard.set(d, forKey: "cartella") }
        say("Controllo la cartella...")
        guard let all = await Task.detached(priority: .utility, operation: { CloudFolder.list(base) }).value else {
            say("Non riesco ad aprire la cartella. Riprova, o collegala di nuovo.", problem: true)
            return
        }
        let seen = taken
        let todo = all.filter { i in seen[i.path].map { i.size > 0 && $0 != i.size } ?? true }
        guard !todo.isEmpty else { say("Nessuna canzone nuova nella cartella."); return }

        var added = 0
        var there = 0
        var failed = 0
        // A gruppi: così anche una cartella grande non riempie il telefono di copie temporanee.
        for start in stride(from: 0, to: todo.count, by: 25) {
            let part = Array(todo[start..<min(start + 25, todo.count)])
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("Da iCloud", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var got: [String: Int] = [:]
            for (k, i) in part.enumerated() {
                say("Scarico \(start + k + 1) di \(todo.count)")
                if let n = await Task.detached(priority: .utility, operation: { CloudFolder.fetch(i, to: folder) }).value { got[i.path] = n } else { failed += 1 }
            }
            guard !got.isEmpty else { continue }
            for _ in 0..<600 where library.busy { try? await Task.sleep(nanoseconds: 500_000_000) }
            guard let r = await library.importItems([folder]) else { say("La raccolta è occupata: riprova tra poco.", problem: true); return }
            added += r.copied
            there += r.skipped
            failed += r.failed
            if r.failed == 0 { taken = taken.merging(got) { _, b in b } }
        }
        var t = added == 1 ? "Aggiunta 1 canzone" : "Aggiunte \(added) canzoni"
        if there > 0 { t += there == 1 ? ", 1 c'era già" : ", \(there) c'erano già" }
        if failed > 0 { t += ", \(failed) non scaricate" }
        say(t + ".", problem: failed > 0)
    }
}

struct CloudCard: View {
    @EnvironmentObject var cloud: CloudFolder
    @EnvironmentObject var library: Library
    @State private var picking = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: cloud.linked ? "icloud" : "icloud.slash").font(.title2).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(cloud.linked ? "Cartella " + cloud.name : "Collega una cartella").fontWeight(.medium)
                Text(cloud.status.isEmpty ? (cloud.linked ? "Controllata a ogni apertura" : "Le canzoni messe dal PC entrano da sole") : cloud.status)
                    .font(.caption).foregroundStyle(cloud.problem ? Color.orange : Color.secondary)
            }
            Spacer(minLength: 4)
            if cloud.working { ProgressView() } else if cloud.linked {
                Button("Controlla") { Task { await cloud.sync(library) } }.glassButton()
            } else {
                Button("Scegli") { picking = true }.glassButton()
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in
            guard case .success(let u) = r else { return }
            cloud.link(u)
            Task { await cloud.sync(library) }
        }
    }
}
