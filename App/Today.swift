import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: Store
    /// Not observed here: only the number and the battery redraw on every frame
    @State private var motion = EnergyMotion(59)
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var open: Block?
    @State private var settings = false
    @State private var editing: Todo?
    @State private var event: Event?
    /// What's typed at the top of the day, and whether something with a time is a task instead of an event
    @State private var typed = ""
    @State private var asTask = false
    @FocusState private var adding: Bool

    enum Entry: Identifiable {
        case block(Block), todo(Todo), school, event(Event)
        var id: String { switch self { case .block(let b): return b.id; case .todo(let t): return t.id.uuidString; case .school: return "school"; case .event(let e): return e.id.uuidString } }
    }
    /// One line, with its own times where it has any
    struct Row: Identifiable {
        var entry: Entry, start: Int?, end = 0, done = false
        var id: String { entry.id }
    }
    struct Slot: Identifiable { var id: String; var start: Int; var end = 0; var rows: [Row] = [] }
    /// Sorts after everything with a time
    private static let whenever = 24 * 60

    /// The plan, with school, events and timed tasks in between
    private var slots: [Slot] {
        var all: [Slot] = []
        for p in store.plan {
            let entry: Entry
            switch p.part { case .block(let b): entry = .block(b); case .todo(let t): entry = .todo(t) }
            let start = p.start ?? Self.whenever
            let row = Row(entry: entry, start: p.start, end: p.end, done: store.isDone(p))
            // Parts right after each other share one time
            if let i = all.firstIndex(where: { p.moved ? $0.id.hasPrefix("moved") && ($0.start == start || $0.end == start) : $0.id == "home\(p.home)" }) {
                all[i].rows.append(row); all[i].end = p.end
            } else {
                all.append(Slot(id: (p.moved ? "moved" : "home") + "\(p.moved ? start : p.home)", start: start, end: p.end, rows: [row]))
            }
        }
        if School.on(store.today) == .school {
            let at = store.schoolStarts(store.today)
            all.append(Slot(id: "School", start: at, rows: [Row(entry: .school, start: at, end: School.ends)]))
        }
        for e in store.events(on: store.today) {
            all.append(Slot(id: e.id.uuidString, start: e.start ?? -1, rows: [Row(entry: .event(e), start: e.start, end: e.end ?? (e.start ?? 0) + 60)]))
        }
        for t in store.extras {
            if let at = t.start { all.append(Slot(id: t.id.uuidString, start: at, rows: [Row(entry: .todo(t), start: at, end: at + t.minutes, done: t.doneOn != nil)])) }
        }
        return all.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
    }
    private func time(_ start: Int, spoken: Bool = false) -> String {
        start < 0 ? "All day" : start >= Self.whenever ? "Any time" : spoken ? Day.clock(start) : Day.dial(start)
    }

    private var total: Int {
        store.blocks.reduce(0) { $0 + $1.minutes } + store.extras.reduce(0) { $0 + $1.minutes }
    }
    private var line: String {
        if store.data.energyByDay[store.today] == nil { return "Slide to set your energy." }
        return store.allDone ? "All done. The rest of the day is yours." : Plan.summary(store.data.energy)
    }
    private var moved: Int { store.data.todos.filter(store.wasMoved).count }

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        ScrollViewReader { page in
            Screen(title: nil) {
                HStack {
                    Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.subheadline.weight(.medium))
                    Spacer()
                    if !typeSize.isAccessibilitySize {
                        Text("Level \(store.level.number)").font(.subheadline.weight(.medium))
                            .padding(.horizontal, 10).padding(.vertical, 5).background(.black.opacity(0.25), in: Capsule())
                    }
                    Button { settings = true } label: { Image(systemName: "gearshape").font(.system(size: 17)).frame(width: 44, height: 44).contentShape(Circle()) }
                        .glassEffect(.regular.interactive(), in: .circle)
                        .buttonStyle(Press())
                        .accessibilityLabel("Settings")
                }
                .padding(.top, 4)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .bottom, spacing: 0) {
                        RollingNumber(motion: motion, size: 88)
                            .shadow(color: .black.opacity(0.32), radius: 6, y: 2)
                        Spacer(minLength: 6)
                        MovingMascot(motion: motion)
                    }
                    ZStack(alignment: .leading) { Text(line).font(.headline).lineLimit(typeSize.isAccessibilitySize ? 5 : 2, reservesSpace: !typeSize.isAccessibilitySize).fixedSize(horizontal: false, vertical: true).id(line).transition(.blurReplace) }
                        .animation(.smooth(duration: 0.35), value: line)
                }

                VStack(spacing: 8) {
                    BatteryControl(motion: motion) {
                        Feel.ready(store.data)
                    } done: {
                        store.setEnergy(Int(motion.line.rounded()))
                        Feel.tap(store.data)
                    }
                    // 15% sits under the lowest point the bar goes to, not under the empty edge
                    Text("100%").padding(.trailing, 18).frame(maxWidth: .infinity, alignment: .trailing)
                        .overlay {
                            GeometryReader { g in Text("15%").fixedSize().position(x: 7 + (g.size.width - 25) * 0.15, y: g.size.height / 2) }
                        }
                        .font(.footnote).foregroundStyle(.white.opacity(0.75)).accessibilityHidden(true)
                }

                // Once a minute, so "in 25 min" keeps counting
                TimelineView(.everyMinute) { clock in day(Day.now(clock.date), color, page) }
            }
            // Keeps what it understood, and Add, above the keyboard
            .onChange(of: adding) { _, on in if on { showAdder(page, after: 0.35) } }
            .onChange(of: typed) { _, _ in if adding { showAdder(page, after: 0.05) } }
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
        .sheet(item: $editing) { TodoEditor(todo: $0) }
        .sheet(item: $event) { EventEditor(event: $0) }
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

    private func showAdder(_ page: ScrollViewProxy, after wait: Double) {
        Task {
            try? await Task.sleep(for: .seconds(wait))
            withAnimation(.smooth(duration: 0.3)) { page.scrollTo("adder", anchor: .bottom) }
        }
    }

    private func day(_ now: Int, _ color: Color, _ page: ScrollViewProxy) -> some View {
        let slots = slots
        // The first thing that isn't over or done
        let next = slots.flatMap(\.rows).filter { $0.start != nil && !$0.done && $0.end > now }
            .min { ($0.start ?? Self.whenever) < ($1.start ?? Self.whenever) }
        // If there is no future timed item, offer a flexible task instead, not an all-day event.
        let focus = next ?? slots.lazy.flatMap(\.rows).first { row in
            guard row.start == nil && !row.done else { return false }
            switch row.entry { case .block, .todo: return true; case .school, .event: return false }
        }
        return VStack(alignment: .leading, spacing: 14) {
            Heading(text: "Your day", side: Day.length(total))
            completion(color)
            if let focus {
                focusRow(focus, now: now, color: color, page: page)
            }
            adder(color)
            if store.isBehind(at: now) {
                Hairline()
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Text("Replan from now?").font(.footnote).foregroundStyle(Ink.soft)
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(.smooth(duration: 0.45)) { store.catchUp(at: now) }
                        Feel.success(store.data)
                    } label: { Text("Catch up").font(.subheadline.weight(.semibold)).fixedSize(horizontal: true, vertical: true).padding(.horizontal, 16).frame(minHeight: 44).contentShape(Capsule()) }
                        .buttonStyle(Press())
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .transition(.opacity)
            }
            ForEach(slots) { slot in
                Hairline()
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(time(slot.start)).font(.system(.title3, weight: .semibold).monospacedDigit())
                        // Two rows can both say 7:30
                        if slot.start >= 0, slot.start < Self.whenever {
                            Text(slot.start < 12 * 60 ? "AM" : "PM").font(.caption2.weight(.medium)).foregroundStyle(Ink.soft)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(width: 52, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(time(slot.start, spoken: true))
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(slot.rows) { r in
                            let here = r.id == next?.id
                            VStack(alignment: .leading, spacing: 3) {
                                if here, let start = r.start {
                                    Text(start <= now ? "Now" : "In \(Day.length(start - now))")
                                        .font(.caption.weight(.bold)).foregroundStyle(color).contentTransition(.numericText())
                                }
                                row(r.entry, color)
                            }
                            .background { if here { RoundedRectangle(cornerRadius: 14).fill(color.opacity(0.16)).padding(-9) } }
                            // Over and not done steps back, but can still be done
                            .opacity(r.start != nil && r.end <= now && !r.done ? 0.6 : 1)
                            .id("plan-" + r.id)
                            .transition(.blurReplace)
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
        .animation(.smooth(duration: 0.35), value: next?.id)
    }

    private func completion(_ color: Color) -> some View {
        let blocks = store.blocks, tasks = store.extras
        let count = blocks.count + tasks.count
        let finished = blocks.filter(store.isDone).count + tasks.filter { $0.doneOn != nil }.count
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text("Plan progress").font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                Text("\(finished) of \(count) done").font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(Ink.soft).contentTransition(.numericText())
                    .accessibilityIdentifier("day-completion")
            }
            Meter(part: Double(finished) / Double(max(1, count)), color: color, height: 6)
        }
    }

    private func focusRow(_ row: Row, now: Int, color: Color, page: ScrollViewProxy) -> some View {
        let title: String
        switch row.entry {
        case .block(let b): title = b.title
        case .todo(let t): title = t.title
        case .event(let e): title = e.title
        case .school: title = "School"
        }
        let timing = row.start.map { start in
            start <= now ? "Happening now" : "Up next · " + Day.clock(start)
        } ?? "Next · Any time"
        let detail: String? = row.start.map { start in
            start > now ? "In " + Day.length(start - now) : "Started at " + Day.clock(start)
        }
        return Button {
            withAnimation(calm ? nil : .smooth(duration: 0.35)) {
                page.scrollTo("plan-" + row.id, anchor: .center)
            }
        } label: {
            HStack(spacing: 12) {
                Capsule().fill(color).frame(width: 4, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(timing).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                    Text(title).font(.headline).multilineTextAlignment(.leading)
                    if let detail { Text(detail).font(.caption).foregroundStyle(Ink.soft) }
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.down").foregroundStyle(color).accessibilityHidden(true)
            }
            .padding(12)
            .background { RoundedRectangle(cornerRadius: 15).fill(Ink.dark.opacity(0.58)) }
            .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(color.opacity(0.42), lineWidth: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .accessibilityIdentifier("jump-to-next")
        .accessibilityHint("Scrolls to this item in your schedule")
    }

    /// Type a sentence and see what it becomes before you add it
    private func adder(_ color: Color) -> some View {
        let read = Reader(typed)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill").foregroundStyle(color).accessibilityHidden(true)
                TextField("Add something", text: $typed, prompt: Text("Add something").foregroundStyle(Ink.soft))
                    .submitLabel(.done).focused($adding).onSubmit { add(read) }
            }
            .padding(.horizontal, 12).frame(minHeight: 46)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle()).onTapGesture { adding = true }
            if adding && typed.isEmpty {
                Text("Try “Dentist Tue 4pm”").font(.footnote).foregroundStyle(Ink.soft)
            }
            if !read.title.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    if read.timed {
                        Picker("Kind", selection: $asTask) { Text("Event").tag(false); Text("Task").tag(true) }.pickerStyle(.segmented)
                    }
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(read.title).font(.body.weight(.semibold))
                            Text(meaning(read)).font(.footnote).foregroundStyle(Ink.soft)
                        }
                        Spacer(minLength: 0)
                        Button { add(read) } label: { Text("Add").font(.headline).foregroundStyle(Ink.dark).padding(.horizontal, 8) }.buttonStyle(.glassProminent)
                    }
                }
                .transition(.opacity)
            }
        }
        .id("adder")
    }
    private func meaning(_ r: Reader) -> String {
        if r.due, let day = r.day { return "Homework, due " + Day.name(day).lowercasedIfRelative }
        var parts = [r.timed ? (asTask ? "Task" : "Event") : "To-do", Day.name(r.day ?? store.today).lowercasedIfRelative]
        if let at = r.start { parts.append(Day.clock(at) + (r.end.map { " to " + Day.clock($0) } ?? "")) }
        return parts.joined(separator: ", ")
    }
    private func add(_ r: Reader) {
        guard !r.title.isEmpty else { return }
        withAnimation(.smooth(duration: 0.4)) {
            if r.timed, !asTask {
                let new = r.event
                store.put(new)
                store.say("\(new.title) added, \(Day.name(new.day).lowercasedIfRelative)") { $0.data.events?.removeAll { $0.id == new.id } }
            } else {
                let new = r.todo
                store.put(new)
                store.say("\(new.title) added, " + (new.due.map { "due " + Day.name($0).lowercasedIfRelative } ?? Day.name(new.day).lowercasedIfRelative)) { $0.data.todos.removeAll { $0.id == new.id } }
            }
            typed = ""; asTask = false
        }
        hideKeyboard()
        Feel.success(store.data)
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
                .frame(minHeight: 44).contentShape(Rectangle())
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
            Button { event = e } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(e.title).font(.body.weight(.semibold)).foregroundStyle(color).multilineTextAlignment(.leading)
                    Spacer(minLength: 10)
                    if let end = e.end { Text("until \(Day.dial(end))").foregroundStyle(Ink.soft) }
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(Press())
        case .todo(let t):
            Button { withAnimation { store.toggle(t) } } label: {
                HStack(spacing: 10) {
                    Check(on: t.doneOn != nil, color: color).earns(10, when: t.doneOn != nil, color: color)
                    Text(t.title).strikethrough(t.doneOn != nil).opacity(t.doneOn == nil ? 1 : 0.55).multilineTextAlignment(.leading)
                    Spacer(minLength: 10)
                    Minutes(value: t.minutes).font(.system(.body)).foregroundStyle(Ink.soft)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(Press())
            .contextMenu {
                Button("Edit") { editing = t }
                if t.doneOn == nil {
                    Button("Move to tomorrow") {
                        withAnimation { store.move(t.id, to: store.today + 1) }
                        store.say("\(t.title) moved to tomorrow") { s in if let i = s.data.todos.firstIndex(where: { $0.id == t.id }) { s.data.todos[i] = t } }
                    }
                }
                Button("Delete", role: .destructive) { withAnimation { store.remove(t) } }
            }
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
    @State private var leaving = false
    private var total: Double { Double(block.minutes * 60) }
    private let beat = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        VStack(alignment: .leading, spacing: 20) {
            CloseButton {
                // Time you already put in isn't thrown away without asking
                if finished || total - left >= 30 { if ends != nil { startOrPause() }; leaving = true } else { close() }
            }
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
        .alert("Save your time?", isPresented: $leaving) {
            Button("Save \(count(spent, "minute"))") { complete() }
            Button("Don't save", role: .destructive) { close() }
            Button("Go back", role: .cancel) {}
        }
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
    private var spent: Int { max(1, Int(((total - left) / 60).rounded())) }
    private func complete() {
        let minutes = spent
        store.finish(block.kind, minutes: minutes, xp: minutes * 2)
        close()
    }
}

// MARK: - Run or walk

struct OutsideView: View {
    var block: Block
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 20
    @State private var calories = ""
    @State private var miles = ""

    private var tips: [String] {
        switch block.title {
        case "Run": return ["Walk the first two minutes", "Run slow enough to talk", "Walk breaks are fine", "Walk the last two minutes"]
        default: return ["Easy pace", "Leave the phone in your pocket"]
        }
    }
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                CloseButton { dismiss() }
                Text(block.title).font(.display(48))
                Text("Go for about \(count(block.minutes, "minute")), then log it here.").foregroundStyle(Ink.soft)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(tips.enumerated()), id: \.offset) { i, tip in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(i + 1)").font(.system(.body, weight: .semibold)).foregroundStyle(.tint)
                            Text(tip)
                        }
                    }
                }.panel()
                VStack(spacing: 14) {
                    Stepper(value: $minutes, in: 1...180) { Text(count(minutes, "minute")).contentTransition(.numericText(value: Double(minutes))) }
                    Hairline()
                    TextField("Calories (optional)", text: $calories, prompt: Text("Calories (optional)").foregroundStyle(Ink.soft)).keyboardType(.numberPad)
                    Hairline()
                    TextField("Miles (optional)", text: $miles, prompt: Text("Miles (optional)").foregroundStyle(Ink.soft)).keyboardType(.decimalPad)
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
        .clockSafe()
        .background { Backdrop() }
        .onAppear { minutes = block.minutes }
    }
}

