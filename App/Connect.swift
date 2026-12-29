import SwiftUI
import EventKit
import HealthKit
import os

private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "charge", category: "connect")

// MARK: - Calendars on this iPhone (iCloud, Google and any other account added to it)

@MainActor
final class PhoneCalendar: ObservableObject {
    struct Source: Identifiable { var id: String, name: String, account: String, color: Color }

    @Published private(set) var on = UserDefaults.standard.bool(forKey: "calendar.on")
    @Published private(set) var refused = false
    @Published private(set) var calendars: [Source] = []
    /// Calendars switched off by hand
    @Published private(set) var hidden = Set(UserDefaults.standard.stringArray(forKey: "calendar.hidden") ?? [])
    /// Shown next to Charge's own events, and never saved with them
    @Published private(set) var events: [Int: [Event]] = [:]

    private let store = EKEventStore()
    private var ids: [String: UUID] = [:]
    private var watching: AnyObject?

    func turnOn() async {
        // iOS shows its question only the first time. After that this answers right away.
        let ok = (try? await store.requestFullAccessToEvents()) ?? false
        log.notice("calendar access: \(ok, privacy: .public)")
        refused = !ok
        keep(ok)
        refresh()
    }
    func turnOff() {
        refused = false
        keep(false)
        refresh()
    }
    private func keep(_ now: Bool) {
        on = now
        UserDefaults.standard.set(now, forKey: "calendar.on")
    }
    func show(_ id: String, _ visible: Bool) {
        if visible { hidden.remove(id) } else { hidden.insert(id) }
        UserDefaults.standard.set(Array(hidden), forKey: "calendar.hidden")
        refresh()
    }

