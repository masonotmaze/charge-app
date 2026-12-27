import SwiftUI

// MARK: - One day, zoomed in from Week, with the month below it

/// The day's name over its number. Week shows it smaller, and it grows as it flies to the top.
struct DateBlock: View {
    var day: Int
    /// Compared with its size on the day page
    static let inWeek = 0.7
    var scale = 1.0
    var body: some View {
        VStack(spacing: 0) {
            Text(Day.name(day)).font(.display(26 * scale, .medium))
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
    var ready: () -> Void
    var close: () -> Void
    @State private var home: CGRect?
    @State private var month = Date()
    @State private var forward = true
    @State private var editing: Event?
    @Namespace private var space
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
        let shift = 1 - zoom
        ScrollView {
            VStack(spacing: 20) {
                HStack {
                    CloseButton(action: close)
                    Spacer()
                    Button { editing = Event(day: picked) } label: {
                        Label("Big event", systemImage: "plus").font(.headline).padding(.horizontal, 16).frame(height: 44)
                    }
                    .buttonStyle(Press())
                    .glassEffect(.regular.interactive(), in: .capsule)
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
                    dayPanel(color)
                    HStack {
                        Text(month.formatted(.dateTime.month(.wide).year())).font(.display(28))
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .id(month).transition(.blurReplace)
                        Spacer()
                        arrow("chevron.left", "Previous month", -1)
                        arrow("chevron.right", "Next month", 1)
                    }
                    grid(color)
                    comingUp(color)
                }
                .scaleEffect(0.86 + 0.14 * zoom, anchor: .top)
                .offset(y: flight.height * 0.5 * shift)
                .opacity(zoom)
            }
            .padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 28)
        }
        .onAppear { month = Day.date(picked) }
        .sheet(item: $editing) { EventEditor(event: $0) }
    }
    /// How far the date is from its place in the week
    private var flight: CGSize {
        guard let home, let from else { return .zero }
        return CGSize(width: from.midX - home.midX, height: from.midY - home.midY)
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
            picked = cal.isDate(start, equalTo: Day.date(store.today), toGranularity: .month) ? store.today : Day.index(start)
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
        let events = store.events(on: d), school = School.on(d) == .school, on = d == picked
        return Button {
            Feel.pick(store.data)
            withAnimation(.smooth(duration: 0.3)) { picked = d }
        } label: {
            VStack(spacing: 4) {
                Text(Day.date(d).formatted(.dateTime.day())).font(.display(18, d == store.today || on ? .semibold : .medium))
                    .foregroundStyle(on ? Ink.dark : d == store.today ? color : .white)
                HStack(spacing: 3) {
                    if school { Capsule().fill((on ? Ink.dark : .white).opacity(0.45)).frame(width: 12, height: 3) }
                    ForEach(events.prefix(3)) { _ in Circle().fill(on ? Ink.dark : color).frame(width: 6, height: 6) }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity).frame(height: 50)
            .background { if on { RoundedRectangle(cornerRadius: 16).fill(color).padding(.horizontal, 2).matchedGeometryEffect(id: "day", in: space) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .accessibilityLabel(Day.short(d) + (school ? ", school" : "") + (events.isEmpty ? "" : ", " + events.map(\.title).joined(separator: ", ")))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func dayPanel(_ color: Color) -> some View {
        let events = store.events(on: picked), tasks = store.todos(on: picked)
        return VStack(alignment: .leading, spacing: 12) {
            SchoolLine(day: picked)
            ForEach(events) { e in
                Hairline()
                EventRow(event: e, color: color) { editing = e }
            }
            ForEach(tasks) { t in
                Hairline()
                HStack(alignment: .firstTextBaseline) {
                    Text(t.title).strikethrough(t.doneOn != nil)
                    Spacer(minLength: 10)
                    Minutes(value: t.minutes).foregroundStyle(Ink.soft)
                }
            }
            Hairline()
            Button("Add a big event") { editing = Event(day: picked) }.frame(minHeight: 32)
        }
        .panel()
    }

    @ViewBuilder private func comingUp(_ color: Color) -> some View {
        let next = (store.data.events ?? []).filter { $0.day > store.today }.sorted { ($0.day, $0.start ?? -1) < ($1.day, $1.start ?? -1) }.prefix(4)
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "Coming up")
                ForEach(next) { e in
                    Hairline()
                    Button {
                        forward = Day.date(e.day) > month
                        withAnimation(.smooth(duration: 0.4)) { month = cal.dateInterval(of: .month, for: Day.date(e.day))?.start ?? month; picked = e.day }
                    } label: {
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

/// School hours, or why there's no school
struct SchoolLine: View {
    var day: Int
    var centered = false
    var body: some View {
        switch School.on(day) {
        case .school: line("School", "\(Day.clock(School.starts)) to \(Day.clock(School.ends))")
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
        NavigationStack {
            Form {
                TextField("What's happening?", text: $event.title)
                DatePicker("Day", selection: Binding(get: { Day.date(event.day) }, set: { event.day = Day.index($0) }), displayedComponents: .date)
                Toggle("All day", isOn: Binding(get: { event.start == nil }, set: { event.start = $0 ? nil : 17 * 60 }))
                if let start = event.start {
                    DatePicker("Time", selection: Binding(get: { Day.moment(event.day, start) }, set: { event.start = Day.minute($0) }), displayedComponents: .hourAndMinute)
                }
                if exists {
                    Button("Delete", role: .destructive) { withAnimation { store.data.events?.removeAll { $0.id == event.id } }; dismiss() }
                }
            }
            .navigationTitle(exists ? "Edit event" : "Big event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var list = store.data.events ?? []
                        if let i = list.firstIndex(where: { $0.id == event.id }) { list[i] = event } else { list.append(event) }
                        withAnimation(.smooth(duration: 0.35)) { store.data.events = list }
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
