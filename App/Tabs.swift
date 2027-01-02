import SwiftUI
import Charts

// MARK: - Tasks

struct TodoRow: View {
    @EnvironmentObject private var store: Store
    var todo: Todo
    var edit: () -> Void
    private var note: String {
        var parts = todo.start.map { [Day.clock($0)] } ?? []
        parts.append("\(todo.minutes) min")
        if let due = todo.due { parts.append(due < store.today ? "overdue" : "due " + Day.name(due).lowercasedIfRelative) }
        if todo.important { parts.append("important") }
        if store.wasMoved(todo) { parts.append("moved from today") }
        return parts.joined(separator: ", ")
    }
    var body: some View {
        HStack(spacing: 12) {
            Button { withAnimation(.spring(duration: 0.4)) { store.toggle(todo) } } label: {
                Check(on: todo.doneOn != nil, color: energyColor(Double(store.data.energy)))
                    .earns(10, when: todo.doneOn != nil, color: energyColor(Double(store.data.energy))).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(Press())
            .accessibilityLabel(todo.doneOn == nil ? "Mark \(todo.title) done" : "Mark \(todo.title) not done")
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(todo.title).strikethrough(todo.doneOn != nil).multilineTextAlignment(.leading)
                    Text(note).font(.footnote).foregroundStyle(Ink.soft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .opacity(todo.doneOn == nil ? 1 : 0.6)
            }
            .buttonStyle(Press())
        }
        .contextMenu {
            ForEach(0..<7, id: \.self) { i in
                Button("Move to \(Day.name(store.today + i).lowercasedIfRelative)") { withAnimation { store.move(todo.id, to: store.today + i) } }
            }
            Button("Delete", role: .destructive) { withAnimation { store.remove(todo) } }
        }
    }
}

struct TodoEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var todo: Todo
    private var exists: Bool { store.data.todos.contains { $0.id == todo.id } }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    TextField("What is it?", text: $todo.title, prompt: Text("What is it?").foregroundStyle(Ink.soft))
                    DatePicker("Date", selection: Binding(get: { Day.date(todo.day) }, set: { todo.day = Day.index($0) }), displayedComponents: .date)
                    Toggle("Set a time", isOn: Binding(get: { todo.start != nil }, set: { todo.start = $0 ? 17 * 60 : nil }))
                    if let start = todo.start {
                        DatePicker("Time", selection: Binding(get: { Day.moment(todo.day, start) }, set: { todo.start = Day.minute($0) }), displayedComponents: .hourAndMinute)
                    }
                    TextField("Notes", text: Binding(get: { todo.notes ?? "" }, set: { todo.notes = $0.isEmpty ? nil : $0 }), prompt: Text("Notes").foregroundStyle(Ink.soft), axis: .vertical).lineLimit(2...6)
                    Toggle("Homework", isOn: $todo.homework)
                    Stepper("\(todo.minutes) minutes", value: $todo.minutes, in: 5...180, step: 5)
                    Toggle("Has a due date", isOn: Binding(get: { todo.due != nil }, set: { todo.due = $0 ? store.today + 1 : nil }))
                    if todo.due != nil {
                        DatePicker("Due", selection: Binding(get: { Day.date(todo.due ?? store.today) }, set: { todo.due = Day.index($0) }), displayedComponents: .date)
                    }
                    Section { Toggle("Important", isOn: $todo.important) } footer: { Text("Important things, and anything due tomorrow, stay on today even when your battery is low.") }
                    if exists { Button("Delete", role: .destructive) { store.remove(todo); dismiss() } }
                }
                .listRowBackground(Color.white.opacity(0.12))
            }
            .cardForm()
            .navigationTitle(exists ? "Edit" : todo.start == nil ? "New to-do" : "New task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { store.put(todo); dismiss() }.disabled(todo.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Week

struct WeekView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var over: Int?
    @State private var editing: Todo?
    @State private var event: Event?
    @State private var open: Int?
    @State private var zoom = 0.0
    /// Where each date is on the screen. Not observed, so scrolling redraws nothing.
    private final class Places { var at: [Int: CGRect] = [:] }
    @State private var places = Places()
    @State private var from: CGRect?
    @State private var month = false
    @State private var talking = false
    /// The day picked in the calendar, opened once that is gone
    @State private var chosen: Int?
    @Namespace private var space

    var body: some View {
        ZStack {
            Screen(title: nil) {
                Text("Week").font(.display(36)).accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        Button { Feel.pick(store.data); month = true } label: {
                            Image(systemName: "calendar").font(.system(size: 19, weight: .medium))
                                .matchedTransitionSource(id: "month", in: space)
                                .frame(width: 44, height: 44).contentShape(Circle())
                        }
                        .buttonStyle(Press())
                        .accessibilityLabel("Calendar")
                        .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .leading) {
                        Button { Feel.pick(store.data); talking = true } label: { Image(systemName: "mic").font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44).contentShape(Circle()) }
                            .buttonStyle(Press())
                            .glassEffect(.regular.interactive(), in: .circle)
                            .accessibilityLabel("Say an event")
                    }
                    .padding(.top, 8)
                VStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        if i > 0 { Hairline() }
                        dayRow(store.today + i)
                    }
                }
                .panel()
                later
                Text("Tap a day to zoom in. Hold a task to drag it to another day.")
                    .font(.footnote).foregroundStyle(Ink.soft).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                    .padding(.bottom, 56)
            }
            .scaleEffect(1 + 0.12 * zoom)
            .opacity(1 - zoom)
            .allowsHitTesting(open == nil)
            .accessibilityHidden(open != nil)
            if open != nil {
                DayPage(picked: Binding(get: { open ?? store.today }, set: { open = $0 }), zoom: zoom, from: from,
                        editTask: { editing = $0 }, editEvent: { event = $0 },
                        ready: { withAnimation(calm ? .linear(duration: 0.15) : .smooth(duration: 0.55)) { zoom = 1 } }, close: close)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            AddDock { kind in
                let day = open ?? store.today
                switch kind {
                case .todo: editing = Todo(day: day)
                case .task: editing = Todo(day: day, start: 17 * 60)
                case .event: event = Event(day: day, start: 17 * 60, end: 18 * 60)
                }
            }
        }
        .sheet(item: $editing) { TodoEditor(todo: $0) }
        .sheet(item: $event) { EventEditor(event: $0) }
        .sheet(isPresented: $talking) { VoiceSheet() }
        .fullScreenCover(isPresented: $month, onDismiss: { if let day = chosen { chosen = nil; show(day) } }) {
            MonthPage { chosen = $0 }.navigationTransition(.zoom(sourceID: "month", in: space))
        }
        .task {
            guard store.demo else { return }
            switch UserDefaults.standard.string(forKey: "open") {
            case "day": show(store.today)
            case "month": month = true
            case "voice": talking = true
            case "event": event = Event(day: store.today, start: 17 * 60, end: 18 * 60)
            default: break
            }
        }
    }

    /// Open tasks after the seven days above
    @ViewBuilder private var later: some View {
        let items = store.data.todos.filter { $0.doneOn == nil && $0.day > store.today + 6 }.sorted { $0.day < $1.day }
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "Later")
                ForEach(items) { t in
                    Hairline()
                    Text(Day.date(t.day).formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.footnote).foregroundStyle(Ink.soft)
                    TodoRow(todo: t) { editing = t }
                }
            }
            .panel()
        }
    }

    private func show(_ day: Int) {
        guard open == nil else { return }
        Feel.pick(store.data)
        from = calm ? nil : places.at[day]
        open = day
    }
    /// Flies back to the day that is picked now, or just fades if it isn't in this week
    private func close() {
        Feel.pick(store.data)
        from = calm ? nil : open.flatMap { places.at[$0] }
        withAnimation(calm ? .linear(duration: 0.15) : .smooth(duration: 0.5)) { zoom = 0 } completion: { if zoom == 0 { open = nil } }
    }

    /// One day, centered: its date, school, then what's on it
    private func dayRow(_ day: Int) -> some View {
        let items = store.todos(on: day), events = store.events(on: day)
        let color = energyColor(Double(store.data.energy))
        return VStack(spacing: 10) {
            DateBlock(day: day, scale: DateBlock.inWeek)
                .foregroundStyle(day == store.today ? color : .white)
                .opacity(open == day ? 0 : 1)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if open == nil { places.at[day] = $0 } }
            SchoolLine(day: day, centered: true)
            if day == store.today { MoveBack(day: day) }
            ForEach(events) { e in EventRow(event: e, color: color) { event = e } }
            ForEach(items) { t in
                TodoRow(todo: t) { editing = t }
                    .draggable(t.id.uuidString) { Text(t.title).padding(12).background(.black.opacity(0.7), in: .capsule) }
            }
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background { RoundedRectangle(cornerRadius: 18).fill(color.opacity(over == day ? 0.28 : (day == store.today ? 0.09 : 0))).padding(.horizontal, -8) }
        .contentShape(Rectangle())
        .onTapGesture { show(day) }
        .accessibilityAction(named: "Open day") { show(day) }
        .animation(.spring(duration: 0.3), value: over)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first.flatMap(UUID.init(uuidString:)) else { return false }
            withAnimation(.spring(duration: 0.45)) { store.move(id, to: day) }
            Feel.tap(store.data)
            return true
        } isTargeted: { on in
            if on { over = day } else if over == day { over = nil }
        }
    }
}

