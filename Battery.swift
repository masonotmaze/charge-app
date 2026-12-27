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

/// The digits melt into each other as the value moves. Nothing is masked or clipped, so no edges show around them.
struct RollingNumber: View {
    @ObservedObject var motion: EnergyMotion
    var size: CGFloat
    var body: some View {
        let value = motion.shown
        let ones = value.truncatingRemainder(dividingBy: 10)
        let tens = (value / 10).rounded(.down) + max(0, ones - 9)
        let hundreds = Self.settle(max(0, value - 99))
        HStack(alignment: .lastTextBaseline, spacing: 4) {
            HStack(spacing: 0) {
                if hundreds > 0 {
                    Text(verbatim: "1").font(.display(size, .medium).monospacedDigit()).fixedSize()
                        .blur(radius: (1 - hundreds) * size * 0.07).opacity(hundreds)
                        .frame(width: size * 0.42 * hundreds, alignment: .trailing)
                }
                Digit(place: tens, size: size)
                Digit(place: ones, size: size)
            }
            Text("%").font(.display(40, .medium)).padding(.bottom, 14)
        }
        .foregroundStyle(energyColor(value))
        .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
        .accessibilityElement()
        .accessibilityLabel("\(Int(value.rounded())) percent")
    }
    /// Rests on whole numbers and passes quickly between them, so a slow drag never leaves two half digits
    static func settle(_ part: Double) -> Double {
        let t = min(1, max(0, (part - 0.2) / 0.6))
        return t * t * (3 - 2 * t)
    }
    struct Digit: View {
        var place: Double
        var size: CGFloat
        var body: some View {
            let low = place.rounded(.down), part = RollingNumber.settle(place - low)
            let a = (Int(low) % 10 + 10) % 10
            glyph(0).hidden()
                .overlay {
                    ZStack {
                        glyph(a).modifier(Melt(away: -part, size: size))
                        if part > 0 { glyph((a + 1) % 10).modifier(Melt(away: 1 - part, size: size)) }
                    }
                }
                .frame(height: size * 0.86)
        }
        private func glyph(_ n: Int) -> some View {
            Text(verbatim: "\(n)").font(.display(size, .medium).monospacedDigit()).fixedSize()
        }
    }
    /// `away` is 0 in place, -1 gone upwards, 1 still below
    struct Melt: ViewModifier {
        var away: Double
        var size: CGFloat
        func body(content: Content) -> some View {
            let far = abs(away)
            content
                .scaleEffect(1 - far * 0.18)
                .blur(radius: far * size * 0.07)
                .opacity((1 - far) * (1 + far * 0.6))
                .offset(y: away * size * 0.34)
        }
    }
}

// MARK: - The battery

/// Liquid in a tube: square to the walls, with a front edge that bends as it moves
struct Liquid: Shape {
    var bend: CGFloat
    func path(in r: CGRect) -> Path {
        let left = min(19, r.width / 2), right = min(15, r.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: left, y: 0))
        p.addLine(to: CGPoint(x: r.width - right, y: 0))
        p.addQuadCurve(to: CGPoint(x: r.width, y: right), control: CGPoint(x: r.width, y: 0))
        p.addQuadCurve(to: CGPoint(x: r.width, y: r.height - right), control: CGPoint(x: r.width + bend * 2, y: r.height / 2))
        p.addQuadCurve(to: CGPoint(x: r.width - right, y: r.height), control: CGPoint(x: r.width, y: r.height))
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
                let shape = Liquid(bend: motion.slosh)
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
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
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
