import SwiftUI
import WidgetKit

// The app's side of the widgets: what they get to show, and the theme in Settings.

extension Store {
    var glance: Glance {
        var items: [Glance.Item] = []
        for p in plan where !isDone(p) {
            let title: String, minutes: Int
            switch p.part { case .block(let b): (title, minutes) = (b.title, b.minutes); case .todo(let t): (title, minutes) = (t.title, t.minutes) }
            items.append(.init(title: title, when: p.start.map(Day.dial) ?? "Any time", start: p.start, end: p.end, side: "\(minutes) min"))
        }
        for t in extras where t.doneOn == nil {
            if let at = t.start { items.append(.init(title: t.title, when: Day.dial(at), start: at, end: at + t.minutes, side: "\(t.minutes) min")) }
        }
        if School.on(today) == .school {
            let at = schoolStarts(today)
            items.append(.init(title: "School", when: Day.dial(at), start: at, end: School.ends, side: "until \(Day.dial(School.ends))"))
        }
        for e in events(on: today) {
            items.append(.init(title: e.title, when: e.start.map(Day.dial) ?? "All day", start: e.start, end: e.end ?? (e.start ?? 0) + 60, side: e.end.map { "until \(Day.dial($0))" } ?? ""))
        }
        let late = 24 * 60
        items = items.enumerated().sorted { ($0.element.start ?? late, $0.offset) < ($1.element.start ?? late, $1.offset) }.map(\.element)
        let parts = blocks, tasks = extras
        return Glance(day: Day.date(today), energy: data.energy,
                      done: parts.filter(isDone).count + tasks.filter { $0.doneOn != nil }.count, total: parts.count + tasks.count,
                      length: Day.length(parts.reduce(0) { $0 + $1.minutes } + tasks.reduce(0) { $0 + $1.minutes }),
                      items: items, theme: data.widgetTheme ?? Theme.mountains.rawValue)
    }
    /// Hands the day to the widgets, only when something they show changed
    func share() {
        let now = glance
        guard now != shared else { return }
        shared = now
        now.save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Pick the picture behind the Home Screen widgets, with your own day in it
struct WidgetSection: View {
    @EnvironmentObject private var store: Store
    /// One of the app's copies has no widgets in it
    static let here = Bundle.main.builtInPlugInsURL.map { FileManager.default.fileExists(atPath: $0.appending(path: "ChargeWidgets.appex").path) } ?? false

    var body: some View {
        if Self.here {
            Section {
                ScrollView(.horizontal) {
                    HStack(spacing: 14) {
                        ForEach(Theme.allCases, id: \.self) { t in choice(t) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                }
                .scrollIndicators(.never)
                .listRowInsets(EdgeInsets())
            } header: { Text("Widget theme") } footer: {
                Text("To add a widget, hold an empty spot on your Home Screen, then tap Edit, Add Widget and Charge. For the Lock Screen, hold it, tap Customize, then the space under the clock.")
            }
        }
    }
    private func choice(_ t: Theme) -> some View {
        let on = (store.data.widgetTheme ?? Theme.mountains.rawValue) == t.rawValue
        return Button {
            store.data.widgetTheme = t.rawValue
            Feel.pick(store.data)
        } label: {
            VStack(spacing: 8) {
                SmallGlance(glance: store.glance, now: Date())
                    .padding(16).frame(width: 158, height: 158)
                    .background { ThemeArt(theme: t.rawValue) }
                    .clipShape(.rect(cornerRadius: 24))
                    .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white, lineWidth: on ? 3 : 0) }
                Text(t.name).font(.subheadline.weight(on ? .semibold : .regular)).foregroundStyle(.white)
            }
        }
        .buttonStyle(Press())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t.name)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
