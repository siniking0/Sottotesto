import ActivityKit
import AppIntents
import SwiftUI
import UIKit

/// Quello che l'app passa al riquadro sulla schermata di blocco e ai widget.
struct NowState: Codable, Hashable {
    struct Line: Codable, Hashable { var t: Double; var s: String }
    var title = ""
    var artist = ""
    var hex = "30D158"
    var playing = false
    var start = Date()        // l'istante in cui la canzone sarebbe partita da zero
    var time = 0.0            // il punto della canzone, se e' in pausa
    var duration = 0.0
    var cover = ""
    var lines: [Line] = []

    func index(at time: Double) -> Int? { lines.lastIndex { $0.t <= time + 0.15 } }
    var end: Date { start.addingTimeInterval(duration) }
}

/// Cartella in comune tra app e widget. Chi firma l'app puo' cambiarne il nome: quello vero e' scritto nel profilo.
enum Shared {
    static let group: URL? = {
        for id in names() {
            if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) { return u }
        }
        return nil
    }()

    private static func names() -> [String] {
        let base = "group.it.sottotesto.player"
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let d = try? Data(contentsOf: u),
              let a = d.range(of: Data("<?xml".utf8)), let b = d.range(of: Data("</plist>".utf8), in: a.lowerBound..<d.endIndex),
              let p = try? PropertyListSerialization.propertyList(from: d.subdata(in: a.lowerBound..<b.upperBound), format: nil) as? [String: Any],
              let e = p["Entitlements"] as? [String: Any], let g = e["com.apple.security.application-groups"] as? [String]
        else { return [base] }
        return g.sorted { a, _ in a.contains("sottotesto") } + [base]
    }

    static func save(_ s: NowState) {
        guard let u = group?.appendingPathComponent("adesso.json"), let d = try? JSONEncoder().encode(s) else { return }
        try? d.write(to: u, options: .atomic)
    }

    static func load() -> NowState? {
        guard let u = group?.appendingPathComponent("adesso.json"), let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(NowState.self, from: d)
    }

    static func image(_ name: String) -> UIImage? {
        name.isEmpty ? nil : group.flatMap { UIImage(contentsOfFile: $0.appendingPathComponent(name).path) }
    }
}

@available(iOS 16.2, *)
struct LyricActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var line: String
        var next: String
        var hex: String
        var playing: Bool
        var cover: String
        var mini: Data?       // copertina piccolissima, se la cartella in comune non c'e'
    }
}

/// I comandi dei widget girano dentro l'app, che li esegue anche in sottofondo.
enum Remote {
    @MainActor static var act: ((String) async -> Void)?
}

@available(iOS 17.0, *)
struct PlayPauseIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Riproduci o pausa"
    static var isDiscoverable = false
    init() {}
    @MainActor func perform() async throws -> some IntentResult { await Remote.act?("play"); return .result() }
}

@available(iOS 17.0, *)
struct NextIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Canzone successiva"
    static var isDiscoverable = false
    init() {}
    @MainActor func perform() async throws -> some IntentResult { await Remote.act?("next"); return .result() }
}
