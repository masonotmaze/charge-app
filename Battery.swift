import SwiftUI
import AudioToolbox

// MARK: - Touch and sound

@MainActor
enum Feel {
    private static let tick = UISelectionFeedbackGenerator()
    private static let bump = UIImpactFeedbackGenerator(style: .medium)
    private static let note = UINotificationFeedbackGenerator()
    static func step(_ d: SavedData) { if d.haptics { tick.selectionChanged() } }
    static func tap(_ d: SavedData) { if d.haptics { bump.impactOccurred() } }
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
/// Slow drags follow the finger. A quick drag holds still for a moment, then rushes after it.
@MainActor
final class EnergyMotion: ObservableObject {
    @Published private(set) var line: Double
    @Published private(set) var shown: Double
    /// How far the liquid's edge bends. It keeps rocking for a moment after a quick move.
    private(set) var slosh = 0.0
    private var sloshSpeed = 0.0
    var stepped: (Int) -> Void = { _ in }
    var calm = false
    private var speed = 0.0
    private var finger = 0.0
    private var lastLine = 0.0
    private var holdUntil = 0.0
    private var chasing = false
    private var lastStep = 0
    private var link: CADisplayLink?
    private var before = 0.0

    init(_ value: Int) {
        line = Double(value); shown = Double(value); lastLine = Double(value); lastStep = value
    }

    func move(to value: Double) {
        line = min(100, max(15, value))
        start()
    }
    func set(_ value: Int) { move(to: Double(value)) }

    private func start() {
        guard link == nil else { return }
        before = CACurrentMediaTime(); lastLine = line == shown ? line : lastLine
        let l = CADisplayLink(target: Ticker { [weak self] in self?.frame() }, selector: #selector(Ticker.fire))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }
    private func stop() { link?.invalidate(); link = nil; chasing = false; finger = 0; speed = 0; slosh = 0; sloshSpeed = 0 }

    private func frame() {
        let now = CACurrentMediaTime()
        let dt = min(1.0 / 30, max(0.001, now - before))
        before = now
        finger = finger * 0.8 + abs(line - lastLine) / dt * 0.2
        lastLine = line
        let gap = line - shown

        if calm {
            shown = line; slosh = 0; sloshSpeed = 0
        } else {
            if finger > 110, !chasing, abs(gap) > 4 { chasing = true; holdUntil = now + 0.32 }
            if now >= holdUntil {
                let stiff = chasing ? 210.0 : 1100.0
                let damp = chasing ? 25.0 : 64.0
                // Small steps keep the spring steady
                for _ in 0..<4 {
                    let h = dt / 4
                    speed += ((line - shown) * stiff - speed * damp) * h
                    shown += speed * h
                }
                shown = min(100, max(15, shown))
            }
            let pull = min(15, max(-15, speed * 0.09))
            for _ in 0..<4 {
                sloshSpeed += ((pull - slosh) * 260 - sloshSpeed * 9) * dt / 4
                slosh += sloshSpeed * dt / 4
            }
        }
        let whole = Int(shown.rounded())
        if whole != lastStep { lastStep = whole; stepped(whole) }
        if abs(line - shown) < 0.02, abs(speed) < 0.5, now >= holdUntil, calm || (abs(slosh) < 0.15 && abs(sloshSpeed) < 2) {
            shown = line
            chasing = false
            if finger < 1 { stop() }
        }
    }
}

private final class Ticker: NSObject {
    let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @MainActor @objc func fire() { run() }
}

// MARK: - Rolling number

/// Each digit is a strip that turns like a dial, so 58 to 59 passes through everything in between.
struct RollingNumber: View {
    var value: Double
    var size: CGFloat
    var body: some View {
        let ones = value.truncatingRemainder(dividingBy: 10)
        let tens = (value / 10).rounded(.down) + max(0, ones - 9)
        let hundreds = max(0, value - 99)
        HStack(spacing: 0) {
            if hundreds > 0 {
                Strip(place: 1, size: size)
                    .frame(width: size * 0.38 * min(1, hundreds), alignment: .trailing).clipped().opacity(min(1, hundreds))
            }
            Strip(place: tens, size: size)
            Strip(place: ones, size: size)
        }
        .accessibilityElement()
        .accessibilityLabel("\(Int(value.rounded())) percent")
    }
    struct Strip: View {
        var place: Double
        var size: CGFloat
        var body: some View {
            let low = place.rounded(.down), part = place - low, height = size * 0.86
            let a = (Int(low) % 10 + 10) % 10, b = (a + 1) % 10
            ZStack {
                digit(a).offset(y: -part * height)
                digit(b).offset(y: (1 - part) * height)
            }
            .frame(width: size * 0.47, height: height)
            // Digits fade as they turn away, like the edge of a dial
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        }
        private func digit(_ n: Int) -> some View {
            Text(verbatim: "\(n)").font(.display(size, .medium).monospacedDigit()).fixedSize()
        }
    }
}

// MARK: - The battery

/// Liquid in a tube: square to the walls, with a front edge that bends as it moves
struct Liquid: Shape {
    var bend: CGFloat
    func path(in r: CGRect) -> Path {
        let left = min(19, r.width / 2), right = min(9, r.width / 2)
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
    var done: () -> Void
    @State private var grab: Double?

    var body: some View {
        let color = energyColor(motion.shown)
        HStack(spacing: 5) {
            GeometryReader { geo in
                let inset = 7.0
                let full = geo.size.width - inset * 2
                let fill = full * motion.shown / 100
                let line = full * motion.line / 100
                ZStack(alignment: .leading) {
                    ZStack(alignment: .topLeading) {
                        Liquid(bend: motion.slosh).fill(color)
                        // Light catching the top of the glass
                        Capsule().fill(.white.opacity(0.38)).frame(height: 3).padding(.horizontal, 16).padding(.top, 7).blur(radius: 0.8)
                    }
                    .frame(width: max(34, fill))
                    .padding(inset)
                    // The line you hold. Dark on the liquid, white when it runs ahead of it.
                    let ahead = motion.line > motion.shown + 2
                    Capsule()
                        .fill(ahead ? Color.white : Ink.dark.opacity(0.72))
                        .frame(width: grab == nil ? 4 : 6, height: geo.size.height * (grab == nil ? 0.4 : 0.62))
                        .offset(x: inset + line - 16)
                        .animation(.spring(duration: 0.25), value: grab == nil)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            let at = (g.location.x - inset) / full * 100
                            // Grabbing near the line keeps the same distance to it, tapping elsewhere jumps there.
                            if grab == nil { grab = abs(at - motion.line) < 14 ? motion.line - at : 0 }
                            motion.move(to: at + (grab ?? 0))
                        }
                        .onEnded { _ in
                            grab = nil
                            motion.move(to: motion.line.rounded())
                            done()
                        }
                )
            }
            .frame(height: 108)
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
            Capsule().fill(motion.shown > 99 ? color : .white.opacity(0.4)).frame(width: 6, height: 34)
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
