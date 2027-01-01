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

/// `line` is where the finger is. `fill` is the bar: right under a finger that drags, a short glide to one that taps far away.
/// `shown` is the number, which counts up or down behind it and settles softly.
@MainActor
final class EnergyMotion: ObservableObject {
    private(set) var line: Double
    private(set) var fill: Double
    @Published private(set) var shown: Double
    /// Percent per second. The number blurs with it.
    private(set) var speed = 0.0
    /// Every percent the bar passes while you move it
    var stepped: (Int) -> Void = { _ in }
    /// The new energy, at most ten times a second, so the plan below doesn't slow the drag down
    var changed: (Int) -> Void = { _ in }
    var calm = false
    /// The bar has reached the finger and stays there
    private var caught = false
    private var held = false
    private var byHand = false
    private var lastStep: Int
    private var lastSent: Int
    private var sentAt = 0.0
    private var link: CADisplayLink?
    private var before = 0.0

    init(_ value: Int) {
        line = Double(value); fill = line; shown = line; lastStep = value; lastSent = value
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
    func hold(_ on: Bool) { held = on; if !on { caught = false } }

    private func start() {
        guard link == nil else { return }
        before = CACurrentMediaTime()
        let l = CADisplayLink(target: Ticker { [weak self] in self?.frame() }, selector: #selector(Ticker.fire))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }
    private func stop() { link?.invalidate(); link = nil; speed = 0 }

    private func frame() {
        let now = CACurrentMediaTime()
        let dt = min(1.0 / 30, max(0.001, now - before))
        before = now

        if abs(line - fill) < 1.5, held { caught = true }
        fill = calm || caught || abs(line - fill) < 0.05 ? line : fill + (line - fill) * (1 - exp(-dt * 16))

        // The number always rests on a whole percent, also while a finger holds the bar between two
        let goal = line.rounded()
        if calm {
            speed = 0; shown = goal
        } else {
            // A third of a second to settle, without overshooting. Under a dragging finger it's faster still, so it keeps up.
            let pace = caught ? 45.0 : 18.0
            let off = shown - goal, push = (speed + pace * off) * dt, fade = exp(-pace * dt)
            speed = (speed - pace * push) * fade
            var next = min(100, max(15, goal + (off + push) * fade))
            if abs(goal - next) < 0.12, abs(speed) < 4 { next = goal; speed = 0 }
            shown = next
        }

        let whole = Int(fill.rounded())
        if whole != lastStep {
            lastStep = whole
            if byHand { stepped(whole) }
        }
        let target = Int(goal)
        if byHand, target != lastSent, now - sentAt > 0.1 { lastSent = target; sentAt = now; changed(target) }
        if fill == line, shown == goal, !held, !byHand || target == lastSent { stop() }
    }
}

private final class Ticker: NSObject {
    let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @MainActor @objc func fire() { run() }
}

// MARK: - Counting number

/// Counts to the new percent. Digits smear along their way while it runs, and come into focus as it settles.
struct RollingNumber: View {
    @ObservedObject var motion: EnergyMotion
    var size: CGFloat

    var body: some View {
        // Slow steps stay sharp, so the blur is gone as soon as the digits are readable
        let value = motion.shown, speed = max(0, abs(motion.speed) - 25)
        let cell = size * 0.6, height = size * 0.74
        // The third digit opens up its place between 99 and 100
        let third = min(1, max(0, value - 99))
        // Room for the blur, so nothing gets cut off
        let spare = size * 0.5
        HStack(alignment: .bottom, spacing: 6) {
            Canvas { context, box in
                // Overlapping copies add up to one digit instead of covering each other
                context.blendMode = .plusLighter
                let y = box.height / 2
                draw(&context, place: 1, value: value, speed: speed, at: CGPoint(x: spare + cell * (third + 0.5), y: y))
                draw(&context, place: 0, value: value, speed: speed, at: CGPoint(x: spare + cell * (third + 1.5), y: y))
                if third > 0 {
                    context.opacity = third
                    context.draw(digit(1), at: CGPoint(x: spare + cell * 0.5, y: y))
                }
            }
            // A fresh drawing once it settles. The last frame can get lost while the page scrolls, which left a blurred number behind.
            .id(motion.speed == 0)
            .transition(.identity)
            .frame(width: cell * 3 + spare * 2, height: height + spare * 2)
            .blur(radius: min(4, speed * 0.03))
            .padding(-spare)
            .frame(width: cell * (2 + third), height: height, alignment: .leading)
            Text("%").font(.display(size * 0.38, .medium)).alignmentGuide(.bottom) { $0[.lastTextBaseline] }
        }
        .foregroundStyle(energyColor(value))
        .accessibilityElement()
        .accessibilityLabel("\(Int(motion.line.rounded())) percent energy")
    }

    private func digit(_ n: Int) -> Text { Text(verbatim: "\(n)").font(.display(size)).foregroundStyle(energyColor(motion.shown)) }

    /// One digit, on its way to the next one. `place` 0 is the ones, 1 the tens.
    private func draw(_ context: inout GraphicsContext, place: Int, value: Double, speed: Double, at spot: CGPoint) {
        let whole = Int(value), ones = Double(whole % 10) + value - Double(whole)
        let now = place == 0 ? whole % 10 : whole / 10 % 10
        // The tens only move while the ones go from 9 to 0
        let part = place == 0 ? value - Double(whole) : max(0, ones - 9)
        let turn = part * part * (3 - 2 * part)
        let smear = min(size * 0.3, speed * (place == 0 ? 0.35 : 0.08))
        let copies = smear < 0.5 ? 1 : 11
        let old = context.resolve(digit(now)), new = context.resolve(digit((now + 1) % 10))
        let drift = size * 0.16
        for i in 0..<copies {
            let along = copies == 1 ? 0 : (Double(i) / Double(copies - 1) - 0.5) * smear
            context.opacity = (1 - turn) / Double(copies)
            context.draw(old, at: CGPoint(x: spot.x, y: spot.y + along - drift * turn))
            if turn > 0 {
                context.opacity = turn / Double(copies)
                context.draw(new, at: CGPoint(x: spot.x, y: spot.y + along + drift * (1 - turn)))
            }
        }
    }
}

/// The mountain beside the number, filling along with the bar
struct MovingMascot: View {
    @ObservedObject var motion: EnergyMotion
    var body: some View {
        // A stable footprint keeps the slider still at 100%.
        Mascot(energy: motion.shown).frame(width: 86)
    }
}

// MARK: - Battery

struct BatteryControl: View {
    @ObservedObject var motion: EnergyMotion
    var began: () -> Void
    var done: () -> Void
    @State private var grab: Double?
    /// Also goes back to false when scrolling takes the touch away
    @GestureState private var held = false

    var body: some View {
        let color = energyColor(motion.fill)
        HStack(spacing: 5) {
            GeometryReader { geo in
                let inset = 7.0
                let full = geo.size.width - inset * 2
                // A straight front edge, which rounds off to fit the glass only when it's full
                let front = 5 + 14 * max(0, motion.fill - 94) / 6
                UnevenRoundedRectangle(topLeadingRadius: 19, bottomLeadingRadius: 19, bottomTrailingRadius: front, topTrailingRadius: front)
                    .fill(color)
                    .frame(width: max(34, full * motion.fill / 100))
                    .overlay(alignment: .trailing) {
                        Capsule().fill(Ink.dark.opacity(0.5)).frame(width: 4, height: 26)
                            .padding(.trailing, 10).allowsHitTesting(false)
                    }
                    .padding(inset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($held) { _, on, _ in on = true }
                            .onChanged { g in
                                let at = (g.location.x - inset) / full * 100
                                // Until the finger goes sideways it could be scrolling the page, so the energy waits
                                if grab == nil, abs(g.translation.width) < 4 || abs(g.translation.height) > abs(g.translation.width) { return }
                                // Grabbing near the edge keeps the same distance to it, tapping elsewhere glides there.
                                if grab == nil { grab = abs(at - motion.line) < 14 ? motion.line - at : 0 }
                                motion.move(to: at + (grab ?? 0))
                            }
                            .onEnded { g in
                                // A tap. This isn't called when scrolling took the touch away.
                                guard grab == nil, abs(g.translation.width) < 4, abs(g.translation.height) < 10 else { return }
                                let at = (g.location.x - inset) / full * 100
                                if abs(at - motion.line) >= 14 { motion.move(to: at.rounded()) }
                                done()
                            }
                    )
            }
            .frame(height: 76)
            .glassEffect(.regular, in: .rect(cornerRadius: Card.radius))
            Capsule().fill(motion.fill > 99 ? color : .white.opacity(0.4)).frame(width: 6, height: 34)
        }
        .onChange(of: held) { _, on in
            motion.hold(on)
            if on { began(); return }
            guard grab != nil else { return }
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
