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
    struct Fact: Identifiable { var id: String, name: String, value: String, note: String? = nil }
    struct DaySteps: Identifiable { var day: Int, steps: Int; var id: Int { day } }

    @Published private(set) var on = UserDefaults.standard.bool(forKey: "health.on")
    /// What went wrong, in words for the settings screen
    @Published private(set) var trouble: String?
    @Published private(set) var steps: Int?
    @Published private(set) var calories: Int?
    @Published private(set) var sleep: Int?
    @Published private(set) var workouts: [Workout] = []
    /// For the Health tab. Only things that have data are in here.
    @Published private(set) var rings: HKActivitySummary?
    @Published private(set) var week: [DaySteps] = []
    @Published private(set) var facts: [Fact] = []
    @Published private(set) var latest: [Fact] = []
    @Published private(set) var loaded = false
    /// True when Charge would like to read something iOS hasn't asked about yet
    @Published private(set) var canAskMore = false
    var isEmpty: Bool {
        steps == nil && calories == nil && sleep == nil && workouts.isEmpty && rings == nil && facts.isEmpty && latest.isEmpty
    }

    private let store = HKHealthStore()
    private let kinds: Set<HKObjectType> = Set([
        .stepCount, .distanceWalkingRunning, .flightsClimbed, .activeEnergyBurned, .basalEnergyBurned, .appleExerciseTime, .timeInDaylight,
        .heartRate, .restingHeartRate, .walkingHeartRateAverage, .heartRateVariabilitySDNN, .vo2Max, .oxygenSaturation,
    ].map { (id: HKQuantityTypeIdentifier) -> HKObjectType in HKQuantityType(id) })
        .union([HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKObjectType.activitySummaryType()])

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
            log.notice("health shows: \(self.trouble ?? "", privacy: .public)")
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
        if !now {
            steps = nil; calories = nil; sleep = nil; workouts = []
            rings = nil; week = []; facts = []; latest = []; loaded = false; canAskMore = false
        }
    }

    func refresh() async {
        guard on else { return }
        let midnight = Day.date(Day.today)
        let s = await sum(.stepCount, .count(), since: midnight).map { Int($0.rounded()) }
        let c = await sum(.activeEnergyBurned, .kilocalorie(), since: midnight).map { Int($0.rounded()) }
        let z = await asleep()
        let w = await recentWorkouts()
        let r = await todaysRings()
        let days = await lastSevenDays()
        let f = await todaysFacts(calories: c)
        let l = await latestFacts()
        let more = (try? await store.statusForAuthorizationRequest(toShare: [], read: kinds)) == .shouldRequest
        // It may have been switched off in the meantime
        guard on else { return }
        steps = s; calories = c; sleep = z; workouts = w
        rings = r; week = days; facts = f; latest = l; canAskMore = more; loaded = true
        log.notice("health read: steps \(s != nil, privacy: .public), workouts \(w.count, privacy: .public), rings \(r != nil, privacy: .public), more to ask \(more, privacy: .public)")
    }
    /// Health counts a walk once, even when a watch and the phone both saw it
    private func sum(_ kind: HKQuantityTypeIdentifier, _ unit: HKUnit, since: Date, until: Date? = nil) async -> Double? {
        let today = HKSamplePredicate.quantitySample(type: HKQuantityType(kind), predicate: HKQuery.predicateForSamples(withStart: since, end: until, options: .strictStartDate))
        let found = try? await HKStatisticsQueryDescriptor(predicate: today, options: .cumulativeSum).result(for: store)
        return found?.sumQuantity()?.doubleValue(for: unit)
    }
    private func lastSevenDays() async -> [DaySteps] {
        var out: [DaySteps] = []
        for day in Day.today - 6...Day.today {
            let steps = await sum(.stepCount, .count(), since: Day.date(day), until: Day.date(day + 1)) ?? 0
            out.append(DaySteps(day: day, steps: Int(steps.rounded())))
        }
        return out
    }
    private func todaysRings() async -> HKActivitySummary? {
        var today = Calendar.current.dateComponents([.era, .year, .month, .day], from: Date())
        today.calendar = Calendar.current
        let query = HKActivitySummaryQueryDescriptor(predicate: HKQuery.predicateForActivitySummary(with: today))
        return (try? await query.result(for: store))?.first
    }
    private func todaysFacts(calories: Int?) async -> [Fact] {
        let whole = { (n: Double) -> String in Int(n.rounded()).formatted() }
        // Kilometers or miles, whichever the Health app is set to
        let walked = HKQuantityType(.distanceWalkingRunning)
        let units = try? await store.preferredUnits(for: [walked])
        let far = units?[walked] ?? HKUnit.mile()
        let all: [(String, HKQuantityTypeIdentifier, HKUnit, (Double) -> String)] = [
            ("Walking and running", .distanceWalkingRunning, far, { $0.formatted(.number.precision(.fractionLength(1))) + " " + far.unitString }),
            ("Resting calories", .basalEnergyBurned, .kilocalorie(), whole),
            ("Exercise", .appleExerciseTime, .minute(), { whole($0) + " min" }),
            ("Flights climbed", .flightsClimbed, .count(), whole),
            ("Time in daylight", .timeInDaylight, .minute(), { whole($0) + " min" }),
        ]
        var out: [Fact] = []
        if let calories, calories > 0 { out.append(Fact(id: "active", name: "Active calories", value: calories.formatted())) }
        for (name, kind, unit, show) in all {
            if let n = await sum(kind, unit, since: Day.date(Day.today)), n > 0 { out.append(Fact(id: name, name: name, value: show(n))) }
        }
        return out
    }
    /// The newest reading of each, if there is one from the last 30 days
    private func latestFacts() async -> [Fact] {
        let beats = HKUnit.count().unitDivided(by: .minute())
        let oxygen = HKUnit(from: "ml/kg*min")
        let bpm = { (n: Double) -> String in "\(Int(n.rounded())) bpm" }
        let all: [(String, HKQuantityTypeIdentifier, HKUnit, (Double) -> String)] = [
            ("Heart rate", .heartRate, beats, bpm),
            ("Resting heart rate", .restingHeartRate, beats, bpm),
            ("Walking heart rate", .walkingHeartRateAverage, beats, bpm),
            ("Heart rate variability", .heartRateVariabilitySDNN, .secondUnit(with: .milli), { "\(Int($0.rounded())) ms" }),
            ("Cardio fitness (VO₂ max)", .vo2Max, oxygen, { $0.formatted(.number.precision(.fractionLength(1))) }),
            ("Blood oxygen", .oxygenSaturation, .percent(), { "\(Int(($0 * 100).rounded()))%" }),
        ]
        let recent = HKQuery.predicateForSamples(withStart: Day.date(Day.today - 30), end: nil, options: .strictStartDate)
        var out: [Fact] = []
        for (name, kind, unit, show) in all {
            let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(kind), predicate: recent)],
                                                sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
            guard let s = (try? await query.result(for: store))?.first else { continue }
            let day = Day.index(s.endDate)
            let when = day == Day.today ? s.endDate.formatted(date: .omitted, time: .shortened) : day == Day.today - 1 ? "Yesterday" : Day.short(day)
            out.append(Fact(id: name, name: name, value: show(s.quantity.doubleValue(for: unit)), note: when))
        }
        return out
    }
    /// Made-up numbers for the screenshots, never saved
    func showSample() {
        let r = HKActivitySummary()
        r.activeEnergyBurned = HKQuantity(unit: .kilocalorie(), doubleValue: 340)
        r.activeEnergyBurnedGoal = HKQuantity(unit: .kilocalorie(), doubleValue: 500)
        r.appleExerciseTime = HKQuantity(unit: .minute(), doubleValue: 22)
        r.exerciseTimeGoal = HKQuantity(unit: .minute(), doubleValue: 30)
        r.appleStandHours = HKQuantity(unit: .count(), doubleValue: 8)
        r.standHoursGoal = HKQuantity(unit: .count(), doubleValue: 12)
        on = true
        steps = 6_420; calories = 340; rings = r
        week = [7_200, 4_900, 9_800, 6_100, 11_300, 8_050, 6_420].enumerated().map { DaySteps(day: Day.today - 6 + $0.offset, steps: $0.element) }
        facts = [Fact(id: "a", name: "Active calories", value: "340"), Fact(id: "d", name: "Walking and running", value: "4.6 km"), Fact(id: "e", name: "Exercise", value: "22 min")]
        latest = [Fact(id: "h", name: "Heart rate", value: "72 bpm", note: "3:40 PM"), Fact(id: "r", name: "Resting heart rate", value: "58 bpm", note: "Yesterday")]
        workouts = [Workout(id: UUID(), name: "Basketball", day: Day.today - 1, minutes: 45)]
        loaded = true
        log.notice("health sample: shown")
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
            if health.on { HealthRows() }
            DisclosureGroup("Add Google Health") {
                Text("In the Google Health app, open Connections, then Apps and services, and add Apple Health. Charge then reads that data from Apple Health.")
                    .font(.footnote).foregroundStyle(Ink.soft)
            }
        } header: { Text("Apple and Google Health") } footer: {
            Text(health.trouble ?? "Reads your rings, activity, heart, sleep and workouts for the Health tab. Charge doesn't change them.")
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
