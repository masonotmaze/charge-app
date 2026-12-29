import SwiftUI

// MARK: - One day, zoomed in from Week

/// The day's name over its number. Week shows it smaller, and it grows as it flies to the top.
struct DateBlock: View {
    var day: Int
    /// Compared with its size on the day page
    static let inWeek = 0.7
    var scale = 1.0
    var body: some View {
        VStack(spacing: 0) {
            Text(abs(day - Day.today) < 2 ? Day.name(day) : Day.weekdayName(day)).font(.display(26 * scale, .medium))
            Text(Day.date(day).formatted(.dateTime.day())).font(.display(76 * scale)).contentTransition(.numericText(value: Double(day)))
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Day.name(day) + ", " + Day.short(day))
    }
}

struct DayPage: View {
    @EnvironmentObject private var store: Store
    @Binding var picked: Int
    /// 0 is the row in Week, 1 is this page
    var zoom: Double
    /// Where the date sits in Week, if that day is on it
    var from: CGRect?
    var editTask: (Todo) -> Void
    var editEvent: (Event) -> Void
    var ready: () -> Void
    var close: () -> Void
    @State private var home: CGRect?

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        let shift = 1 - zoom
        ScrollView(showsIndicators: false) {
            VStack(spacing: 20) {
                HStack {
                    CloseButton(action: close)
                    Spacer()
                }
                .opacity(zoom)
                // The date flies here from its place in the week
                DateBlock(day: picked)
                    .foregroundStyle(picked == store.today ? color : .white)
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 1)
                    .scaleEffect(1 - shift * (1 - DateBlock.inWeek))
                    .offset(x: flight.width * shift, y: flight.height * shift)
                    .opacity(home == nil ? 0 : from == nil ? zoom : 1)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { now in
                        let first = home == nil
                        home = now
                        if first { DispatchQueue.main.async(execute: ready) }
                    }
                    .zIndex(1)
                VStack(spacing: 20) {
                    MoveBack(day: picked)
                    anyTime
                    HoursView(day: picked, color: color, editTask: editTask, editEvent: editEvent)
                }
                .scaleEffect(0.86 + 0.14 * zoom, anchor: .top)
                .offset(y: flight.height * 0.5 * shift)
                .opacity(zoom)
            }
            .padding(.horizontal, Card.side).padding(.top, 8).padding(.bottom, 84)
        }
    }
    /// How far the date is from its place in the week
    private var flight: CGSize {
        guard let home, let from else { return .zero }
        return CGSize(width: from.midX - home.midX, height: from.midY - home.midY)
    }

    /// School or the reason there's none, then everything without a set time
    private var anyTime: some View {
        VStack(alignment: .leading, spacing: 12) {
            SchoolLine(day: picked)
            if School.on(picked) == .school {
                Toggle("Late start, \(Day.clock(School.lateStart))", isOn: Binding(get: { store.isLate(picked) }, set: { on in
                    withAnimation(.smooth(duration: 0.35)) { store.setLate(picked, on) }
                    Feel.pick(store.data)
                }))
            }
            ForEach(store.events(on: picked).filter { $0.start == nil }) { e in
                Hairline()
                EventRow(event: e, color: energyColor(Double(store.data.energy))) { editEvent(e) }
            }
            ForEach(store.todos(on: picked).filter { $0.start == nil }) { t in
                Hairline()
                TodoRow(todo: t) { editTask(t) }
            }
        }
        .panel()
    }
}

// MARK: - The calendar behind the dot in Week

