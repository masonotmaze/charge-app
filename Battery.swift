import SwiftUI
import AudioToolbox

// MARK: - Touch and sound

@MainActor
enum Feel {
    private static let tick = UIImpactFeedbackGenerator(style: .medium)
    private static let bump = UIImpactFeedbackGenerator(style: .heavy)
    private static let note = UINotificationFeedbackGenerator()
    private static var lastTick = 0.0
    /// Wakes the motor so the first tick isn't late
    static func ready(_ d: SavedData) { if d.haptics { tick.prepare(); bump.prepare() } }
    /// One tick per percent, firmer on every ten and at both ends. A quick swipe skips some, so they stay separate ticks.
    static func step(_ value: Int, _ d: SavedData) {
        guard d.haptics else { return }
        let mark = value % 10 == 0 || value == 15
        let now = CACurrentMediaTime()
        guard mark || now - lastTick > 0.03 else { return }
        lastTick = now
        tick.impactOccurred(intensity: mark ? 1 : 0.65)
    }
    static func pick(_ d: SavedData) { if d.haptics { tick.impactOccurred(intensity: 0.7) } }
    static func tap(_ d: SavedData) { if d.haptics { bump.impactOccurred(intensity: 0.85) } }
    static func success(_ d: SavedData) {
        if d.haptics { note.notificationOccurred(.success) }
    }
    static func timerEnd(_ d: SavedData) {
        success(d)
        if d.sound { AudioServicesPlaySystemSound(1025) }
    }
}

// MARK: - Motion

/// `line` is where the finger is. `shown` is what the fill and the number show.
/// The liquid stays right under a finger that drags, and glides over to one that taps far away.
@MainActor
final class EnergyMotion: ObservableObject {
    private(set) var line: Double
    @Published private(set) var shown: Double
    /// How far the liquid's edge bends. It sways once after a quick move.
    private(set) var slosh = 0.0
    private var sloshSpeed = 0.0
    /// Every percent the number passes while you move it
    var stepped: (Int) -> Void = { _ in }
    /// The new energy, at most ten times a second, so the plan below doesn't slow the drag down
    var changed: (Int) -> Void = { _ in }
    var calm = false
    private var speed = 0.0
    /// 0 glides softly, 1 holds on to the finger. It only ever changes gradually.
    private var grip = 0.0
    private var held = false
    private var byHand = false
    private var lastStep: Int
    private var lastSent: Int
    private var sentAt = 0.0
    private var link: CADisplayLink?
    private var before = 0.0

    init(_ value: Int) {
        line = Double(value); shown = Double(value); lastStep = value; lastSent = value
    }

    /// Moved by the person
    func move(to value: Double) {
        byHand = true
        line = min(100, max(15, value))
        start()
    }
    /// Shows a saved value: no ticks, and nothing is saved again
    func set(_ value: Int) {
        byHand = false
        line = Double(value); lastSent = value
        start()
    }
    func hold(_ on: Bool) { held = on }

