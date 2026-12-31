import SwiftUI
import UIKit

/// Colore dell'app: pulsanti, riga del testo attiva, brano in riproduzione.
@MainActor
final class Theme: ObservableObject {
    struct Preset: Identifiable {
        let name: String
        let hex: String
        var id: String { hex }
    }

    static let presets: [Preset] = [
        ("Verde", "30D158"), ("Viola", "BF5AF2"), ("Blu", "409CFF"), ("Azzurro", "64D2FF"),
        ("Rosso", "FF453A"), ("Arancione", "FF9F0A"), ("Giallo", "FFD60A"), ("Rosa", "FF6482"), ("Bianco", "F2F2F7")
    ].map { Preset(name: $0.0, hex: $0.1) }

    @Published var hex: String {
        didSet { UserDefaults.standard.set(hex, forKey: "colore") }
    }

    /// Lo sfondo segue la canzone in ascolto (vuoto) oppure resta sul colore di un'era.
    @Published private(set) var era = UserDefaults.standard.string(forKey: "coloreEra") ?? ""
    @Published private(set) var eraHex = UserDefaults.standard.string(forKey: "coloreEraBase") ?? ""
    var byEra: Bool { !era.isEmpty }

    /// Lo sfondo delle pagine: il colore dell'era, scurito finche' le scritte bianche si leggono.
    static func ground(_ hex: String) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(Color(hex: hex)).getRed(&r, green: &g, blue: &b, alpha: &a)
        func lin(_ x: CGFloat) -> CGFloat { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        while 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b) > 0.12 { r *= 0.95; g *= 0.95; b *= 0.95 }
        return Color(red: Double(r), green: Double(g), blue: Double(b))
    }

    init() { hex = UserDefaults.standard.string(forKey: "colore") ?? "30D158" }

    /// Tutta l'app con i colori di un'era. Il colore scelto prima si ritrova tornando alla canzone.
    func use(era name: String, base: String) {
        let d = UserDefaults.standard
        if !byEra { d.set(hex, forKey: "coloreMio") }
        era = name
        eraHex = base
        d.set(name, forKey: "coloreEra")
        d.set(base, forKey: "coloreEraBase")
        hex = Theme.accent(base)
    }

    func reload() {
        let d = UserDefaults.standard
        era = d.string(forKey: "coloreEra") ?? ""
        eraHex = d.string(forKey: "coloreEraBase") ?? ""
        hex = d.string(forKey: "colore") ?? "30D158"
    }

    func useSong() {
        guard byEra else { return }
        let d = UserDefaults.standard
        era = ""
        d.removeObject(forKey: "coloreEra")
        hex = d.string(forKey: "coloreMio") ?? "30D158"
    }

    /// Stessa tinta dell'era ma piu' luminosa: pulsanti e scritte si devono leggere sul fondo scuro.
    static func accent(_ base: String) -> String {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(Color(hex: base)).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.18 { return "AEAEB6" }
        return UIColor(hue: h, saturation: min(s, 0.78), brightness: max(b, 0.86), alpha: 1).hexString
    }

    var color: Color {
        get { Color(hex: hex) }
        set { hex = UIColor(newValue).hexString }
    }
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0x30D158
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

extension UIColor {
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", byte(r), byte(g), byte(b))
    }
}

struct ColorSection: View {
    @EnvironmentObject var theme: Theme
    @EnvironmentObject var library: Library
    /// Colori delle ere senza un colore scelto: vengono dalla copertina.
    @State private var tones: [String: String] = [:]

    var body: some View {
        let eras = library.albums.filter { library.periods.position($0.name) != nil }
        Section {
            Picker("Colore", selection: Binding(get: { theme.byEra }, set: { on in
                if on { if let e = eras.last(where: { hex($0.name) != nil }), let c = hex(e.name) { theme.use(era: e.name, base: c) } } else { theme.useSong() }
            })) { Text("Dalla canzone").tag(false); Text("Dall'era").tag(true) }
                .pickerStyle(.segmented)
                .task(id: library.coverVersion) {
                    for e in eras where EraPage.themes[key(e.name)] == nil {
                        if let i = await Covers.load(e) { tones[e.name] = Tone.of(i).hexString }
                    }
                }
            if theme.byEra {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 12) {
                    ForEach(eras) { e in
                        if let c = hex(e.name) {
                            Button { theme.use(era: e.name, base: c) } label: {
                                VStack(spacing: 5) {
                                    Circle().fill(Color(hex: c)).frame(width: 38, height: 38)
                                        .overlay { Circle().strokeBorder(.white.opacity(theme.era == e.name ? 1 : 0.25), lineWidth: theme.era == e.name ? 3 : 1) }
                                    Text(e.name == "COCOON e nuove" ? "COCOON" : e.name).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                                        .foregroundStyle(theme.era == e.name ? Color.white : Color.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 62).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Colori di " + e.name)
                            .accessibilityAddTraits(theme.era == e.name ? .isSelected : [])
                        }
                    }
                }
                .padding(.vertical, 4)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 10)], spacing: 10) {
                    ForEach(Theme.presets) { p in
                        Button { theme.hex = p.hex } label: {
                            Circle().fill(Color(hex: p.hex)).frame(width: 34, height: 34)
                                .overlay { if theme.hex == p.hex { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.black) } }
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(p.name)
                        .accessibilityAddTraits(theme.hex == p.hex ? .isSelected : [])
                    }
                }
                ColorPicker("Scegline un altro", selection: Binding(get: { theme.color }, set: { theme.color = $0 }), supportsOpacity: false)
            }
        } header: { Text("Colore") } footer: {
            Text(theme.byEra ? "Sfondo e pulsanti restano sul colore dell'era scelta, qualunque canzone ascolti." : "Lo sfondo cambia con la copertina della canzone. Qui scegli il colore dei pulsanti.")
        }
    }

    private func key(_ n: String) -> String { n.precomposedStringWithCanonicalMapping }
    private func hex(_ n: String) -> String? { EraPage.themes[key(n)]?.hex ?? tones[n] }
}
