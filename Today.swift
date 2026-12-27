import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: Store
    /// Not observed here: only the number and the battery redraw on every frame
    @State private var motion = EnergyMotion(59)
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var open: Block?
    @State private var settings = false

    enum Entry: Identifiable {
        case block(Block), todo(Todo), school, event(Event)
        var id: String { switch self { case .block(let b): return b.id; case .todo(let t): return t.id.uuidString; case .school: return "school"; case .event(let e): return e.id.uuidString } }
    }
    struct Slot: Identifiable { var id: String; var start: Int; var room = 0; var entries: [Entry] = [] }

    /// Reading before school, moving after school, homework in the evening. To-dos fill what's left. School and events sit in between.
    private var slots: [Slot] {
        var morning = Slot(id: "Morning", start: 7 * 60 + 30, room: 30)
        var after = Slot(id: "After school", start: 16 * 60, room: 60)
        var evening = Slot(id: "Evening", start: 20 * 60, room: 120)
        for b in store.blocks {
            switch b.kind {
            case .read: morning.entries.append(.block(b)); morning.room -= b.minutes
            case .workout, .outside: after.entries.append(.block(b)); after.room -= b.minutes
            case .study: evening.entries.append(.block(b)); evening.room -= b.minutes
            }
        }
        for t in store.extras where t.start == nil {
            if t.minutes <= morning.room { morning.entries.append(.todo(t)); morning.room -= t.minutes }
            else if t.minutes <= after.room { after.entries.append(.todo(t)); after.room -= t.minutes }
            else { evening.entries.append(.todo(t)); evening.room -= t.minutes }
        }
        var all = [morning, after, evening]
        if School.on(store.today) == .school { all.append(Slot(id: "School", start: store.schoolStarts(store.today), entries: [.school])) }
        for e in store.events(on: store.today) { all.append(Slot(id: e.id.uuidString, start: e.start ?? -1, entries: [.event(e)])) }
        for t in store.extras { if let at = t.start { all.append(Slot(id: t.id.uuidString, start: at, entries: [.todo(t)])) } }
        return all.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
    }

    private var total: Int {
        store.blocks.reduce(0) { $0 + $1.minutes } + store.extras.reduce(0) { $0 + $1.minutes }
    }
    private var line: String {
        if store.data.energyByDay[store.today] == nil { return "How much energy do you have today? Slide the battery." }
        return store.allDone ? "All done. The rest of the day is yours." : Plan.summary(store.data.energy)
    }
    private var moved: Int { store.data.todos.filter(store.wasMoved).count }

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        Screen(title: nil) {
            HStack {
                Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.subheadline.weight(.medium))
                Spacer()
                Text("Level \(store.level.number)").font(.subheadline.weight(.medium))
                Button { settings = true } label: { Image(systemName: "gearshape").font(.system(size: 17)).frame(width: 44, height: 44).contentShape(Circle()) }
                    .glassEffect(.regular.interactive(), in: .circle)
                    .buttonStyle(Press())
                    .accessibilityLabel("Settings")
            }
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 10) {
                RollingNumber(motion: motion, size: 132)
                ZStack(alignment: .leading) { Text(line).font(.title3.weight(.medium)).id(line).transition(.blurReplace) }
                    .animation(.smooth(duration: 0.35), value: line)
            }

            VStack(spacing: 8) {
                BatteryControl(motion: motion) {
                    Feel.ready(store.data)
                } done: {
                    store.setEnergy(Int(motion.line.rounded()))
                    Feel.tap(store.data)
                }
                HStack { Text("15%"); Spacer(); Text("100%") }
                    .font(.footnote).foregroundStyle(.white.opacity(0.75)).padding(.horizontal, 8)
            }

            VStack(alignment: .leading, spacing: 14) {
                Heading(text: "Your day", side: total >= 60 ? "\(total / 60) h \(total % 60) min" : "\(total) min")
                ForEach(slots) { slot in
                    if !slot.entries.isEmpty {
                        Hairline()
                        HStack(alignment: .top, spacing: 14) {
                            Text(slot.start < 0 ? "All day" : Day.dial(slot.start)).font(.system(.title3, weight: .semibold).monospacedDigit())
                                .frame(width: 52, alignment: .leading)
                                .accessibilityLabel(slot.start < 0 ? "All day" : Day.clock(slot.start))
                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(slot.entries) { entry in
                                    row(entry, color)
                                        .transition(.blurReplace)
                                }
                            }
                        }
                    }
                }
                if moved > 0 {
                    Hairline()
                    Text("\(moved) moved to later this week. Raise the battery to bring \(moved == 1 ? "it" : "them") back.")
                        .font(.footnote).foregroundStyle(Ink.soft).transition(.opacity)
                }
                if store.data.energy < 25 {
                    Hairline()
                    Text("Then rest.").font(.title3.weight(.medium)).foregroundStyle(Ink.soft).transition(.opacity)
                }
            }
            .panel()
            .animation(.smooth(duration: 0.45), value: store.data.energy)
        }
        .onAppear {
            motion.calm = calm
            motion.stepped = { e in Feel.step(e, store.data) }
            motion.changed = { e in store.setEnergy(e) }
            motion.set(store.data.energy)
        }
        .onChange(of: calm) { _, now in motion.calm = now }
        .fullScreenCover(item: $open) { b in
            switch b.kind {
            case .read, .study: TimerView(block: b)
            case .workout: WorkoutView(session: Trainer.session(store.data, day: store.today), minutes: b.minutes)
            case .outside: OutsideView(block: b)
            }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .task {
            guard store.demo else { return }
            switch UserDefaults.standard.string(forKey: "open") {
            case "workout": open = store.blocks.first { $0.kind == .workout }
            case "read": open = store.blocks.first { $0.kind == .read }
            case "drag":
                // Shows the quick-drag motion for the build check
                try? await Task.sleep(for: .seconds(3))
                motion.move(to: 18)
            default: break
            }
        }
    }

    @ViewBuilder private func row(_ entry: Entry, _ color: Color) -> some View {
        switch entry {
        case .block(let b):
            let done = store.isDone(b)
            Button { open = b } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.title).font(.body.weight(.semibold)).strikethrough(done).opacity(done ? 0.55 : 1)
                        Text(done ? "Done" : b.detail).font(.footnote).foregroundStyle(Ink.soft).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 10)
                    Minutes(value: b.minutes).font(.system(.body, weight: .semibold))
                        .foregroundStyle(done ? Ink.soft : color)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(Press())
        case .school:
            HStack(alignment: .firstTextBaseline) {
                Text("School")
                Spacer(minLength: 10)
                Text("until \(Day.dial(School.ends))")
            }
            .foregroundStyle(Ink.soft).accessibilityElement(children: .combine)
        case .event(let e):
            Text(e.title).font(.body.weight(.semibold)).foregroundStyle(color)
        case .todo(let t):
            Button { withAnimation { store.toggle(t) } } label: {
                HStack(spacing: 10) {
                    Check(on: t.doneOn != nil, color: color)
                    Text(t.title).strikethrough(t.doneOn != nil).opacity(t.doneOn == nil ? 1 : 0.55).multilineTextAlignment(.leading)
                    Spacer(minLength: 10)
                    Minutes(value: t.minutes).font(.system(.body)).foregroundStyle(Ink.soft)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(Press())
        }
    }
}