    /// Saves an event you told it to, and returns its id there. Nil when Charge isn't allowed or there's no calendar to write in.
    func add(_ e: Event, remind: Bool) async -> String? {
        if !on { await turnOn() }
        guard on else { return nil }
        let open = store.calendars(for: .event).filter { $0.allowsContentModifications && !hidden.contains($0.calendarIdentifier) }
        let usual = store.defaultCalendarForNewEvents?.calendarIdentifier
        guard let into = open.first(where: { $0.calendarIdentifier == usual }) ?? open.first else { return nil }
        let new = EKEvent(eventStore: store)
        new.calendar = into
        new.title = e.title
        new.notes = e.notes
        new.isAllDay = e.start == nil
        new.startDate = Day.moment(e.day, e.start ?? 0)
        new.endDate = e.start.map { Day.moment(e.day, e.end ?? min(24 * 60 - 1, $0 + 60)) } ?? new.startDate
        if remind, e.start != nil { new.addAlarm(EKAlarm(relativeOffset: -600)) }
        do { try store.save(new, span: .thisEvent, commit: true) } catch {
            log.error("saving an event: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        refresh()
        return new.eventIdentifier
    }
    /// Takes back one it just added
    func undo(_ id: String) {
        if let e = store.event(withIdentifier: id) { try? store.remove(e, span: .thisEvent, commit: true) }
        refresh()
    }

    func refresh() {
        guard on, EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            // Permission can be taken away in the iPhone's Settings at any time
            if on { refused = true; keep(false) }
            calendars = []
            events = [:]
            return
        }
        if watching == nil {
            watching = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        let all = store.calendars(for: .event)
        calendars = all.map { Source(id: $0.calendarIdentifier, name: $0.title, account: $0.source?.title ?? "", color: Color(cgColor: $0.cgColor)) }
            .sorted { ($0.account, $0.name) < ($1.account, $1.name) }
        let shown = all.filter { !hidden.contains($0.calendarIdentifier) }
        var found: [Int: [Event]] = [:]
        // An empty list would mean every calendar to EventKit
        if !shown.isEmpty {
            let today = Day.today, first = today - 31, last = today + 365
            let search = store.predicateForEvents(withStart: Day.date(first), end: Day.date(last + 1), calendars: shown)
            for e in store.events(matching: search) where e.status != .canceled {
                guard let from = e.startDate, let to = e.endDate else { continue }
                let start = Day.index(from)
                // Something that ends at midnight doesn't touch the next day
                let end = max(start, Day.index(to > from ? to.addingTimeInterval(-1) : to))
                guard end >= first, start <= last else { continue }
                for day in max(start, first)...min(end, last) {
                    let key = "\(e.calendarItemIdentifier) \(from.timeIntervalSinceReferenceDate) \(day)"
                    let id = ids[key] ?? UUID()
                    ids[key] = id
                    var one = Event(id: id, title: e.title ?? "Event", day: day, notes: e.notes, calendar: e.calendar?.title ?? "Calendar")
                    // A day in the middle of a longer event counts as all day
                    if !e.isAllDay, day == start || day == end {
                        one.start = day == start ? Day.minute(from) : 0
                        one.end = day == end && Day.index(to) == day ? Day.minute(to) : 24 * 60 - 1
                    }
                    found[day, default: []].append(one)
                }
            }
        }
        log.notice("calendars: \(all.count, privacy: .public), days with events: \(found.count, privacy: .public)")
        events = found
    }
}

// MARK: - In Settings

struct ConnectSections: View {
    @EnvironmentObject private var calendar: PhoneCalendar
    @EnvironmentObject private var health: Health
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Toggle("Calendars", isOn: Binding(get: { calendar.on }, set: { now in
                if now { Task { await calendar.turnOn() } } else { calendar.turnOff() }
            }))
            ForEach(calendar.calendars) { c in
                Toggle(isOn: Binding(get: { !calendar.hidden.contains(c.id) }, set: { calendar.show(c.id, $0) })) {
                    HStack(spacing: 10) {
                        Circle().fill(c.color).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name)
                            if !c.account.isEmpty { Text(c.account).font(.footnote).foregroundStyle(Ink.soft) }
                        }
                    }
                }
            }
            if calendar.refused { settingsButton }
            DisclosureGroup("Add Google Calendar") {
                Text("Add your Google account to the iPhone's own Calendar settings and leave Calendars on for it. Its events then show up here, with no second sign-in.")
                    .font(.footnote).foregroundStyle(Ink.soft)
            }
        } header: { Text("Apple and Google Calendar") } footer: {
            Text(calendar.refused ? "Calendar access is off for Charge. Allow full access in the iPhone's Settings app."
                                  : "Shows your events in Today and Week. Charge only adds the ones you tell it to, and never changes the others.")
        }
        Section {
            Toggle("Apple Health", isOn: Binding(get: { health.on }, set: { now in
                if now { Task { await health.turnOn() } } else { health.turnOff() }
            }))
            if health.on { HealthRows() }
            DisclosureGroup("Add Google Health") {
                Text("In the Google Health app, open Connections, then Apps and services, and add Apple Health. Charge then reads that data from Apple Health.")
                    .font(.footnote).foregroundStyle(Ink.soft)
            }
        } header: { Text("Apple and Google Health") } footer: {
            Text(health.trouble ?? "Reads what your iPhone and Apple Watch record, for the Health tab. Charge doesn't change them.")
        }
    }
    private var settingsButton: some View {
        Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
    }
}

/// Today's numbers from Health
struct HealthRows: View {
    @EnvironmentObject private var health: Health
    var body: some View {
        if health.isEmpty {
            // iOS doesn't tell an app whether reading was allowed, so this covers both
            Text("Nothing to show yet. If you didn't allow Charge, change that in the Health app.").font(.footnote).foregroundStyle(Ink.soft)
        }
        ForEach(health.readings.filter { $0.metric.kind == .stepCount || $0.metric.kind == .activeEnergyBurned }) { r in
            LabeledContent(r.metric.name + ", " + (r.note?.lowercasedIfRelative ?? "today"), value: r.metric.text(r.value))
        }
        if let n = health.sleep { LabeledContent("Sleep last night", value: "\(n / 60) h \(n % 60) min") }
        ForEach(health.workouts.prefix(3)) { w in LabeledContent("\(w.name), \(Day.name(w.day).lowercasedIfRelative)", value: "\(w.minutes) min") }
    }
}