// MARK: - Workout

struct WorkoutView: View {
    /// Kept as it was at the start, so a new day or a new energy can't change it halfway
    @State var session: Session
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
    /// Ended because something hurt
    @State private var stopped = false
    @State private var leaving = false
    @State private var began = Date()
    private let restTime = 60.0
    private let beat = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    private var step: Step { session.steps[at] }
    private var done: Int { logs.values.reduce(0) { $0 + $1.count } }

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                // Sets you already did aren't thrown away without asking
                CloseButton { if logs.isEmpty { dismiss() } else { leaving = true } }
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
            if restLeft == 0 { withAnimation { self.restEnds = nil }; Feel.timerEnd(store.data) }
        }
        .alert("Stop here for today", isPresented: $hurt) {
            Button("End workout") { withAnimation { restEnds = nil; over = true; stopped = true } }
            Button("I'm fine, go back", role: .cancel) {}
        } message: {
            Text("Pain, dizziness or trouble breathing means stop. Tell a parent or coach, and get help right away if it's bad or doesn't go away.")
        }
        .alert("Save this workout?", isPresented: $leaving) {
            Button("Save \(count(done, "set"))") { save(0) }
            Button("Don't save", role: .destructive) { dismiss() }
            Button("Go back", role: .cancel) {}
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
                    Text(count(reps, step.exercise.seconds ? "second" : "rep")).font(.title3.weight(.semibold)).contentTransition(.numericText(value: Double(reps)))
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
        Spacer()
        Text(done == 0 ? "Stopped" : "Done").font(.display(72, .medium))
        Text(count(done, "set") + " logged.").foregroundStyle(Ink.soft)
        Spacer()
        if done == 0 {
            BigButton("Close") { dismiss() }
        } else if stopped {
            // "Easy" or "Hard" says nothing about a workout that hurt
            Text("Your next workout stays the same. Take a rest day if it still hurts.").foregroundStyle(Ink.soft)
            BigButton("Save") { save(0) }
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
        store.finish(.workout, minutes: spent, xp: done * 6)
        dismiss()
    }
}