// MARK: - Reading and study timer

struct TimerView: View {
    var block: Block
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var ends: Date?
    @State private var left = 0.0
    @State private var finished = false
    private var total: Double { Double(block.minutes * 60) }
    private let beat = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        VStack(alignment: .leading, spacing: 20) {
            CloseButton { close() }
            Spacer()
            Text(block.title).font(.title2.weight(.semibold))
            Text(block.detail).foregroundStyle(Ink.soft)
            let secs = Int(left.rounded(.up))
            Text(String(format: "%d:%02d", secs / 60, secs % 60))
                .font(.display(128, .medium).monospacedDigit())
                .foregroundStyle(color)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy(duration: 0.3), value: secs)
                .minimumScaleFactor(0.6).lineLimit(1)
            Meter(part: left / max(1, total), color: color, height: 26)
            Spacer()
            if finished {
                Text("Time's up.").font(.title3.weight(.medium))
                finishButtons
            } else {
                BigButton(ends == nil ? (left < total ? "Keep going" : "Start") : "Pause") { startOrPause() }
                if ends == nil && total - left >= 30 { finishButtons }
            }
        }
        .padding(.horizontal, Card.side).padding(.vertical, 22)
        .background { Backdrop() }
        .onAppear { left = total }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onReceive(beat) { _ in
            guard let ends else { return }
            left = max(0, ends.timeIntervalSinceNow)
            if left == 0 {
                self.ends = nil; finished = true
                UIApplication.shared.isIdleTimerDisabled = false
                Feel.timerEnd(store.data)
            }
        }
    }
    /// Homework can be checked off right here
    @ViewBuilder private var finishButtons: some View {
        if block.kind == .study, let h = store.nextHomework {
            BigButton("Check off \(h.title)") { store.toggle(h); complete() }
            Button("Save time, not finished yet") { complete() }.foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 44)
        } else {
            BigButton("Save time") { complete() }
        }
    }
    private func startOrPause() {
        if ends == nil {
            ends = Date().addingTimeInterval(left)
            if store.data.reminders { Reminders.timer(block.title, in: left) }
        } else { ends = nil; Reminders.stopTimer() }
        UIApplication.shared.isIdleTimerDisabled = ends != nil
        Feel.tap(store.data)
    }
    private func close() { Reminders.stopTimer(); dismiss() }
    private func complete() {
        let minutes = max(1, Int(((total - left) / 60).rounded()))
        store.finish(block.kind, minutes: minutes, xp: minutes * 2)
        close()
    }
}

