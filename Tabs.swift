import SwiftUI
import Charts

// MARK: - To-Do

struct TodoRow: View {
    @EnvironmentObject private var store: Store
    var todo: Todo
    var edit: () -> Void
    private var note: String {
        var parts = ["\(todo.minutes) min"]
        if let due = todo.due { parts.append(due < store.today ? "overdue" : "due " + Day.name(due).lowercasedIfRelative) }
        if todo.important { parts.append("important") }
        if store.wasMoved(todo) { parts.append("moved from today") }
        return parts.joined(separator: ", ")
    }
    var body: some View {
        HStack(spacing: 12) {
            Button { withAnimation(.spring(duration: 0.4)) { store.toggle(todo) } } label: {
                Check(on: todo.doneOn != nil, color: energyColor(Double(store.data.energy))).frame(width: 34, height: 40).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(todo.doneOn == nil ? "Mark \(todo.title) done" : "Mark \(todo.title) not done")
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(todo.title).strikethrough(todo.doneOn != nil).multilineTextAlignment(.leading)
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .opacity(todo.doneOn == nil ? 1 : 0.6)
        .contextMenu {
            ForEach(0..<7, id: \.self) { i in
                Button("Move to \(Day.name(store.today + i).lowercasedIfRelative)") { withAnimation { store.move(todo.id, to: store.today + i) } }
            }
            Button("Delete", role: .destructive) { withAnimation { store.remove(todo) } }
        }
    }
}

struct TodoView: View {
    @EnvironmentObject private var store: Store
    @State private var text = ""
    @State private var editing: Todo?
    @FocusState private var typing: Bool

    var body: some View {
        Screen(title: "To-Do") {
            HStack(spacing: 10) {
                TextField("Add something for today", text: $text)
                    .focused($typing).submitLabel(.done).onSubmit(add)
                    .padding(.horizontal, 18).frame(height: 50)
                    .glassEffect(.regular.interactive(), in: .capsule)
                Button { if text.isEmpty { editing = Todo(day: store.today, homework: true) } else { add() } } label: {
                    Image(systemName: "plus").font(.system(size: 19, weight: .semibold)).frame(width: 50, height: 50)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(text.isEmpty ? "New homework" : "Add")
            }
            let today = store.todos(on: store.today)
            let open = today.filter { $0.doneOn == nil }, done = today.filter { $0.doneOn != nil }
            let later = (1...60).flatMap { store.todos(on: store.today + $0) }.filter { $0.doneOn == nil }
            list("Today", open, empty: "Nothing left today. Type above, or tap plus to add homework with a due date.")
            if !later.isEmpty { list("Later", later, empty: "") }
            if !done.isEmpty { list("Done today", done, empty: "") }
        }
        .sheet(item: $editing) { TodoEditor(todo: $0) }
    }

    private func list(_ title: String, _ items: [Todo], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(text: title, side: items.isEmpty ? "" : "\(items.reduce(0) { $0 + $1.minutes }) min")
            if items.isEmpty { Text(empty).foregroundStyle(.secondary) }
            ForEach(items) { t in
                Hairline()
                TodoRow(todo: t) { editing = t }
            }
        }
        .panel()
    }
    private func add() {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        withAnimation(.spring(duration: 0.4)) { store.put(Todo(title: title, day: store.today)) }
        text = ""
        typing = true
        Feel.tap(store.data)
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
                TextField("What is it?", text: $todo.title)
                Toggle("Homework", isOn: $todo.homework)
                Stepper("\(todo.minutes) minutes", value: $todo.minutes, in: 5...180, step: 5)
                DatePicker("Do it on", selection: Binding(get: { Day.date(todo.day) }, set: { todo.day = Day.index($0) }), displayedComponents: .date)
                Toggle("Has a due date", isOn: Binding(get: { todo.due != nil }, set: { todo.due = $0 ? store.today + 1 : nil }))
                if todo.due != nil {
                    DatePicker("Due", selection: Binding(get: { Day.date(todo.due ?? store.today) }, set: { todo.due = Day.index($0) }), displayedComponents: .date)
                }
                Section { Toggle("Important", isOn: $todo.important) } footer: { Text("Important things, and anything due tomorrow, stay on today even when your battery is low.") }
                if exists { Button("Delete", role: .destructive) { store.remove(todo); dismiss() } }
            }
            .navigationTitle(exists ? "Edit" : "New")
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
    @State private var over: Int?
    @State private var editing: Todo?

    var body: some View {
        Screen(title: "Week") {
            Text("Hold a task and drag it to another day.").foregroundStyle(.white.opacity(0.8))
            ForEach(0..<7, id: \.self) { i in
                let day = store.today + i
                let items = store.todos(on: day)
                VStack(alignment: .leading, spacing: 10) {
                    Heading(text: Day.name(day), side: Day.short(day))
                    if items.isEmpty { Text(store.data.restDays.contains(Day.weekday(day)) ? "Free. Rest day for workouts." : "Free").font(.subheadline).foregroundStyle(.secondary) }
                    ForEach(items) { t in
                        TodoRow(todo: t) { editing = t }
                            .draggable(t.id.uuidString) { Text(t.title).padding(12).background(.black.opacity(0.7), in: .capsule) }
                    }
                }
                .panel()
                .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.tint, lineWidth: over == day ? 2 : 0) }
                .scaleEffect(over == day ? 1.02 : 1)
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
        .sheet(item: $editing) { TodoEditor(todo: $0) }
    }
}

// MARK: - Better

struct BetterView: View {
    @EnvironmentObject private var store: Store
    @State private var habit = ""
    @State private var goal: Goal?
    @State private var answer = ""
    @State private var mood = 2
    static let moods = ["Rough", "Low", "Okay", "Good", "Great"]
    private static let questions = [
        "What went well today?", "What was hard, and what did you do about it?", "What did you learn today?",
        "Who helped you today, or who did you help?", "What do you want tomorrow to look like?",
        "What are you proud of this week?", "What gave you energy today?", "What drained you today?",
    ]
    private var question: String { Self.questions[abs(store.today) % Self.questions.count] }
    private var written: JournalEntry? { store.data.journal.last { $0.day == store.today } }
    private var color: Color { energyColor(Double(store.data.energy)) }

    var body: some View {
        Screen(title: "Better") {
            habits
            goals
            journal
        }
        .sheet(item: $goal) { GoalEditor(goal: $0) }
        .onAppear { if let w = written { answer = w.text; mood = w.mood } }
        .onChange(of: store.today) { _, _ in answer = ""; mood = 2 }
    }

    private var habits: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(text: "Habits", side: "\(store.data.habits.filter { $0.days.contains(store.today) }.count) of \(store.data.habits.count)")
            ForEach(store.data.habits) { h in
                Hairline()
                Button { flip(h) } label: {
                    HStack(spacing: 12) {
                        Check(on: h.days.contains(store.today), color: color)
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
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { Button("Delete", role: .destructive) { withAnimation { store.data.habits.removeAll { $0.id == h.id } } } }
            }
            Hairline()
            TextField("Add a habit", text: $habit).submitLabel(.done).onSubmit {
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
                            Text("\(g.now) of \(g.target) \(g.unit)").font(.footnote).foregroundStyle(.secondary).contentTransition(.numericText(value: Double(g.now)))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button {
                        guard let i = store.data.goals.firstIndex(where: { $0.id == g.id }), g.now < g.target else { return }
                        withAnimation(.snappy) { store.data.goals[i].now += 1 }
                        if g.now + 1 == g.target { Feel.success(store.data) } else { Feel.tap(store.data) }
                    } label: { Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).frame(width: 42, height: 42) }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("Add one to \(g.title)")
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
            TextField("Write a line or two", text: $answer, axis: .vertical).lineLimit(3...8)
            Hairline()
            Picker("How was today?", selection: $mood) {
                ForEach(0..<5, id: \.self) { Text(Self.moods[$0]).tag($0) }
            }
            .pickerStyle(.segmented)
            Button(written == nil ? "Save today" : "Update") { write() }
                .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && written == nil)
            ForEach(store.data.journal.filter { $0.day != store.today }.suffix(3).reversed()) { e in
                Hairline()
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(Day.name(e.day)), \(Self.moods[min(4, max(0, e.mood))].lowercased())").font(.footnote).foregroundStyle(.secondary)
                    Text(e.text)
                }
            }
        }
        .panel()
    }
    private func write() {
        var d = store.data
        if let i = d.journal.lastIndex(where: { $0.day == store.today }) {
            d.journal[i].text = answer; d.journal[i].mood = mood
        } else {
            d.journal.append(JournalEntry(day: store.today, mood: mood, question: question, text: answer)); d.xp += 10
        }
        withAnimation { store.data = d }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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
                TextField("Goal, like finish a book", text: $goal.title)
                TextField("Counted in, like chapters", text: $goal.unit)
                Stepper("Target: \(goal.target)", value: $goal.target, in: 1...1000)
                Stepper("Now: \(goal.now)", value: $goal.now, in: 0...1000)
                if exists { Button("Delete", role: .destructive) { store.data.goals.removeAll { $0.id == goal.id }; dismiss() } }
            }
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
    @EnvironmentObject private var store: Store
    @State private var grown = false
    private var days: [Int] { Array((store.today - 13)...store.today) }

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        let level = store.level
        Screen(title: "Progress") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Level \(level.number)").font(.system(size: 54, weight: .bold).width(.condensed)).contentTransition(.numericText())
                Meter(part: grown ? Double(level.into) / Double(level.size) : 0, color: color, height: 16)
                Text("\(level.size - level.into) XP to level \(level.number + 1). Finishing everything earns the same bonus on low days and full days.")
                    .font(.footnote).foregroundStyle(.white.opacity(0.8))
            }
            VStack(alignment: .leading, spacing: 12) {
                fact("Streak", store.streak == 1 ? "1 day" : "\(store.streak) days")
                Hairline()
                fact("Most push-ups in a workout", "\(store.bestPushUps)")
                Hairline()
                fact("Time put in, last 7 days", { let m = store.data.minutesByDay.filter { $0.key > store.today - 7 }.values.reduce(0, +); return "\(m / 60) h \(m % 60) min" }())
            }
            .panel()

            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "Energy", side: "Last 14 days")
                Chart(days, id: \.self) { d in
                    if let e = store.data.energyByDay[d] {
                        BarMark(x: .value("Day", Day.date(d), unit: .day), y: .value("Energy", grown ? e : 0), width: .fixed(12))
                            .foregroundStyle(energyColor(Double(e))).cornerRadius(4)
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxis { AxisMarks(values: [15, 59, 100]) }
                .chartXScale(domain: Day.date(store.today - 13)...Day.date(store.today + 1))
                .frame(height: 150)
            }
            .panel()

            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "Minutes finished", side: "Last 14 days")
                Chart(days, id: \.self) { d in
                    BarMark(x: .value("Day", Day.date(d), unit: .day), y: .value("Minutes", grown ? store.data.minutesByDay[d] ?? 0 : 0), width: .fixed(12))
                        .foregroundStyle(.white.opacity(0.85)).cornerRadius(4)
                }
                .chartXScale(domain: Day.date(store.today - 13)...Day.date(store.today + 1))
                .frame(height: 130)
            }
            .panel()

            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "Runs, walks and basketball")
                if store.data.outside.isEmpty { Text("Nothing logged yet.").foregroundStyle(.secondary) }
                ForEach(store.data.outside.suffix(8).reversed()) { o in
                    Hairline()
                    VStack(alignment: .leading, spacing: 2) {
                        fact(o.kind, "\(o.minutes) min")
                        let extra = [Day.short(o.day), o.miles.map { String(format: "%.1f miles", $0) }, o.calories.map { "\($0) calories" }].compactMap { $0 }
                        Text(extra.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .panel()
        }
        .onAppear { withAnimation(.spring(duration: 0.8)) { grown = true } }
        .onDisappear { grown = false }
    }
    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer()
            Text(value).font(.system(.title3, weight: .semibold).width(.condensed).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}
