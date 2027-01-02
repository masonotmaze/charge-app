import SwiftUI
import ActivityKit

struct FocusClock: Codable, Equatable {
    var id = UUID()
    var block: Block
    var end: Date?
    var remaining: Double
    var homework: UUID?
    var total: Double { Double(block.minutes * 60) }
    func left(_ now: Date) -> Double { max(0, end?.timeIntervalSince(now) ?? remaining) }
    func display(_ now: Date) -> String {
        let n = Int(ceil(left(now)))
        return String(format: "%d:%02d", n / 60, n % 60)
    }
    mutating func toggle(_ now: Date) {
        remaining = left(now)
        end = end == nil && remaining > 0 ? now.addingTimeInterval(remaining) : nil
    }
}

extension Store {
    func startFocus(_ block: Block, run: Bool = false) {
        if data.focus == nil {
            data.focus = FocusClock(block: block, remaining: Double(block.minutes * 60), homework: block.kind == .study ? nextHomework?.id : nil)
            if run { toggleFocus() }
        }
        showFocus = true
    }
    func toggleFocus() {
        guard var focus = data.focus, focus.left(Date()) > 0 else { return }
        focus.toggle(Date())
        data.focus = focus
        if !demo {
            if focus.end != nil && data.reminders { Reminders.timer(focus.block.title, in: focus.remaining) }
            else { Reminders.stopTimer() }
            saveNow()
            Task { await syncFocus() }
        }
    }
    func clearFocus() {
        data.focus = nil
        showFocus = false
        if !demo { Reminders.stopTimer(); saveNow(); Task { await syncFocus() } }
    }
    func syncFocus() async {
        guard !demo, !workoutActive else { return }
        guard let f = data.focus, f.left(Date()) > 0, f.end != nil || f.remaining < f.total else {
            await LiveDisplay.endAll()
            return
        }
        let detail = f.end == nil ? "Paused · " + f.display(Date()) : "Time remaining"
        await LiveDisplay.show(f.id, .init(title: f.block.title, end: f.end, detail: detail, next: upcoming, timer: true))
    }
    var upcoming: String {
        let now = Day.minute(Date())
        guard let item = glance.items.first(where: { ($0.start ?? -1) > now && $0.title != data.focus?.block.title }) else { return "" }
        // Avoid disclosing private event titles on the lock screen.
        return "Next · " + Day.clock(item.start ?? now)
    }
}

@MainActor enum LiveDisplay {
    static func endAll() async {
        for activity in Activity<ChargeActivity>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
    }
    static func show(_ id: UUID, _ state: ChargeActivity.ContentState) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, WidgetSection.here else { return }
        let content = ActivityContent(state: state, staleDate: state.end)
        for activity in Activity<ChargeActivity>.activities {
            if activity.attributes.session == id { await activity.update(content); return }
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        _ = try? Activity.request(attributes: ChargeActivity(session: id), content: content, pushType: nil)
    }
}

struct FocusStrip: View {
    let now: Date
    @EnvironmentObject private var store: Store
    var clock: FocusClock
    var body: some View {
        Button { store.showFocus = true } label: {
            HStack {
                Image(systemName: clock.end == nil ? "pause.circle" : "timer")
                Text(clock.block.title).lineLimit(1)
                Spacer()
                Text(clock.display(now)).monospacedDigit()
                Image(systemName: "chevron.up")
            }
            .font(.headline).padding(.horizontal, 18).frame(minHeight: 46)
            .background(.regularMaterial, in: Capsule())
        }
        .buttonStyle(Press()).padding(.horizontal, Card.side)
        .accessibilityLabel("Open timer, " + clock.block.title)
    }
}

struct TimerView: View {
    let now: Date
    @EnvironmentObject private var store: Store
    @State private var leaving = false
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        VStack {
            if let clock = store.data.focus {
                let left = clock.left(now)
                let spent = max(1, Int(((clock.total - left) / 60).rounded()))
                let finished = left <= 0
                let canSave = finished || clock.total - left >= 30
                let color = energyColor(Double(store.data.energy))
                HStack {
                    CloseButton {
                        if canSave {
                            if !finished && clock.end != nil { store.toggleFocus() }
                            leaving = true
                        } else { store.clearFocus() }
                    }
                    Spacer()
                    Button { store.showFocus = false } label: {
                        Image(systemName: "chevron.down").frame(width: 44, height: 44)
                    }.buttonStyle(Press()).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Minimize timer")
                }
                Spacer()
                VStack(spacing: 14) {
                    Text(clock.block.title).font(.title.weight(.semibold))
                    Text(clock.block.detail).foregroundStyle(Ink.soft).lineLimit(3)
                    Text(clock.display(now)).font(.display(116, .medium).monospacedDigit())
                        .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.48)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(calm ? nil : .easeOut(duration: 0.18), value: Int(ceil(left)))
                    Meter(part: left / max(1, clock.total), color: color, height: 6)
                    if finished { Text("Time’s up · \(count(spent, "minute")) complete") }
                    else if let end = clock.end { Text("Finish at \(end.formatted(date: .omitted, time: .shortened))") }
                    else if left < clock.total { Text(clock.total - left < 60 ? "Paused · \(Int(clock.total - left)) sec complete" : "Paused · \(Int((clock.total - left) / 60)) min complete") }
                    else { Text("\(clock.block.minutes) min session") }
                }.multilineTextAlignment(.center)
                Spacer()
                if !finished {
                    BigButton(clock.end != nil ? "Pause" : left < clock.total ? "Resume" : "Start") {
                        store.toggleFocus(); Feel.tap(store.data)
                    }
                }
                VStack {
                    if (finished || clock.end == nil) && canSave {
                        if let id = clock.homework, let h = store.data.todos.first(where: { $0.id == id && $0.doneOn == nil }) {
                            Button("Check off \(h.title)") { store.toggle(h); complete(clock, spent) }.buttonStyle(.glass)
                            Button("Save time, not finished yet") { complete(clock, spent) }
                        } else {
                            Button("Save time") { complete(clock, spent) }.buttonStyle(.glass).controlSize(.large)
                        }
                    }
                }.frame(minHeight: clock.homework == nil ? 54 : 100)
                .alert("Save your time?", isPresented: $leaving) {
                    Button("Save \(count(spent, "minute"))") { complete(clock, spent) }
                    Button("Don't save", role: .destructive) { store.clearFocus() }
                    Button("Go back", role: .cancel) {}
                }
            }
        }
        .padding(Card.side).background { Backdrop() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .gesture(DragGesture(minimumDistance: 60).onEnded { if $0.translation.height > 90 { store.showFocus = false } })
    }
    private func complete(_ clock: FocusClock, _ minutes: Int) {
        guard store.data.focus?.id == clock.id else { return }
        store.finish(clock.block.kind, minutes: minutes, xp: minutes * 2)
        store.clearFocus()
    }
}