// MARK: - Run, walk or basketball

struct OutsideView: View {
    var block: Block
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 20
    @State private var calories = ""
    @State private var miles = ""

    private var tips: [String] {
        switch block.title {
        case "Basketball": return ["Dribble low, switching hands", "Layups from both sides", "Free throws and close shots", "Finish with your weak hand"]
        case "Run": return ["Walk the first two minutes", "Run slow enough to talk", "Walk breaks are fine", "Walk the last two minutes"]
        default: return ["Easy pace", "Leave the phone in your pocket"]
        }
    }
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                CloseButton { dismiss() }
                Text(block.title).font(.display(48))
                Text("Go for about \(block.minutes) minutes, then log it here.").foregroundStyle(Ink.soft)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(tips.enumerated()), id: \.offset) { i, tip in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(i + 1)").font(.system(.body, weight: .semibold)).foregroundStyle(.tint)
                            Text(tip)
                        }
                    }
                }.panel()
                VStack(spacing: 14) {
                    Stepper(value: $minutes, in: 1...180) { Text("\(minutes) minutes").contentTransition(.numericText(value: Double(minutes))) }
                    Hairline()
                    TextField("Calories (optional)", text: $calories).keyboardType(.numberPad)
                    if block.title != "Basketball" {
                        Hairline()
                        TextField("Miles (optional)", text: $miles).keyboardType(.decimalPad)
                    }
                }.panel()
                BigButton("Save") {
                    store.data.outside.append(OutsideLog(day: store.today, kind: block.title, minutes: minutes, calories: Int(calories),
                                                         miles: Double(miles.replacingOccurrences(of: ",", with: "."))))
                    store.finish(.outside, minutes: minutes, xp: min(60, minutes) * 2)
                    dismiss()
                }
            }
            .padding(.horizontal, Card.side).padding(.vertical, 22)
        }
        .scrollDismissesKeyboard(.interactively)
        .keyboardSafe()
        .background { Backdrop() }
        .onAppear { minutes = block.minutes }
    }
}

// MARK: - Workout

