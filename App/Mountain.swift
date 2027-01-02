import SwiftUI
import UserNotifications

@MainActor final class MorningRoute: NSObject, UNUserNotificationCenterDelegate, ObservableObject {
    @Published var destination: String?
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        guard id.hasPrefix("morning.") || id == "timer" else { return }
        await MainActor.run { self.destination = id }
    }
}

struct MountainLight: View {
    @Environment(\.accessibilityReduceMotion) private var calm
    @EnvironmentObject private var store: Store
    @State private var drift = false
    var body: some View {
        TimelineView(.everyMinute) { tick in
            let hour = Calendar.current.component(.hour, from: tick.date)
            let month = Calendar.current.component(.month, from: tick.date)
            let night = hour < 6 || hour >= 21
            let glow = (6...8).contains(hour) || (18...20).contains(hour)
            let winter = month <= 2 || month == 12
            let tint: Color = night ? .indigo : glow ? .orange : winter ? .cyan : month >= 9 ? .orange : .mint
            let count = min(10, (store.data.finished[store.today]?.count ?? 0) + store.data.todos.filter { $0.doneOn == store.today }.count)
            GeometryReader { frame in
                let w = frame.size.width, h = frame.size.height
                LinearGradient(colors: [tint.opacity(night ? 0.4 : glow ? 0.27 : 0.12), .clear], startPoint: .top, endPoint: .center)
                if night {
                    ForEach(0..<28, id: \.self) { i in
                        Circle().fill(.white.opacity(0.55)).frame(width: 2, height: 2)
                            .position(x: w * CGFloat((i * 37) % 100) / 100, y: h * CGFloat((i * 19) % 31) / 100)
                    }
                } else {
                    Ellipse().fill(.white.opacity(0.14)).frame(width: w * 0.6, height: 36).blur(radius: 18)
                        .position(x: drift && !calm ? w * 0.74 : w * 0.26, y: h * 0.18)
                        .animation(calm ? nil : .easeInOut(duration: 45).repeatForever(), value: drift)
                        .onAppear { drift = true }
                }
                ForEach(0..<count, id: \.self) { i in
                    Image(systemName: winter || i % 2 == 0 ? "tree.fill" : "camera.macro")
                        .foregroundStyle(winter ? Color.white.opacity(0.62) : Color.mint.opacity(0.65))
                        .font(.system(size: i % 2 == 0 ? 22 : 14))
                        .position(x: i % 2 == 0 ? 9 : w - 9, y: h * (0.52 + CGFloat(i / 2) * 0.065))
                        .transition(calm ? .opacity : .scale.combined(with: .opacity))
                }
            }.animation(calm ? nil : .smooth, value: count)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct FirstDay: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var energy = 59.0
    @State private var habit = ""
    var body: some View {
        let n = Int(energy)
        ScrollView {
            VStack(spacing: 22) {
                Mascot(energy: energy).frame(width: 118)
                Text("Meet Charge").font(.display(38))
                Text("Slide to see how your day fits your energy. You can always change it later.")
                Text("\(n)%").font(.display(74)).foregroundStyle(energyColor(energy))
                Slider(value: $energy, in: 15...100, step: 1).tint(energyColor(energy)).accessibilityLabel("Starting energy")
                VStack(spacing: 12) {
                    LabeledContent("Reading", value: "\(Plan.read(n)) min")
                    LabeledContent("Study", value: "\(Plan.study(n)) min")
                    LabeledContent("Workout", value: "\(Plan.workout(n, rest: store.isRestDay)) min")
                }.panel()
                TextField("One daily habit (optional)", text: $habit).textFieldStyle(.roundedBorder)
                BigButton("Plan my day") {
                    let name = habit.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty { store.data.habits.append(Habit(title: name)) }
                    store.setEnergy(n); store.saveNow(); dismiss()
                }
                Button("Skip") { dismiss() }
            }.multilineTextAlignment(.center).padding(24)
        }.background { Backdrop() }
    }
}

struct EnergyScale: View {
    @ObservedObject var motion: EnergyMotion
    var body: some View {
        GeometryReader { g in
            ForEach([15, 50, 75, 100], id: \.self) { mark in
                let lit = abs(motion.shown - Double(mark)) <= 2
                Text("\(mark)%").font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(lit ? energyColor(Double(mark)) : Ink.soft)
                    .fixedSize()
                    .position(x: min(g.size.width - 21, 7 + (g.size.width - 25) * CGFloat(mark) / 100), y: 10)
            }
        }.frame(height: 20).dynamicTypeSize(...DynamicTypeSize.large).accessibilityHidden(true)
    }
}

struct EnergyPreview: View {
    @EnvironmentObject private var store: Store
    let energy: Int
    var body: some View {
        let before = store.layout
        let after = Store.layout(store.data.todos, today: store.today, energy: energy)
        let relevant = store.data.todos.filter { $0.doneOn == nil && $0.day <= store.today }
        let changed = relevant.filter { before[$0.id] != after[$0.id] }
        if !changed.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("If you release here").font(.headline)
                ForEach(changed) { task in
                    Text(task.title + " → " + Day.name(after[task.id] ?? store.today))
                }
                let staying = relevant.filter { after[$0.id] == store.today && before[$0.id] == store.today }
                if !staying.isEmpty { Text("Stays today · " + staying.map(\.title).joined(separator: ", ")).foregroundStyle(Ink.soft) }
            }.font(.subheadline).padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
    }
}

struct LaunchFlow: ViewModifier {
    @EnvironmentObject var store: Store
    @EnvironmentObject var route: MorningRoute
    @Binding var tab: Int
    @Binding var settings: Bool
    @State private var intro = false
    @State private var recap = false
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .onAppear { intro = store.newInstall }
            .sheet(isPresented: $intro) { FirstDay() }
            .sheet(isPresented: $recap) {
                Recap().onAppear { store.data.recapWeek = WeekReport(store.data, today: store.today).end; store.saveNow() }
            }
            .fullScreenCover(isPresented: $store.showFocus) {
                TimelineView(.periodic(from: .now, by: 1)) { TimerView(now: $0.date) }
            }
            .onChange(of: route.destination, initial: true) { _, id in
                guard let id else { return }
                route.destination = nil
                tab = 0
                if id == "timer" { store.showFocus = store.data.focus != nil }
                else if id.hasPrefix("morning.read"), let b = store.blocks.first(where: { $0.kind == .read }) { store.startFocus(b) }
                else { store.batteryRequest += 1 }
            }
            .task(id: "\(tab)-\(store.today)-\(phase)-\(store.data.focus == nil)-\(store.workoutActive)-\(settings)") {
                guard tab == 0, phase == .active, !store.demo, !store.workoutActive, !settings,
                      store.data.focus == nil, store.data.autoRecap != false else { return }
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, !intro, route.destination == nil else { return }
                let report = WeekReport(store.data, today: store.today)
                if !report.values.isEmpty && store.data.recapWeek != report.end { recap = true }
            }
            .task { await store.syncFocus() }
            .task(id: store.data.focus?.end) {
                guard let end = store.data.focus?.end else { return }
                try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
                guard !Task.isCancelled, var clock = store.data.focus, clock.end == end else { return }
                clock.remaining = 0; clock.end = nil
                store.data.focus = clock
                Feel.timerEnd(store.data)
                await store.syncFocus()
            }
    }
}