// MARK: - Better

struct BetterView: View {
    @EnvironmentObject private var store: Store
    @State private var habit = ""
    @State private var goal: Goal?
    @State private var answer = ""
    @State private var mood = 2
    @State private var renaming: Habit?
    @State private var newName = ""
    @State private var everything = false
    @FocusState private var writing: Bool
    static let moods = ["Rough", "Low", "Okay", "Good", "Great"]
    private static let questions = [
        "What went well today?", "What was hard, and what did you do about it?", "What did you learn today?",
        "Who helped you today, or who did you help?", "What do you want tomorrow to look like?",
        "What are you proud of this week?", "What gave you energy today?", "What drained you today?",
    ]
    private static func question(_ day: Int) -> String { questions[abs(day) % questions.count] }
    private var question: String { Self.question(store.today) }
    private var written: JournalEntry? { store.data.journal.last { $0.day == store.today } }
    private var color: Color { energyColor(Double(store.data.energy)) }

    var body: some View {
        ScrollViewReader { page in
            Screen(title: "Better") {
                habits
                goals
                journal
            }
            .onChange(of: writing) { _, on in if on { showSave(page, after: 0.35) } }
            .onChange(of: answer) { _, _ in if writing { showSave(page, after: 0) } }
        }
        .sheet(item: $goal) { GoalEditor(goal: $0) }
        .onAppear {
            fileOldDraft()
            if let d = Draft.saved, !store.demo { answer = d.text; mood = d.mood } else if let w = written { answer = w.text; mood = w.mood }
        }
        .onChange(of: answer) { _, _ in keepDraft() }
        .onChange(of: mood) { _, _ in keepDraft() }
        .onChange(of: store.today) { _, _ in fileOldDraft(); answer = written?.text ?? ""; mood = written?.mood ?? 2 }
        .alert("Rename habit", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { h in
            TextField("Habit", text: $newName)
            Button("Save") {
                let t = newName.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty, let i = store.data.habits.firstIndex(where: { $0.id == h.id }) { store.data.habits[i].title = t }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// What you wrote but didn't save yet, kept in case the app closes
    private struct Draft: Codable {
        var day: Int, text: String, mood: Int
        private static let key = "journal.draft"
        static var saved: Draft? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Draft.self, from: $0) } }
        static func forget() { UserDefaults.standard.removeObject(forKey: key) }
        func keep() { if let raw = try? JSONEncoder().encode(self) { UserDefaults.standard.set(raw, forKey: Self.key) } }
    }
    private func keepDraft() {
        guard !store.demo else { return }
        if answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (written?.text == answer && written?.mood == mood) { Draft.forget() }
        else { Draft(day: store.today, text: answer, mood: mood).keep() }
    }
    /// The day ended before you pressed Save, so it goes into the journal under that day
    private func fileOldDraft() {
        guard !store.demo, let d = Draft.saved, d.day < store.today else { return }
        Draft.forget()
        write(d.text, d.mood, on: d.day)
    }

    /// Keeps the save button above the keyboard while you write
    private func showSave(_ page: ScrollViewProxy, after wait: Double) {
        Task {
            try? await Task.sleep(for: .seconds(wait))
            withAnimation(.smooth(duration: 0.3)) { page.scrollTo("save", anchor: .bottom) }
        }
    }

    private var habits: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(text: "Habits", side: "\(store.data.habits.filter { $0.days.contains(store.today) }.count) of \(store.data.habits.count)")
            if !store.data.habits.isEmpty {
                let done = store.data.habits.filter { $0.days.contains(store.today) }.count
                Meter(part: Double(done) / Double(store.data.habits.count), color: color, height: 6)
            }
            ForEach(store.data.habits) { h in
                Hairline()
                Button { flip(h) } label: {
                    HStack(spacing: 12) {
                        Check(on: h.days.contains(store.today), color: color).earns(5, when: h.days.contains(store.today), color: color)
                        Text(h.title).multilineTextAlignment(.leading)
                        Spacer()
                        // The last seven days
                        HStack(alignment: .bottom, spacing: 4) {
                            ForEach(0..<7, id: \.self) { i in
                                let on = h.days.contains(store.today - 6 + i)
                                Capsule().fill(on ? color : .white.opacity(0.2)).frame(width: 5, height: on ? 20 : 8)
                            }
                        }
                        .animation(.spring(duration: 0.4), value: h.days)
                        .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(Press())
                .accessibilityValue(h.days.contains(store.today) ? "Done today" : "Open today")
                .contextMenu {
                    Button("Rename") { newName = h.title; renaming = h }
                    Button("Delete", role: .destructive) { withAnimation { store.remove(h) } }
                }
            }
            Hairline()
            TextField("Add a habit", text: $habit, prompt: Text("Add a habit").foregroundStyle(Ink.soft)).submitLabel(.done).onSubmit {
                let t = habit.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { withAnimation { store.data.habits.append(Habit(title: t)) } }
                habit = ""
            }
        }
        .panel()
    }
    private func flip(_ h: Habit) {
        guard let i = store.data.habits.firstIndex(where: { $0.id == h.id }) else { return }
        var d = store.data
        if d.habits[i].days.remove(store.today) != nil { d.xp = max(0, d.xp - 5) } else { d.habits[i].days.insert(store.today); d.xp += 5 }
        store.data = d
        Feel.tap(store.data)
    }

    private var goals: some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading(text: "Goals and skills")
            ForEach(store.data.goals) { g in
                Hairline()
                HStack(spacing: 14) {
                    Button { goal = g } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(g.title).multilineTextAlignment(.leading)
                            Meter(part: Double(g.now) / Double(max(1, g.target)), color: color)
                            Text("\(g.now) of \(g.target) \(g.unit)").font(.footnote).foregroundStyle(Ink.soft).contentTransition(.numericText(value: Double(g.now)))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(Press())
                    Button {
                        guard let i = store.data.goals.firstIndex(where: { $0.id == g.id }), g.now < g.target else { return }
                        withAnimation(.snappy) { store.data.goals[i].now += 1 }
                        if g.now + 1 == g.target { Feel.success(store.data) } else { Feel.tap(store.data) }
                    } label: {
                        Image(systemName: g.now < g.target ? "plus" : "checkmark").font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(g.now < g.target ? .white : color)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 44, height: 44)
                    }
                        .buttonStyle(Press())
                        .glassEffect(.regular.interactive(g.now < g.target), in: .circle)
                        .allowsHitTesting(g.now < g.target)
                        .accessibilityLabel(g.now < g.target ? "Add one to \(g.title)" : "\(g.title), reached")
                }
            }
            Hairline()
            Button("Add a goal") { goal = Goal() }
        }
        .panel()
    }

    private var journal: some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading(text: "Journal", side: written == nil ? "" : "Saved")
            Text(question).font(.title3.weight(.medium))
            TextField("Answer", text: $answer, prompt: Text("Write a line or two").foregroundStyle(Ink.soft), axis: .vertical).lineLimit(3...8).focused($writing)
            Hairline()
            Picker("How was today?", selection: $mood) {
                ForEach(0..<5, id: \.self) { Text(Self.moods[$0]).tag($0) }
            }
            .pickerStyle(.segmented)
            Button(written == nil ? "Save today" : "Update") { write() }
                .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && written == nil)
                .id("save")
            let older = Array(store.data.journal.filter { $0.day != store.today }.reversed())
            ForEach(everything ? older : Array(older.prefix(3))) { e in
                Hairline()
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(Day.name(e.day)), \(Self.moods[min(4, max(0, e.mood))].lowercased())").font(.footnote).foregroundStyle(Ink.soft)
                    Text(e.text)
                }
            }
            if older.count > 3 {
                Hairline()
                Button(everything ? "Show fewer" : "Show all \(older.count)") { withAnimation(.smooth(duration: 0.35)) { everything.toggle() } }
            }
        }
        .panel()
    }
    private func write(_ text: String, _ mood: Int, on day: Int) {
        var d = store.data
        if let i = d.journal.lastIndex(where: { $0.day == day }) {
            d.journal[i].text = text; d.journal[i].mood = mood
        } else {
            d.journal.append(JournalEntry(day: day, mood: mood, question: Self.question(day), text: text)); d.xp += 10
        }
        withAnimation { store.data = d }
    }
    private func write() {
        write(answer, mood, on: store.today)
        Draft.forget()
        hideKeyboard()
        Feel.success(store.data)
    }
}