struct WorkoutView: View {
    var session: Session
    var minutes: Int
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var at = 0
    @State private var set = 1
    @State private var reps = 0
    @State private var weight = 0
    @State private var logs: [String: [SetLog]] = [:]
    @State private var restEnds: Date?
    @State private var restLeft = 0.0
    @State private var over = false
    @State private var hurt = false
    @State private var began = Date()
    private let restTime = 60.0
    private let beat = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    private var step: Step { session.steps[at] }

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                CloseButton { dismiss() }
                Spacer()
                if !over { Button("Something hurts") { hurt = true }.foregroundStyle(.white).buttonStyle(.glass).controlSize(.large) }
            }
            if over { summary } else { training(color) }
        }
        .padding(.horizontal, Card.side).padding(.vertical, 22)
        .background { Backdrop() }
        .onAppear { load(); UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onReceive(beat) { _ in
            guard let restEnds else { return }
            restLeft = max(0, restEnds.timeIntervalSinceNow)
            if restLeft == 0 { self.restEnds = nil; Feel.timerEnd(store.data) }
        }
        .alert("Stop here for today", isPresented: $hurt) {
            Button("End workout") { withAnimation { over = true } }
            Button("I'm fine, go back", role: .cancel) {}
        } message: {
            Text("Pain, dizziness or trouble breathing means stop. Tell a parent or coach, and get help right away if it's bad or doesn't go away.")
        }
    }

    @ViewBuilder private func training(_ color: Color) -> some View {
        Figure(exercise: step.exercise, color: color)
            .frame(maxWidth: .infinity)
            .id(step.id)
            .transition(.opacity)
        HStack(alignment: .firstTextBaseline) {
            Text(step.exercise.name).font(.display(38)).minimumScaleFactor(0.7).lineLimit(1)
            Spacer()
            Text("Set \(set) of \(step.sets)").foregroundStyle(Ink.soft).contentTransition(.numericText())
        }
        Text(step.exercise.cue)
        if let last = store.last(step.id) {
            Text("Last time: " + last.sets.map { "\($0.reps)" + ($0.weight > 0 ? " at \($0.weight) lb" : "") }.joined(separator: ", "))
                .font(.footnote).foregroundStyle(Ink.soft)
        }
        Spacer(minLength: 0)
        if restEnds != nil {
            VStack(alignment: .leading, spacing: 10) {
                Text("Rest \(Int(restLeft.rounded(.up)))").font(.title2.weight(.semibold).monospacedDigit()).contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: Int(restLeft.rounded(.up)))
                Meter(part: restLeft / restTime, color: color, height: 22)
            }.panel()
            BigButton("Skip rest") { withAnimation { restEnds = nil } }
        } else {
            VStack(spacing: 12) {
                Stepper(value: $reps, in: 0...100) {
                    Text("\(reps) " + (step.exercise.seconds ? "seconds" : "reps")).font(.title3.weight(.semibold)).contentTransition(.numericText(value: Double(reps)))
                }
                if step.exercise.weight > 0 {
                    Hairline()
                    Stepper(value: $weight, in: 0...store.data.maxWeight) {
                        Text("\(weight) lb").font(.title3.weight(.semibold)).contentTransition(.numericText(value: Double(weight)))
                    }
                }
            }
            .animation(.snappy, value: reps).animation(.snappy, value: weight)
            .panel()
            BigButton("Finish set") { next() }
        }
        Meter(part: Double(session.steps.prefix(at).reduce(0) { $0 + $1.sets } + set - 1) / Double(max(1, session.steps.reduce(0) { $0 + $1.sets })), color: color, height: 5)
    }

    @ViewBuilder private var summary: some View {
        let count = logs.values.reduce(0) { $0 + $1.count }
        Spacer()
        Text(count == 0 ? "Stopped" : "Done").font(.display(72, .medium))
        Text(count == 1 ? "1 set logged." : "\(count) sets logged.").foregroundStyle(Ink.soft)
        Spacer()
        if count == 0 {
            BigButton("Close") { dismiss() }
        } else {
            Text("How did that feel?").font(.title3.weight(.medium))
            Text("The trainer uses this to set your next workout.").foregroundStyle(Ink.soft)
            ForEach([("Easy", 1), ("Just right", 0), ("Hard", -1)], id: \.0) { name, change in
                Button { save(change) } label: { Text(name).font(.headline).frame(maxWidth: .infinity, minHeight: 34) }
                    .foregroundStyle(.white).buttonStyle(.glass).controlSize(.large)
            }
        }
    }

    private func load() { reps = step.reps; weight = step.weight }

    private func next() {
        logs[step.id, default: []].append(SetLog(reps: reps, weight: step.exercise.weight > 0 ? weight : 0))
        Feel.tap(store.data)
        withAnimation(.spring(duration: 0.4)) {
            if set < step.sets { set += 1 }
            else if at + 1 < session.steps.count { at += 1; set = 1; load() }
            else { over = true; return }
            restLeft = restTime
            restEnds = Date().addingTimeInterval(restTime)
        }
    }

    private func save(_ change: Int) {
        var d = store.data
        for s in session.steps { if let sets = logs[s.id] { d.exercises.append(ExerciseLog(day: store.today, exercise: s.id, sets: sets)) } }
        Trainer.learn(&d, Array(logs.keys), change)
        if let i = d.goals.firstIndex(where: { $0.unit == "push-ups" }), let sets = logs["pushup"] {
            d.goals[i].now = max(d.goals[i].now, sets.reduce(0) { $0 + $1.reps })
        }
        store.data = d
        let spent = min(90, max(1, Int(Date().timeIntervalSince(began) / 60)))
        store.finish(.workout, minutes: spent, xp: logs.values.reduce(0) { $0 + $1.count } * 6)
        dismiss()
    }
}
