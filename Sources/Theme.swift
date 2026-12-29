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

    init() { hex = UserDefaults.standard.string(forKey: "colore") ?? "30D158" }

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

    var body: some View {
        Section("Colore") {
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
    }
}
