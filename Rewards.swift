import SwiftUI

// MARK: - The line above the tabs

/// Says what just happened, with a way back where there is one
struct NoticeBar: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        ZStack {
            if let n = store.notice {
                HStack(spacing: 4) {
                    Text(n.text).font(.subheadline.weight(.medium)).lineLimit(2).padding(.vertical, 13)
                    if let undo = n.undo {
                        Button {
                            withAnimation(.smooth(duration: 0.35)) { undo(store); store.notice = nil }
                            Feel.tap(store.data)
                        } label: { Text("Undo").font(.subheadline.weight(.bold)).padding(.horizontal, 12).frame(minHeight: 44).contentShape(Rectangle()) }
                            .buttonStyle(Press()).foregroundStyle(.tint)
                    }
                }
                .padding(.leading, 18).padding(.trailing, n.undo == nil ? 18 : 6)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, Card.side)
                .id(n.id)
                .transition(.blurReplace)
                .task {
                    AccessibilityNotification.Announcement(n.text).post()
                    try? await Task.sleep(for: .seconds(5))
                    if !Task.isCancelled, store.notice?.id == n.id { store.notice = nil }
                }
            }
        }
        .animation(.smooth(duration: 0.35), value: store.notice?.id)
    }
}

// MARK: - XP that floats up

extension View {
    /// "+10 XP" rises from here the moment it's done
    func earns(_ xp: Int, when done: Bool, color: Color) -> some View { modifier(Earns(xp: xp, done: done, color: color)) }
}

private struct Earns: ViewModifier {
    var xp: Int
    var done: Bool
    var color: Color
    @State private var times = 0
    @Environment(\.accessibilityReduceMotion) private var calm

    private struct Look { var opacity = 0.0, rise = 0.0, scale = 0.7 }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .leading) {
                Text("+\(xp) XP").font(.subheadline.weight(.bold)).foregroundStyle(color)
                    .shadow(color: .black.opacity(0.5), radius: 4)
                    .fixedSize()
                    .keyframeAnimator(initialValue: Look(), trigger: times) { text, look in
                        text.scaleEffect(look.scale).offset(y: calm ? -22 : look.rise).opacity(look.opacity)
                    } keyframes: { _ in
                        KeyframeTrack(\.opacity) {
                            LinearKeyframe(1, duration: 0.12)
                            LinearKeyframe(1, duration: 0.55)
                            LinearKeyframe(0, duration: 0.35)
                        }
                        KeyframeTrack(\.rise) {
                            MoveKeyframe(-8)
                            CubicKeyframe(-40, duration: 1)
                        }
                        KeyframeTrack(\.scale) {
                            SpringKeyframe(1, duration: 0.4, spring: .bouncy)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onChange(of: done) { _, now in if now { times += 1 } }
    }
}

// MARK: - A new level

struct LevelUp: View {
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var full = false

    var body: some View {
        ZStack {
            if let level = store.leveled {
                let color = energyColor(Double(store.data.energy))
                let rank = XPTab.rank(level), new = XPTab.rank(level - 1) != rank
                VStack(spacing: 28) {
                    Spacer()
                    ZStack {
                        Circle().stroke(.white.opacity(0.16), lineWidth: 16)
                        Circle().trim(from: 0, to: full ? 1 : 0.004).stroke(color, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .shadow(color: color.opacity(full ? 0.7 : 0), radius: 26)
                        VStack(spacing: 0) {
                            Text("Level").font(.headline).foregroundStyle(Ink.soft)
                            Text(verbatim: "\(level)").font(.display(104, .medium).monospacedDigit()).foregroundStyle(color)
                        }
                        .scaleEffect(full || calm ? 1 : 0.6)
                    }
                    .frame(width: 244, height: 244)
                    .accessibilityElement(children: .combine)
                    VStack(spacing: 6) {
                        Text(new ? "New rank: \(rank)" : "Level up").font(.display(34)).multilineTextAlignment(.center)
                        Text("\(store.level.size - store.level.into) XP to level \(level + 1)").foregroundStyle(Ink.soft)
                    }
                    Spacer()
                    BigButton("Keep going") { withAnimation(.smooth(duration: 0.35)) { store.leveled = nil } }
                }
                .padding(.horizontal, Card.side).padding(.vertical, 22)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { Backdrop().overlay(Color.black.opacity(0.5).ignoresSafeArea()) }
                .transition(.opacity)
                .accessibilityAddTraits(.isModal)
                .task(id: level) {
                    full = false
                    try? await Task.sleep(for: .seconds(0.45))
                    withAnimation(calm ? .linear(duration: 0.2) : .spring(duration: 1, bounce: 0.25)) { full = true }
                    // A roll that grows with the ring
                    for _ in 0..<5 {
                        Feel.tap(store.data)
                        try? await Task.sleep(for: .milliseconds(130))
                    }
                    Feel.success(store.data)
                }
            }
        }
        .animation(.smooth(duration: 0.4), value: store.leveled)
    }
}