struct MonthPage: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    /// Called with the day you tap, just before the calendar closes
    var pick: (Int) -> Void
    @State private var month = Date()
    @State private var forward = true
    private let cal = Calendar.current

    /// Full weeks around the month. Days outside it are nil.
    private var weeks: [[Int?]] {
        guard let span = cal.dateInterval(of: .month, for: month), let count = cal.range(of: .day, in: .month, for: month)?.count else { return [] }
        let first = Day.index(span.start)
        let lead = (Day.weekday(first) - cal.firstWeekday + 7) % 7
        var cells: [Int?] = Array(repeating: nil, count: lead) + (0..<count).map { first + $0 }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }
    private var letters: [String] {
        let s = cal.veryShortWeekdaySymbols
        return (0..<7).map { s[($0 + cal.firstWeekday - 1) % 7] }
    }

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        Screen(title: nil) {
            CloseButton { dismiss() }.padding(.top, 8)
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year())).font(.display(34))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .id(month).transition(.blurReplace)
                Spacer()
                arrow("chevron.left", "Previous month", -1)
                arrow("chevron.right", "Next month", 1)
            }
            grid(color)
            comingUp(color)
        }
        .clockSafe()
        .background { Backdrop() }
    }
    private func open(_ day: Int) {
        Feel.pick(store.data)
        pick(day)
        dismiss()
    }

    private func arrow(_ icon: String, _ label: String, _ step: Int) -> some View {
        Button { turn(step) } label: { Image(systemName: icon).font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44).contentShape(Circle()) }
            .buttonStyle(Press())
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(label)
    }
    private func turn(_ step: Int) {
        guard let next = cal.date(byAdding: .month, value: step, to: month), let start = cal.dateInterval(of: .month, for: next)?.start else { return }
        forward = step > 0
        Feel.pick(store.data)
        withAnimation(.smooth(duration: 0.4)) {
            month = start
        }
    }

    private func grid(_ color: Color) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { Text(letters[$0]).font(.footnote.weight(.semibold)).foregroundStyle(Ink.soft).frame(maxWidth: .infinity) }
            }
            .accessibilityHidden(true)
            VStack(spacing: 4) {
                ForEach(weeks.indices, id: \.self) { w in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in
                            if let d = weeks[w][i] { cell(d, color) } else { Color.clear.frame(maxWidth: .infinity).frame(height: 50) }
                        }
                    }
                }
            }
            .id(month)
            .transition(AnyTransition.asymmetric(insertion: AnyTransition.offset(x: forward ? 40 : -40).combined(with: .opacity),
                                                 removal: AnyTransition.offset(x: forward ? -40 : 40).combined(with: .opacity)))
        }
        .panel()
        .gesture(DragGesture(minimumDistance: 30).onEnded { g in
            if abs(g.translation.width) > abs(g.translation.height) * 1.5 { turn(g.translation.width < 0 ? 1 : -1) }
        })
    }

    private func cell(_ d: Int, _ color: Color) -> some View {
        let events = store.events(on: d), school = School.on(d) == .school, on = d == store.today
        return Button {
            open(d)
        } label: {
            VStack(spacing: 4) {
                Text(Day.date(d).formatted(.dateTime.day())).font(.display(18, on ? .semibold : .medium))
                    .foregroundStyle(on ? Ink.dark : .white)
                HStack(spacing: 3) {
                    if school { Capsule().fill((on ? Ink.dark : .white).opacity(0.45)).frame(width: 12, height: 3) }
                    ForEach(events.prefix(3)) { _ in Circle().fill(on ? Ink.dark : color).frame(width: 6, height: 6) }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity).frame(height: 50)
            .background { if on { RoundedRectangle(cornerRadius: 16).fill(color).padding(.horizontal, 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .accessibilityLabel(Day.short(d) + (school ? ", school" : "") + (events.isEmpty ? "" : ", " + events.map(\.title).joined(separator: ", ")))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The next four events. A trip of a week, or a class every day, is listed once.
    private var next: [Event] {
        var seen: Set<String> = []
        let all = ((store.data.events ?? []) + store.phoneEvents.values.joined()).filter { $0.day > store.today }.sorted { ($0.day, $0.start ?? -1) < ($1.day, $1.start ?? -1) }
        return Array(all.filter { e in e.calendar.map { seen.insert($0 + "/" + e.title).inserted } ?? true }.prefix(4))
    }
    @ViewBuilder private func comingUp(_ color: Color) -> some View {
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "Coming up")
                ForEach(next) { e in
                    Hairline()
                    Button { open(e.day) } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(e.title).multilineTextAlignment(.leading)
                            Spacer(minLength: 10)
                            let left = e.day - store.today
                            Text(left == 1 ? "Tomorrow" : "\(left) days").fontWeight(.semibold).foregroundStyle(color)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(Press())
                }
            }
            .panel()
        }
    }
}

/// Everything on a day that isn't done goes half an hour later
struct MoveBack: View {
    @EnvironmentObject private var store: Store
    var day: Int
    var body: some View {
        if store.canMoveBack(day) {
            Button {
                withAnimation(.smooth(duration: 0.45)) { store.moveBack(day) }
                Feel.tap(store.data)
            } label: {
                Text("Move back 30 min").font(.subheadline.weight(.semibold)).padding(.horizontal, 18).frame(height: 44).contentShape(Capsule())
            }
            .buttonStyle(Press())
            .glassEffect(.regular.interactive(), in: .capsule)
            .accessibilityHint("Moves what isn't done on \(Day.name(day)) 30 minutes later. School and events stay.")
        }
    }
}

/// School hours, or why there's no school
struct SchoolLine: View {
    @EnvironmentObject private var store: Store
    var day: Int
    var centered = false
    var body: some View {
        switch School.on(day) {
        case .school: line("School", "\(Day.clock(store.schoolStarts(day))) to \(Day.clock(School.ends))")
        case .off(let why): line(why, "No school")
        case .weekend: line("Weekend", "No school")
        case .unknown: line("No school dates", "")
        }
    }
    private func line(_ a: String, _ b: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(a)
            if !centered { Spacer(minLength: 10) }
            if !(centered && b == "No school") { Text(b) }
        }
            .foregroundStyle(Ink.soft).accessibilityElement(children: .combine)
    }
}

struct EventRow: View {
    var event: Event
    var color: Color
    var edit: () -> Void
    var body: some View {
        Button(action: edit) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Circle().fill(color).frame(width: 8, height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
                Text(event.title).fontWeight(.semibold).multilineTextAlignment(.leading)
                Spacer(minLength: 10)
                Text(event.start.map(Day.clock) ?? "All day").foregroundStyle(Ink.soft)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
    }
}

struct EventEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var event: Event
    private var exists: Bool { (store.data.events ?? []).contains { $0.id == event.id } }

    var body: some View {
        if let calendar = event.calendar { imported(calendar) } else { editor }
    }

    /// Events from the iPhone's calendars are only shown
    private func imported(_ calendar: String) -> some View {
        NavigationStack {
            Form {
                Group {
                    Text(event.title).font(.title3.weight(.semibold))
                    LabeledContent("Date", value: Day.date(event.day).formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    LabeledContent("Time", value: event.start.map { at in Day.clock(at) + (event.end.map { " to " + Day.clock($0) } ?? "") } ?? "All day")
                    if let notes = event.notes { Text(notes) }
                    Text("From \(calendar). Change it in the Calendar app.").font(.footnote).foregroundStyle(Ink.soft)
                }
                .listRowBackground(Color.white.opacity(0.12))
            }
            .cardForm()
            .navigationTitle("Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Group {
                    EventFields(event: $event)
                    TextField("Notes", text: Binding(get: { event.notes ?? "" }, set: { event.notes = $0.isEmpty ? nil : $0 }), prompt: Text("Notes").foregroundStyle(Ink.soft), axis: .vertical).lineLimit(2...6)
                    if exists {
                        Button("Delete", role: .destructive) { withAnimation { store.remove(event) }; dismiss() }
                    }
                }
                .listRowBackground(Color.white.opacity(0.12))
            }
            .cardForm()
            .navigationTitle(exists ? "Edit event" : "New event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        withAnimation(.smooth(duration: 0.35)) { store.put(event) }
                        Feel.success(store.data)
                        dismiss()
                    }
                    .disabled(event.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// What, which day and when
struct EventFields: View {
    @Binding var event: Event
    var body: some View {
        TextField("What's happening?", text: $event.title, prompt: Text("What's happening?").foregroundStyle(Ink.soft))
        DatePicker("Date", selection: Binding(get: { Day.date(event.day) }, set: { event.day = Day.index($0) }), displayedComponents: .date)
        Toggle("All day", isOn: Binding(get: { event.start == nil }, set: { event.start = $0 ? nil : 17 * 60; event.end = $0 ? nil : 18 * 60 }))
        if let start = event.start {
            DatePicker("Starts", selection: Binding(get: { Day.moment(event.day, start) }, set: { now in
                let length = max(15, (event.end ?? start + 60) - start), at = Day.minute(now)
                event.start = at
                event.end = min(24 * 60 - 1, at + length)
            }), displayedComponents: .hourAndMinute)
            DatePicker("Ends", selection: Binding(get: { Day.moment(event.day, event.end ?? min(24 * 60 - 1, start + 60)) }, set: { event.end = max(start + 5, Day.minute($0)) }),
                       in: Day.moment(event.day, start)..., displayedComponents: .hourAndMinute)
        }
    }
}

// MARK: - Hour by hour

struct HoursView: View {
    @EnvironmentObject private var store: Store
    var day: Int
    var color: Color
    var editTask: (Todo) -> Void
    var editEvent: (Event) -> Void
    private let tall = 64.0, gutter = 58.0

    private struct Item: Identifiable {
        enum Look { case school, plan, task, event }
        var id: String, title: String, start: Int, end: Int, look: Look
        var note: String? = nil
        var done = false
        var column = 0, columns = 1
        var edit: (() -> Void)? = nil
        /// Short things still get room for their name
        var bottom: Int { max(end, start + 26) }
    }

    private var items: [Item] {
        var list: [Item] = []
        if School.on(day) == .school {
            let lunch = School.lunch
            list.append(Item(id: "am", title: "Morning classes", start: store.schoolStarts(day), end: lunch.start, look: .school))
            list.append(Item(id: "lunch", title: "Lunch", start: lunch.start, end: lunch.end, look: .plan))
            list.append(Item(id: "pm", title: "Afternoon classes", start: lunch.end, end: School.ends, look: .school))
        }
        if day == store.today {
            for p in store.plan {
                guard case .block(let b) = p.part, let at = p.start else { continue }
                list.append(Item(id: b.id, title: b.title, start: at, end: at + b.minutes, look: .plan, done: store.isDone(b)))
            }
        }
        for t in store.todos(on: day) {
            guard let at = t.start else { continue }
            list.append(Item(id: t.id.uuidString, title: t.title, start: at, end: at + t.minutes, look: .task, note: t.notes, done: t.doneOn != nil) { editTask(t) })
        }
        for e in store.events(on: day) {
            guard let at = e.start else { continue }
            list.append(Item(id: e.id.uuidString, title: e.title, start: at, end: e.end ?? at + 60, look: .event, note: e.notes) { editEvent(e) })
        }
        return Self.sideBySide(list)
    }
    /// Things at the same time share the width
    private static func sideBySide(_ list: [Item]) -> [Item] {
        var out = list.sorted { ($0.start, $1.end) < ($1.start, $0.end) }
        var from = 0
        while from < out.count {
            var to = from, last = 0, ends: [Int] = []
            while to < out.count, to == from || out[to].start < last {
                let free = ends.firstIndex { $0 <= out[to].start }
                if let free { ends[free] = out[to].bottom } else { ends.append(out[to].bottom) }
                out[to].column = free ?? ends.count - 1
                last = max(last, out[to].bottom)
                to += 1
            }
            for i in from..<to { out[i].columns = ends.count }
            from = to
        }
        return out
    }

    var body: some View {
        let items = items
        let first = min(7, (items.map(\.start).min() ?? 7 * 60) / 60)
        let last = min(24, max(22, ((items.map(\.bottom).max() ?? 0) + 59) / 60))
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(first..<last, id: \.self) { h in
                    // Tapping an empty hour starts an event there
                    Button { editEvent(Event(day: day, start: h * 60, end: min(24 * 60 - 1, h * 60 + 60))) } label: {
                        HStack(alignment: .top, spacing: 0) {
                            Text(Day.moment(day, h * 60).formatted(.dateTime.hour())).font(.caption.weight(.medium)).foregroundStyle(Ink.soft)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(width: gutter - 8, alignment: .leading)
                            Hairline().padding(.top, 7)
                        }
                        .frame(height: tall, alignment: .top)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel("Add an event at \(Day.clock(h * 60))")
                }
            }
            GeometryReader { g in
                let wide = max(0, g.size.width - gutter)
                // Under the blocks, so it doesn't cross out their names
                if day == store.today {
                    TimelineView(.everyMinute) { clock in
                        let now = Day.minute(clock.date)
                        if now >= first * 60, now < last * 60 {
                            HStack(spacing: 0) {
                                Circle().frame(width: 9, height: 9)
                                Capsule().frame(height: 2)
                            }
                            .foregroundStyle(.white)
                            .offset(x: gutter - 9, y: y(now, first) - 4.5)
                            .frame(width: wide + 9)
                        }
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
                ForEach(items) { i in
                    let each = wide / Double(i.columns)
                    block(i)
                        .frame(width: max(0, each - 3), height: Double(i.bottom - i.start) / 60 * tall - 3)
                        .offset(x: gutter + each * Double(i.column), y: y(i.start, first))
                        .transition(.opacity)
                }
            }
        }
        .panel()
    }
    private func y(_ minute: Int, _ first: Int) -> Double { Double(minute - first * 60) / 60 * tall + 7 }

    @ViewBuilder private func block(_ i: Item) -> some View {
        let dark = i.look == .event || i.look == .task
        let face = VStack(alignment: .leading, spacing: 1) {
            Text(i.title).font(.subheadline.weight(.semibold)).strikethrough(i.done).lineLimit(1)
            if i.end - i.start >= 45 {
                Text("\(Day.clock(i.start)) to \(Day.clock(i.end))").font(.caption).lineLimit(1).opacity(0.8)
                if let note = i.note { Text(note).font(.caption).lineLimit(2).opacity(0.8) }
            }
        }
        .minimumScaleFactor(0.8)
        .foregroundStyle(dark ? Ink.dark : .white)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(fill(i.look)))
        .clipShape(.rect(cornerRadius: 10))
        .opacity(i.done ? 0.6 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(i.title), \(Day.clock(i.start)) to \(Day.clock(i.end))")
        if let edit = i.edit { Button(action: edit) { face }.buttonStyle(Press()) } else { face }
    }
    private func fill(_ look: Item.Look) -> Color {
        switch look {
        case .school: return .white.opacity(0.16)
        case .plan: return color.opacity(0.32)
        case .task: return color.mix(with: .white, by: 0.45)
        case .event: return color
        }
    }
}

// MARK: - The green plus

/// A small plus that opens into a second dock above the tabs
struct AddDock: View {
    enum Kind: CaseIterable {
        case todo, task, event
        var name: String { switch self { case .todo: return "To-do"; case .task: return "Task"; case .event: return "Event" } }
        var icon: String { switch self { case .todo: return "checklist"; case .task: return "clock"; case .event: return "calendar" } }
    }
    @EnvironmentObject private var store: Store
    @State private var open = false
    var pick: (Kind) -> Void

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if open {
                // A tap anywhere else closes it
                Color.black.opacity(0.001).ignoresSafeArea().onTapGesture { flip() }.accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                if open {
                    ForEach(Kind.allCases, id: \.self) { k in
                        Button { flip(); pick(k) } label: {
                            VStack(spacing: 3) {
                                Image(systemName: k.icon).font(.system(size: 18, weight: .medium)).frame(height: 22)
                                Text(k.name).font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 50)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(Press())
                        .accessibilityLabel("Add \(k.name.lowercased())")
                    }
                    .transition(.blurReplace)
                }
                Button(action: flip) {
                    Image(systemName: "plus").font(.system(size: 20, weight: .bold)).foregroundStyle(Ink.dark)
                        .rotationEffect(.degrees(open ? 45 : 0))
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(energyColor(100)))
                        .contentShape(Circle())
                }
                .buttonStyle(Press())
                .accessibilityLabel(open ? "Close" : "Add")
            }
            .padding(5)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 14).padding(.bottom, 4)
        }
    }
    private func flip() {
        Feel.pick(store.data)
        withAnimation(.spring(duration: 0.42, bounce: 0.16)) { open.toggle() }
    }
}