    private func start() {
        guard link == nil else { return }
        before = CACurrentMediaTime()
        let l = CADisplayLink(target: Ticker { [weak self] in self?.frame() }, selector: #selector(Ticker.fire))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }
    private func stop() { link?.invalidate(); link = nil; speed = 0; slosh = 0; sloshSpeed = 0; grip = 0 }

    private func frame() {
        let now = CACurrentMediaTime()
        let dt = min(1.0 / 30, max(0.001, now - before))
        before = now

        if calm {
            shown = line; speed = 0; slosh = 0; sloshSpeed = 0
        } else {
            if held { grip = min(1, grip + dt * 3.5) }
            let stiff = 190 + 1500 * grip * grip
            let damp = 2 * stiff.squareRoot()
            var next = shown
            // Small steps keep the springs steady
            let h = dt / 4
            for _ in 0..<4 {
                speed += ((line - next) * stiff - speed * damp) * h
                next += speed * h
                let pull = min(13, max(-13, speed * 0.07))
                sloshSpeed += ((pull - slosh) * 170 - sloshSpeed * 14) * h
                slosh += sloshSpeed * h
            }
            shown = min(100, max(15, next))
        }
        let whole = Int(shown.rounded())
        if whole != lastStep {
            lastStep = whole
            if byHand { stepped(whole) }
        }
        let target = Int(line.rounded())
        if byHand, target != lastSent, now - sentAt > 0.1 { lastSent = target; sentAt = now; changed(target) }
        if abs(line - shown) < 0.02, abs(speed) < 0.5, abs(slosh) < 0.1, abs(sloshSpeed) < 1, !held, !byHand || target == lastSent {
            shown = line
            stop()
        }
    }
}

private final class Ticker: NSObject {
    let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @MainActor @objc func fire() { run() }
}

// MARK: - Rolling number

/// The wheel from My TV's lyrics: digits come up from below, face you, then roll over the top,
/// where the wheel narrows to a neck and they slip away like a genie into its lamp.
struct RollingNumber: View {
    @ObservedObject var motion: EnergyMotion
    var size: CGFloat
    var body: some View {
        let value = motion.shown
        let ones = value.truncatingRemainder(dividingBy: 10)
        let tens = (value / 10).rounded(.down) + max(0, ones - 9)
        let hundreds = Self.settle(max(0, value - 99))
        HStack(alignment: .bottom, spacing: size * 0.03) {
            if hundreds > 0 {
                Genie(digit: 1, away: 1 - hundreds).frame(width: size * 0.4 * hundreds)
            }
            wheel(tens)
            wheel(ones)
            Text("%").font(.display(44, .medium)).alignmentGuide(.bottom) { $0[.lastTextBaseline] }
        }
        .frame(height: size * Glyphs.height)
        // Room for the wheel to turn in, above and below
        .padding(.vertical, size * 0.14)
        .foregroundStyle(energyColor(value))
        .shadow(color: .black.opacity(0.3), radius: 6, y: 1)
        .accessibilityElement()
        .accessibilityLabel("\(Int(value.rounded())) percent")
    }
    private func wheel(_ place: Double) -> some View {
        let low = place.rounded(.down), part = Self.settle(place - low)
        let a = (Int(low) % 10 + 10) % 10
        return ZStack {
            Genie(digit: a, away: -part)
            if part > 0 { Genie(digit: (a + 1) % 10, away: 1 - part) }
        }
        .frame(width: size * 0.6)
    }
    /// Rests on whole numbers and turns between them, so a slow drag never leaves two half digits
    static func settle(_ part: Double) -> Double {
        let t = min(1, max(0, (part - 0.15) / 0.7))
        return t * t * (3 - 2 * t)
    }
}

/// One digit bent around the wheel. `away` is 0 facing you, -1 over the top, 1 still below.
struct Genie: View {
    var digit: Int
    var away: Double
    var body: some View {
        Bent(digit: digit, away: away).fill(style: FillStyle(eoFill: false)).opacity(1 - pow(abs(away), 1.3))
    }
    private struct Bent: Shape {
        var digit: Int
        var away: Double
        func path(in r: CGRect) -> Path {
            var p = Path()
            for line in Glyphs.digits[digit] {
                p.addLines(line.map { q in
                    let angle = min(1.5, max(-1.5, (q.y + away * 1.25) * 0.85))
                    // Nothing narrows while the digit rests
                    let far = pow(abs(angle) / 1.5, 1.5) * min(1, abs(away) * 3)
                    let neck = angle < 0 ? 1 - 0.92 * far : 1 - 0.45 * far
                    return CGPoint(x: r.midX + q.x * r.height * neck, y: r.midY + sin(angle) / 0.85 * r.height)
                })
                p.closeSubpath()
            }
            return p
        }
    }
}

/// Outlines of 0 to 9 as short straight lines, so every point can bend on its own.
/// Measured in digit heights from the middle of each digit, y pointing down.
enum Glyphs {
    /// How tall a digit is, for a font size of 1
    static let height = 0.7
    static let digits: [[[CGPoint]]] = {
        let font = CTFontCreateWithName("Fredoka-SemiBold" as CFString, 100, nil)
        return (0...9).map { n in
            var char = UniChar(48 + n), glyph = CGGlyph()
            CTFontGetGlyphsForCharacters(font, &char, &glyph, 1)
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { return [] }
            return flat(outline).map { $0.map { CGPoint(x: ($0.x - advance.width / 2) / 70, y: (35 - $0.y) / 70) } }
        }
    }()
    private static func flat(_ path: CGPath) -> [[CGPoint]] {
        var all: [[CGPoint]] = [], now = CGPoint.zero
        func add(_ steps: Int, _ at: (Double) -> CGPoint) {
            guard !all.isEmpty else { return }
            for i in 1...steps { all[all.count - 1].append(at(Double(i) / Double(steps))) }
            now = at(1)
        }
        path.applyWithBlock { e in
            let p = e.pointee.points, a = now
            switch e.pointee.type {
            case .moveToPoint: now = p[0]; all.append([now])
            case .addLineToPoint:
                let b = p[0]
                add(8) { t in CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
            case .addQuadCurveToPoint:
                let c = p[0], b = p[1]
                add(8) { t in
                    let u = 1 - t
                    return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
                }
            case .addCurveToPoint:
                let c = p[0], d = p[1], b = p[2]
                add(12) { t in
                    let u = 1 - t, k0 = u * u * u, k1 = 3 * u * u * t, k2 = 3 * u * t * t, k3 = t * t * t
                    return CGPoint(x: k0 * a.x + k1 * c.x + k2 * d.x + k3 * b.x, y: k0 * a.y + k1 * c.y + k2 * d.y + k3 * b.y)
                }
            default: break
            }
        }
        return all
    }
}

// MARK: - The battery

/// Liquid in a tube, with the same rolling wave on its front edge as My TV's volume
struct Liquid: Shape {
    var bend: CGFloat
    func path(in r: CGRect) -> Path {
        let left = min(19, r.width / 2), w = r.width, h = r.height
        var p = Path()
        p.move(to: CGPoint(x: left, y: 0))
        p.addLine(to: CGPoint(x: w - bend - 8, y: 0))
        p.addQuadCurve(to: CGPoint(x: w - bend, y: 8), control: CGPoint(x: w - bend, y: 0))
        p.addCurve(to: CGPoint(x: w + bend, y: h - 8), control1: CGPoint(x: w + bend * 1.6, y: h * 0.3), control2: CGPoint(x: w - bend * 1.6, y: h * 0.66))
        p.addQuadCurve(to: CGPoint(x: w + bend - 8, y: h), control: CGPoint(x: w + bend, y: h))
        p.addLine(to: CGPoint(x: left, y: r.height))
        p.addArc(center: CGPoint(x: left, y: r.height - left), radius: left, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: 0, y: left))
        p.addArc(center: CGPoint(x: left, y: left), radius: left, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        return p
    }
}

struct BatteryControl: View {
    @ObservedObject var motion: EnergyMotion
    var began: () -> Void
    var done: () -> Void
    @State private var grab: Double?
    /// Also goes back to false when scrolling takes the touch away
    @GestureState private var held = false

    var body: some View {
        let color = energyColor(motion.shown)
        HStack(spacing: 5) {
            GeometryReader { geo in
                let inset = 7.0
                let full = geo.size.width - inset * 2
                // The wave calms down near the end, so it never leaves the glass
                let shape = Liquid(bend: motion.slosh * min(1, (100 - motion.shown) / 6 + 0.15))
                shape.fill(color)
                    // The front edge is what you hold: it carries the light, and brightens under the finger
                    .overlay {
                        shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.35), .init(color: .white.opacity(0.5), location: 1)],
                                                  startPoint: .leading, endPoint: .trailing))
                            .animation(.smooth(duration: 0.3)) { $0.opacity(held ? 1 : 0.45) }
                    }
                    // Light catching the top of the glass
                    .overlay(alignment: .top) {
                        Capsule().fill(.white.opacity(0.38)).frame(height: 3).padding(.horizontal, 16).padding(.top, 7).blur(radius: 0.8)
                    }
                    .frame(width: max(34, full * motion.shown / 100))
                    .shadow(color: color.opacity(0.45), radius: 12)
                    .padding(inset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($held) { _, on, _ in on = true }
                            .onChanged { g in
                                let at = (g.location.x - inset) / full * 100
                                // Grabbing near the edge keeps the same distance to it, tapping elsewhere glides there.
                                if grab == nil { grab = abs(at - motion.line) < 14 ? motion.line - at : 0 }
                                motion.move(to: at + (grab ?? 0))
                            }
                    )
            }
            .frame(height: 108)
            .glassEffect(.regular, in: .rect(cornerRadius: Card.radius))
            Capsule().fill(motion.shown > 99 ? color : .white.opacity(0.4)).frame(width: 6, height: 34)
        }
        .onChange(of: held) { _, on in
            motion.hold(on)
            if on { began(); return }
            grab = nil
            motion.move(to: motion.line.rounded())
            done()
        }
        .accessibilityElement()
        .accessibilityLabel("Energy")
        .accessibilityValue("\(Int(motion.line.rounded())) percent")
        .accessibilityAdjustableAction { way in
            motion.move(to: motion.line.rounded() + (way == .increment ? 5 : -5))
            done()
        }
    }
}