struct GoalEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var goal: Goal
    private var exists: Bool { store.data.goals.contains { $0.id == goal.id } }
    var body: some View {
        NavigationStack {
            Form {
                Group {
                    TextField("Goal, like finish a book", text: $goal.title, prompt: Text("Goal, like finish a book").foregroundStyle(Ink.soft))
                    TextField("Counted in, like chapters", text: $goal.unit, prompt: Text("Counted in, like chapters").foregroundStyle(Ink.soft))
                    Stepper("Target: \(goal.target)", value: $goal.target, in: 1...1000)
                    Stepper("Now: \(goal.now)", value: $goal.now, in: 0...1000)
                    if exists { Button("Delete", role: .destructive) { withAnimation { store.remove(goal) }; dismiss() } }
                }
                .listRowBackground(Color.white.opacity(0.12))
            }
            .cardForm()
            .navigationTitle(exists ? "Edit goal" : "New goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let i = store.data.goals.firstIndex(where: { $0.id == goal.id }) { store.data.goals[i] = goal } else { store.data.goals.append(goal) }
                        dismiss()
                    }.disabled(goal.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Progress

struct ProgressTab: View {
    var active: Bool
    @EnvironmentObject private var store: Store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var grown = false
    @State private var touched: Date?
    private var days: [Int] { Array((store.today - 13)...store.today) }

    var body: some View {
        Screen(title: "Progress") {
            VStack(alignment: .leading, spacing: 12) {
                streak
                Hairline()
                fact("Longest streak", store.bestStreak == 1 ? "1 day" : "\(store.bestStreak) days")
                Hairline()
                Heading(text: "Last 7 days")
                fact("Time spent", Day.length(store.data.minutesByDay.filter { $0.key > store.today - 7 }.values.reduce(0, +)))
                Hairline()
                fact("Previous week", Day.length(store.data.minutesByDay.filter { $0.key <= store.today - 7 && $0.key > store.today - 14 }.values.reduce(0, +)))
                Hairline()
                fact("Tasks done", "\(store.data.todos.filter { ($0.doneOn ?? 0) > store.today - 7 }.count)")
                let charge = store.data.energyByDay.filter { $0.key > store.today - 7 && $0.key <= store.today }.values
                if !charge.isEmpty {
                    Hairline()
                    fact("Average energy", "\(charge.reduce(0, +) / charge.count)%")
                }
            }
            .panel()
            energyCheckIns
            keptUp

            VStack(alignment: .leading, spacing: 12) {
                let picked = touched.map(Day.index)
                Heading(text: "Last 14 days", side: picked.map { d in
                    "\(Day.short(d)): \(store.data.minutesByDay[d] ?? 0) min" + (store.data.energyByDay[d].map { " at \($0)%" } ?? "")
                } ?? "")
                Chart(days, id: \.self) { d in
                    BarMark(x: .value("Day", Day.date(d), unit: .day), y: .value("Minutes", grown ? store.data.minutesByDay[d] ?? 0 : 0), width: .ratio(0.62))
                        .foregroundStyle(energyColor(Double(store.data.energyByDay[d] ?? 15)))
                        .opacity(picked == nil || picked == d ? 1 : 0.4)
                        .cornerRadius(5)
                }
                .chartXSelection(value: $touched)
                // The same scale while the bars grow, so the numbers beside them stay put
                .chartYScale(domain: 0...max(30, days.compactMap { store.data.minutesByDay[$0] }.max() ?? 0))
                .chartXScale(domain: Day.date(store.today - 13)...Day.date(store.today + 1))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true).foregroundStyle(Ink.soft) }
                }
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(Ink.line)
                        AxisValueLabel().foregroundStyle(Ink.soft)
                    }
                }
                .frame(height: 170)
                Text("Taller bars mean more minutes. The color is that day's battery. Touch a bar for details.")
                    .font(.footnote).foregroundStyle(Ink.soft)
            }
            .panel()

            pushUps
            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "Runs and walks")
                if store.data.outside.isEmpty { Text("Nothing logged yet.").foregroundStyle(Ink.soft) }
                ForEach(store.data.outside.suffix(8).reversed()) { o in
                    Hairline()
                    VStack(alignment: .leading, spacing: 2) {
                        fact(o.kind, "\(o.minutes) min")
                        let extra = [Day.short(o.day), o.miles.map { String(format: "%.1f miles", $0) }, o.calories.map { "\($0) calories" }].compactMap { $0 }
                        Text(extra.joined(separator: ", ")).font(.footnote).foregroundStyle(Ink.soft)
                    }
                }
            }
            .panel()
        }
        .onChange(of: active, initial: true) { _, on in
            if on { withAnimation(.smooth(duration: 0.8)) { grown = true } } else { grown = false }
        }
    }
    /// A short, readable history of self-reported energy. Missing data is never treated as low energy.
    private var energyCheckIns: some View {
        let logged = days.filter { store.data.energyByDay[$0] != nil }.count
        let columns = typeSize.isAccessibilitySize ? 3 : 7
        return VStack(alignment: .leading, spacing: 12) {
            Heading(text: "Energy check-ins", side: "\(logged) of 14 days")
            ForEach(Array(stride(from: 0, to: days.count, by: columns)), id: \.self) { start in
                HStack(spacing: 4) {
                    ForEach(Array(days.dropFirst(start).prefix(columns)), id: \.self) { day in
                        energyDay(day)
                    }
                }
            }
            Text("Your last 14 days. A dash means no battery recorded, not low energy.")
                .font(.footnote).foregroundStyle(Ink.soft)
        }
        .panel()
        .accessibilityIdentifier("energy-check-ins")
    }

    private func energyDay(_ day: Int) -> some View {
        let energy = store.data.energyByDay[day]
        let today = day == store.today
        return VStack(spacing: 4) {
            Text(Day.date(day).formatted(.dateTime.weekday(.narrow)))
                .font(.caption2.weight(today ? .bold : .medium)).foregroundStyle(today ? .white : Ink.soft)
            Text(energy.map { "\($0)%" } ?? "–")
                .font(.system(.caption2, design: .rounded).weight(.semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.65)
                .foregroundStyle(energy == nil ? Ink.soft : Ink.dark)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background { RoundedRectangle(cornerRadius: 7).fill(energy.map { energyColor(Double($0)) } ?? .white.opacity(0.11)) }
                .overlay { if today { RoundedRectangle(cornerRadius: 7).strokeBorder(.white, lineWidth: 1.5) } }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Day.short(day) + (energy.map { ", battery \($0) percent" } ?? ", not recorded"))
    }

    /// The number that brings you back, and the week behind it
    private var streak: some View {
        let color = energyColor(Double(store.data.energy))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: "\(store.streak)").font(.display(72, .medium).monospacedDigit()).foregroundStyle(color)
                Text("day streak").font(.title3.weight(.medium))
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 0) {
                ForEach((store.today - 6)...store.today, id: \.self) { d in
                    VStack(spacing: 6) {
                        Check(on: store.wasActive(d), color: color)
                        Text(Day.date(d).formatted(.dateTime.weekday(.narrow))).font(.footnote).foregroundStyle(d == store.today ? .white : Ink.soft)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Day.name(d) + (store.wasActive(d) ? ", done" : ", nothing yet"))
                }
            }
            Text("One missed day is safe. Two in a row start it over.").font(.footnote).foregroundStyle(Ink.soft)
        }
    }
    /// On how many of the last seven days you did each thing
    private var keptUp: some View {
        let week = (store.today - 6)...store.today, color = energyColor(Double(store.data.energy))
        let kinds: [(String, BlockKind)] = [("Reading", .read), ("Workout", .workout), ("Outside", .outside), ("Studying", .study)]
        let rows = kinds.map { name, kind in (name, week.filter { store.data.finished[$0]?.contains(kind.rawValue) ?? false }.count) }
            + store.data.habits.map { h in (h.title, week.filter { h.days.contains($0) }.count) }
        return VStack(alignment: .leading, spacing: 14) {
            Heading(text: "What you kept up", side: "Last 7 days")
            ForEach(rows.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text(rows[i].0); Spacer(minLength: 10); Text("\(rows[i].1) of 7").foregroundStyle(Ink.soft) }
                    Meter(part: grown ? Double(rows[i].1) / 7 : 0, color: color, height: 8)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .panel()
    }
    private var pushUps: some View {
        let logs = Array(store.data.exercises.filter { $0.exercise == "pushup" && !$0.sets.isEmpty }.suffix(12)), color = energyColor(Double(store.data.energy))
        return VStack(alignment: .leading, spacing: 12) {
            Heading(text: "Push-ups per workout", side: logs.isEmpty ? "" : "Best \(store.bestPushUps)")
            if logs.count < 2 {
                Text("Your line starts after two workouts with push-ups.").foregroundStyle(Ink.soft)
            } else {
                Chart(Array(logs.enumerated()), id: \.element.id) { i, log in
                    let total = log.sets.reduce(0) { $0 + $1.reps }
                    LineMark(x: .value("Workout", i + 1), y: .value("Push-ups", grown ? total : 0)).interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    PointMark(x: .value("Workout", i + 1), y: .value("Push-ups", grown ? total : 0)).symbolSize(60)
                }
                .foregroundStyle(color)
                .chartYScale(domain: 0...max(10, logs.map { $0.sets.reduce(0) { $0 + $1.reps } }.max() ?? 0))
                // From edge to edge, also with only two workouts
                .chartXScale(domain: 1...logs.count, range: .plotDimension(padding: 8))
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(Ink.line)
                        AxisValueLabel().foregroundStyle(Ink.soft)
                    }
                }
                .frame(height: 140)
            }
        }
        .panel()
    }
    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer()
            Text(value).font(.system(.title3, weight: .semibold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - XP

struct XPTab: View {
    var active: Bool
    @EnvironmentObject private var store: Store
    @State private var grown = false
    /// The pathway: a new rank at each of these levels
    private static let ranks = [(1, "Trailhead"), (5, "Explorer"), (10, "Hiker"), (25, "Climber"), (50, "Mountaineer"), (100, "Summit")]
    static func rank(_ level: Int) -> String { ranks.last { $0.0 <= level }?.1 ?? "" }

    private struct Way: Identifiable { var id: String; var name: String; var worth: String; var done: Bool }
    /// What still earns XP today, with the same amounts the app really gives
    private var ways: [Way] {
        var list = store.blocks.map { b in
            Way(id: b.id, name: b.title, worth: b.kind == .workout ? "6 a set" : "2 a minute", done: store.isDone(b))
        }
        let tasks = store.todos(on: store.today), habits = store.data.habits
        if !tasks.isEmpty {
            let done = tasks.filter { $0.doneOn != nil }.count
            list.append(Way(id: "tasks", name: "To-dos, \(done) of \(tasks.count)", worth: "10 each", done: done == tasks.count))
        }
        if !habits.isEmpty {
            let done = habits.filter { $0.days.contains(store.today) }.count
            list.append(Way(id: "habits", name: "Habits, \(done) of \(habits.count)", worth: "5 each", done: done == habits.count))
        }
        list.append(Way(id: "journal", name: "Journal", worth: "10", done: store.data.journal.contains { $0.day == store.today }))
        list.append(Way(id: "bonus", name: "Finish your day's plan", worth: "50", done: store.data.bonusDays.contains(store.today)))
        return list
    }

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        let level = store.level
        let rank = Self.rank(level.number)
        Screen(title: "XP") {
            ZStack {
                Circle().stroke(.white.opacity(0.16), lineWidth: 16)
                Circle().trim(from: 0, to: grown ? max(0.004, Double(level.into) / Double(level.size)) : 0.004)
                    .stroke(color, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.smooth(duration: 0.9), value: level.into)
                VStack(spacing: 0) {
                    Text("Level").font(.headline).foregroundStyle(Ink.soft)
                    Text(verbatim: "\(level.number)").font(.display(104, .medium).monospacedDigit()).foregroundStyle(color)
                        .contentTransition(.numericText(value: Double(level.number)))
                        .animation(.smooth(duration: 0.5), value: level.number)
                    Text(rank).font(.title3.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: 165)
                }
                .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
            }
            .frame(width: 244, height: 244)
            .padding(8)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: 12) {
                fact("To level \(level.number + 1)", "\(level.size - level.into) XP")
                Hairline()
                fact("Earned today", "\(max(0, store.data.xpByDay?[store.today] ?? 0)) XP")
                Hairline()
                fact("All time", "\(store.data.xp) XP")
            }
            .panel()

            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "How to level up today")
                ForEach(ways) { w in
                    Hairline()
                    HStack(spacing: 12) {
                        Check(on: w.done, color: color)
                        Text(w.name).opacity(w.done ? 0.6 : 1)
                        Spacer(minLength: 10)
                        Text(w.worth).font(.system(.body, weight: .semibold).monospacedDigit()).foregroundStyle(w.done ? Ink.soft : color)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(w.name), \(w.worth) XP" + (w.done ? ", done" : ""))
                }
            }
            .panel()

            VStack(alignment: .leading, spacing: 16) {
                Heading(text: "Your pathway")
                VStack(spacing: 0) {
                    ForEach(Self.ranks.indices, id: \.self) { stop($0, level.number, color) }
                }
            }
            .panel()
        }
        .onChange(of: active, initial: true) { _, on in
            if on { withAnimation(.smooth(duration: 0.9)) { grown = true } } else { grown = false }
        }
    }
    /// One stop on the pathway, with the stretch of road to the next one filling up as you go
    private func stop(_ i: Int, _ now: Int, _ color: Color) -> some View {
        let (level, name) = Self.ranks[i]
        let next = i + 1 < Self.ranks.count ? Self.ranks[i + 1].0 : nil
        let reached = now >= level, here = reached && now < (next ?? .max)
        let start = Store.xpNeeded(for: level)
        let road = next.map { min(1, max(0, Double(store.data.xp - start) / Double(Store.xpNeeded(for: $0) - start))) } ?? 0
        return HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Text(verbatim: "\(level)").font(.system(size: 17, weight: .semibold).monospacedDigit())
                    .foregroundStyle(reached ? Ink.dark : .white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(reached ? color : .white.opacity(0.14)))
                    .overlay { if here { Circle().stroke(.white, lineWidth: 2.5).padding(-4) } }
                if next != nil {
                    Capsule().fill(.white.opacity(0.16)).frame(width: 5, height: 46)
                        .overlay(alignment: .top) { Capsule().fill(color).frame(height: 46 * (grown ? road : 0)) }
                        .padding(.vertical, 7)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.title3.weight(.semibold)).opacity(reached ? 1 : 0.8)
                Text(here ? "You are here, level \(now)" : reached ? "Reached" : "Level \(level), \((start - store.data.xp).formatted()) XP to go")
                    .font(.footnote).foregroundStyle(Ink.soft)
            }
            .frame(minHeight: 44)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(level), \(name). " + (here ? "You are here." : reached ? "Reached." : "\(start - store.data.xp) XP to go."))
    }
    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer()
            Text(value).font(.system(.title3, weight: .semibold).monospacedDigit()).contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
    }
}
