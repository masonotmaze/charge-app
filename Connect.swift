import SwiftUI
import EventKit
import HealthKit
import os

private let log = Logger(subsystem: "com.masonotmaze.charge", category: "connect")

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

// MARK: - Apple Health (Google Health can write into it)

@MainActor
final class Health: ObservableObject {
    struct Workout: Identifiable { var id: UUID, name: String, day: Int, minutes: Int }

    @Published private(set) var on = UserDefaults.standard.bool(forKey: "health.on")
    /// What went wrong, in words for the settings screen
    @Published private(set) var trouble: String?
    @Published private(set) var steps: Int?
    @Published private(set) var calories: Int?
    @Published private(set) var sleep: Int?
    @Published private(set) var workouts: [Workout] = []
    var isEmpty: Bool { steps == nil && calories == nil && sleep == nil && workouts.isEmpty }

    private let store = HKHealthStore()
    private let kinds: Set<HKObjectType> = [HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned), HKCategoryType(.sleepAnalysis), HKObjectType.workoutType()]

    func turnOn() async {
        trouble = nil
        guard HKHealthStore.isHealthDataAvailable() else {
            trouble = "This device has no Apple Health."
            return keep(false)
        }
        do {
            log.notice("health access: asking")
            // Only reads. Charge never changes anything in Health.
            try await store.requestAuthorization(toShare: [], read: kinds)
            log.notice("health access: asked")
            keep(true)
            await refresh()
        } catch {
            // This is where an app signed without HealthKit ends up. Everything else keeps working.
            log.notice("health access: \(error.localizedDescription, privacy: .public)")
            trouble = error.localizedDescription.contains("entitlement")
                ? "Charge was signed without Apple Health, so iOS won't let it ask. Sign it with a profile that includes HealthKit."
                : "Apple Health didn't open: \(error.localizedDescription)"
            keep(false)
        }
    }
    func turnOff() {
        trouble = nil
        keep(false)
    }
    private func keep(_ now: Bool) {
        on = now
        UserDefaults.standard.set(now, forKey: "health.on")
        if !now { steps = nil; calories = nil; sleep = nil; workouts = [] }
    }

    func refresh() async {
        guard on else { return }
        let midnight = Day.date(Day.today)
        let s = await sum(.stepCount, .count(), since: midnight)
        let c = await sum(.activeEnergyBurned, .kilocalorie(), since: midnight)
        let z = await asleep()
        let w = await recentWorkouts()
        // It may have been switched off in the meantime
        guard on else { return }
        steps = s; calories = c; sleep = z; workouts = w
        log.notice("health read: steps \(s != nil, privacy: .public), workouts \(w.count, privacy: .public)")
    }
    /// Health counts a walk once, even when a watch and the phone both saw it
    private func sum(_ kind: HKQuantityTypeIdentifier, _ unit: HKUnit, since: Date) async -> Int? {
        let today = HKSamplePredicate.quantitySample(type: HKQuantityType(kind), predicate: HKQuery.predicateForSamples(withStart: since, end: nil, options: .strictStartDate))
        let found = try? await HKStatisticsQueryDescriptor(predicate: today, options: .cumulativeSum).result(for: store)
        return (found?.sumQuantity()?.doubleValue(for: unit)).map { Int($0.rounded()) }
    }
    /// Minutes asleep since 6 pm yesterday
    private func asleep() async -> Int? {
        let since = Day.moment(Day.today - 1, 18 * 60)
        let when = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: since, end: nil),
            HKCategoryValueSleepAnalysis.predicateForSamples(equalTo: HKCategoryValueSleepAnalysis.allAsleepValues),
        ])
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: when)], sortDescriptors: [SortDescriptor(\.startDate)])
        guard let found = try? await query.result(for: store), !found.isEmpty else { return nil }
        // Two devices can record the same night, so time that overlaps counts once
        var total = 0.0, reached = Date.distantPast
        for s in found where s.endDate > reached {
            total += s.endDate.timeIntervalSince(max(s.startDate, reached))
            reached = s.endDate
        }
        return Int(total / 60)
    }
    private func recentWorkouts() async -> [Workout] {
        let week = HKQuery.predicateForSamples(withStart: Day.date(Day.today - 6), end: nil, options: .strictStartDate)
        let query = HKSampleQueryDescriptor(predicates: [.workout(week)], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 10)
        let found = (try? await query.result(for: store)) ?? []
        return found.map { Workout(id: $0.uuid, name: Self.name($0.workoutActivityType), day: Day.index($0.startDate), minutes: Int(($0.duration / 60).rounded())) }
    }
    private static func name(_ kind: HKWorkoutActivityType) -> String {
        switch kind {
        case .running: return "Run"
        case .walking: return "Walk"
        case .basketball: return "Basketball"
        case .cycling: return "Bike ride"
        case .swimming: return "Swim"
        case .hiking: return "Hike"
        case .soccer: return "Soccer"
        case .yoga: return "Yoga"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Strength"
        case .highIntensityIntervalTraining: return "Intervals"
        default: return "Workout"
        }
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
                                  : "Shows your events in Today and Week. Charge doesn't change them.")
        }
        Section {
            Toggle("Apple Health", isOn: Binding(get: { health.on }, set: { now in
                if now { Task { await health.turnOn() } } else { health.turnOff() }
            }))
            .task {
                // For the simulator check
                guard UserDefaults.standard.bool(forKey: "demo"), UserDefaults.standard.bool(forKey: "connect") else { return }
                await calendar.turnOn()
                await health.turnOn()
            }
            if health.on { HealthRows() }
            DisclosureGroup("Add Google Health") {
                Text("In the Google Health app, open Connections, then Apps and services, and add Apple Health. Charge then reads that data from Apple Health.")
                    .font(.footnote).foregroundStyle(Ink.soft)
            }
        } header: { Text("Apple and Google Health") } footer: {
            Text(health.trouble ?? "Reads your steps, active calories, sleep and workouts. Charge doesn't change them.")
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
        if let n = health.steps { LabeledContent("Steps today", value: n.formatted()) }
        if let n = health.calories { LabeledContent("Active calories today", value: n.formatted()) }
        if let n = health.sleep { LabeledContent("Sleep last night", value: "\(n / 60) h \(n % 60) min") }
        ForEach(health.workouts.prefix(3)) { w in LabeledContent("\(w.name), \(Day.name(w.day).lowercasedIfRelative)", value: "\(w.minutes) min") }
    }
}

/// The same numbers as a panel, for Progress. Takes no room while Health is off.
struct HealthPanel: View {
    @EnvironmentObject private var health: Health
    var body: some View {
        if health.on {
            VStack(alignment: .leading, spacing: 12) {
                Heading(text: "From Health")
                HealthRows()
            }
            .panel()
        }
    }
}
