import SwiftUI

// Every color, text shade and distance the app uses comes from here.

private struct RGB {
    var r, g, b: Double
    init(_ hex: Int) { r = Double(hex >> 16 & 255) / 255; g = Double(hex >> 8 & 255) / 255; b = Double(hex & 255) / 255 }
}

/// Taken from the landscape: ember, amber, last sun, dry grass, alpine green.
private let light: [(Double, RGB)] = [(15, RGB(0xE8705A)), (38, RGB(0xEB9C5C)), (59, RGB(0xEBC777)), (80, RGB(0xBFCF8A)), (100, RGB(0x86CC98))]

func energyColor(_ energy: Double) -> Color {
    let e = min(100, max(15, energy))
    let i = max(1, light.firstIndex { $0.0 >= e } ?? light.count - 1)
    let (low, a) = light[i - 1], (high, b) = light[i]
    let t = (e - low) / (high - low)
    return Color(red: a.r + (b.r - a.r) * t, green: a.g + (b.g - a.g) * t, blue: a.b + (b.b - a.b) * t)
}

enum Ink {
    static let soft = Color.white.opacity(0.84)
    static let line = Color.white.opacity(0.15)
    static let dark = Color(red: 0.07, green: 0.10, blue: 0.11)
    static let skin = Color(red: 0.94, green: 0.87, blue: 0.79)
    static let shorts = Color(red: 0.25, green: 0.32, blue: 0.40)
}

/// The one card: every screen, sheet and list uses these
enum Card {
    static let radius = 22.0
    /// From the card's edge to what's in it
    static let inside = 18.0
    /// From the screen's edge to the card
    static let side = 18.0
}

extension Font {
    /// Numbers and titles
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .custom(weight == .medium ? "Outfit-Medium" : "Outfit-SemiBold", fixedSize: size)
    }
}

/// Glass presses in a little under the finger
struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var calm
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !calm ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CloseButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).contentShape(Circle()) }
            .buttonStyle(Press())
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("Close")
    }
}

/// "1 minute", "2 minutes"
func count(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) " + (n == 1 ? one : many ?? one + "s") }

/// Minutes where only the number rolls and nothing wraps
struct Minutes: View {
    var value: Int
    var body: some View {
        HStack(spacing: 3) {
            Text(verbatim: "\(value)").monospacedDigit().contentTransition(.numericText(value: Double(value)))
            Text("min")
        }
        .lineLimit(1).fixedSize()
    }
}
