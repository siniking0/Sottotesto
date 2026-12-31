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

    /// Le ere da scegliere in auto, e quella mostrata adesso.
    struct Era: Codable, Hashable { var name: String; var hex: String }
    static func save(eras: [Era]) {
        guard let u = group?.appendingPathComponent("ere.json"), let d = try? JSONEncoder().encode(eras), d != (try? Data(contentsOf: u)) else { return }
        try? d.write(to: u, options: .atomic)
    }
    static var eras: [Era] { group.flatMap { try? Data(contentsOf: $0.appendingPathComponent("ere.json")) }.flatMap { try? JSONDecoder().decode([Era].self, from: $0) } ?? [] }
    private static var shown: URL? { group?.appendingPathComponent("era.txt") }
    static var era: Era? {
        let l = eras, name = shown.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        return l.first { $0.name == name } ?? l.last
    }
    static func step(_ n: Int) {
        let l = eras
        guard !l.isEmpty, let u = shown else { return }
        let i = l.firstIndex { $0.name == era?.name } ?? 0
        try? l[(i + n + l.count) % l.count].name.write(to: u, atomically: true, encoding: .utf8)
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

/// Fa partire preferiti, casuale, riscoperta o un'era, senza toccare il telefono.
@available(iOS 17.0, *)
struct PickIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Scegli cosa ascoltare"
    static var isDiscoverable = false
    @Parameter(title: "Cosa") var what: String
    init() {}
    init(_ what: String) { self.what = what }
    @MainActor func perform() async throws -> some IntentResult { await Remote.act?("scegli:" + what); return .result() }
}

/// L'era prima o quella dopo, nel widget.
@available(iOS 17.0, *)
struct EraStepIntent: AppIntent {
    static var title: LocalizedStringResource = "Cambia era"
    static var isDiscoverable = false
    @Parameter(title: "Passo") var by: Int
    init() {}
    init(_ by: Int) { self.by = by }
    func perform() async throws -> some IntentResult { Shared.step(by); return .result() }
}

@available(iOS 17.0, *)
struct NextIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Canzone successiva"
    static var isDiscoverable = false
    init() {}
    @MainActor func perform() async throws -> some IntentResult { await Remote.act?("next"); return .result() }
}
