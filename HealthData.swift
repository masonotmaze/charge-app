import SwiftUI
import HealthKit
import os

private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "charge", category: "connect")

// MARK: - What Charge reads

/// One kind of number from Health. Add a line to `all` and it is asked for, read and shown.
struct Metric: Identifiable {
    enum Group: String, CaseIterable { case move = "Moving", heart = "Heart", body = "Breathing and fitness", steps = "Walking and running", hearing = "Hearing" }
    var name: String
    var group: Group
    var kind: HKQuantityTypeIdentifier
    var unit: HKUnit
    /// Goes after the number
    var label = ""
    var digits = 0
    /// Uses the unit picked in the Health app, such as kilometers or miles
    var ownUnit = false
    /// Around what it usually is, for the made-up screenshots
    var usual: Double
    var id: String { kind.rawValue }
    var type: HKQuantityType { HKQuantityType(kind) }
    /// Steps add up over a day. A heart rate doesn't.
    var addsUp: Bool { type.aggregationStyle == .cumulative }

    func text(_ n: Double) -> String {
        let shown = unit == .percent() ? n * 100 : n
        return shown.formatted(.number.precision(.fractionLength(digits))) + (label.isEmpty ? "" : label == "%" ? "%" : " " + label)
    }

    private static let beats = HKUnit.count().unitDivided(by: .minute())
    private static let pace = HKUnit.meterUnit(with: .kilo).unitDivided(by: .hour())
    private static let sound = HKUnit.decibelAWeightedSoundPressureLevel()
    static let all: [Metric] = [
        Metric(name: "Steps", group: .move, kind: .stepCount, unit: .count(), usual: 7_000),
        Metric(name: "Distance", group: .move, kind: .distanceWalkingRunning, unit: .meterUnit(with: .kilo), label: "km", digits: 1, ownUnit: true, usual: 5),
        Metric(name: "Active calories", group: .move, kind: .activeEnergyBurned, unit: .kilocalorie(), usual: 420),
        Metric(name: "Resting calories", group: .move, kind: .basalEnergyBurned, unit: .kilocalorie(), usual: 1_600),
        Metric(name: "Exercise", group: .move, kind: .appleExerciseTime, unit: .minute(), label: "min", usual: 32),
        Metric(name: "Time standing", group: .move, kind: .appleStandTime, unit: .minute(), label: "min", usual: 110),
        Metric(name: "Flights climbed", group: .move, kind: .flightsClimbed, unit: .count(), usual: 8),
        Metric(name: "Time in daylight", group: .move, kind: .timeInDaylight, unit: .minute(), label: "min", usual: 55),
        Metric(name: "Cycling", group: .move, kind: .distanceCycling, unit: .meterUnit(with: .kilo), label: "km", digits: 1, ownUnit: true, usual: 6),
        Metric(name: "Swimming", group: .move, kind: .distanceSwimming, unit: .meter(), label: "m", ownUnit: true, usual: 400),

        Metric(name: "Heart rate", group: .heart, kind: .heartRate, unit: beats, label: "bpm", usual: 78),
        Metric(name: "Resting heart rate", group: .heart, kind: .restingHeartRate, unit: beats, label: "bpm", usual: 58),
        Metric(name: "Walking heart rate", group: .heart, kind: .walkingHeartRateAverage, unit: beats, label: "bpm", usual: 98),
        Metric(name: "Heart rate variability", group: .heart, kind: .heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), label: "ms", usual: 62),
        Metric(name: "Recovery after exercise", group: .heart, kind: .heartRateRecoveryOneMinute, unit: beats, label: "bpm", usual: 34),

        Metric(name: "Cardio fitness (VO₂ max)", group: .body, kind: .vo2Max, unit: HKUnit(from: "ml/kg*min"), digits: 1, usual: 46),
        Metric(name: "Blood oxygen", group: .body, kind: .oxygenSaturation, unit: .percent(), label: "%", usual: 0.97),
        Metric(name: "Breathing rate", group: .body, kind: .respiratoryRate, unit: beats, label: "per min", digits: 1, usual: 15),
        Metric(name: "Wrist temperature", group: .body, kind: .appleSleepingWristTemperature, unit: .degreeCelsius(), label: "°C", digits: 1, ownUnit: true, usual: 35.6),

        Metric(name: "Walking speed", group: .steps, kind: .walkingSpeed, unit: pace, label: "km/h", digits: 1, ownUnit: true, usual: 5),
        Metric(name: "Step length", group: .steps, kind: .walkingStepLength, unit: .meterUnit(with: .centi), label: "cm", ownUnit: true, usual: 72),
        Metric(name: "Walking steadiness", group: .steps, kind: .appleWalkingSteadiness, unit: .percent(), label: "%", usual: 0.92),
        Metric(name: "Running speed", group: .steps, kind: .runningSpeed, unit: pace, label: "km/h", digits: 1, ownUnit: true, usual: 9.5),
        Metric(name: "Running power", group: .steps, kind: .runningPower, unit: .watt(), label: "W", usual: 230),
        Metric(name: "Running stride", group: .steps, kind: .runningStrideLength, unit: .meter(), label: "m", digits: 2, ownUnit: true, usual: 1.05),
        Metric(name: "Ground contact", group: .steps, kind: .runningGroundContactTime, unit: .secondUnit(with: .milli), label: "ms", usual: 260),
        Metric(name: "Bounce while running", group: .steps, kind: .runningVerticalOscillation, unit: .meterUnit(with: .centi), label: "cm", digits: 1, ownUnit: true, usual: 8.4),

        Metric(name: "Noise around you", group: .hearing, kind: .environmentalAudioExposure, unit: sound, label: "dB", usual: 62),
        Metric(name: "Headphones", group: .hearing, kind: .headphoneAudioExposure, unit: sound, label: "dB", usual: 68),
    ]
}

/// A metric with its newest value and the last 30 days
struct Reading: Identifiable {
    struct DayValue: Identifiable { var day: Int, value: Double, low: Double, high: Double; var id: Int { day } }
    var metric: Metric
    var value: Double
    /// When it is from, unless that's simply today
    var note: String?
    var days: [DayValue]
    var id: String { metric.id }
}

// MARK: - Apple Health (Google Health can write into it)

@MainActor
final class Health: ObservableObject {
    struct Workout: Identifiable { var id: UUID, name: String, day: Int, minutes: Int; var details: [String] = [] }

    @Published private(set) var on = UserDefaults.standard.bool(forKey: "health.on")
    /// What went wrong, in words for the settings screen
    @Published private(set) var trouble: String?
    /// Only things that have data end up in these
    @Published private(set) var readings: [Reading] = []
    @Published private(set) var rings: [HKActivitySummary] = []
    @Published private(set) var sleep: Int?
    @Published private(set) var workouts: [Workout] = []
    @Published private(set) var loaded = false
    /// True when Charge would like to read something iOS hasn't asked about yet
    @Published private(set) var canAskMore = false
    var isEmpty: Bool { readings.isEmpty && rings.isEmpty && sleep == nil && workouts.isEmpty }

    private let store = HKHealthStore()
    private var last = Date.distantPast
    /// How far back the trends go. Fits in the 30 days iOS offers to share.
    private static let span = 30
    private let kinds: Set<HKObjectType> = Set(Metric.all.map { $0.type as HKObjectType })
        .union([HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKObjectType.activitySummaryType()])

    func reading(_ kind: HKQuantityTypeIdentifier) -> Reading? { readings.first { $0.metric.kind == kind } }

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
            last = .distantPast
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
        if !now { readings = []; rings = []; sleep = nil; workouts = []; loaded = false; canAskMore = false }
    }

    func refresh() async {
        // Opening the app and then the tab shouldn't read everything twice
        guard on, Date().timeIntervalSince(last) > 20 else { return }
        last = Date()
        canAskMore = (try? await store.statusForAuthorizationRequest(toShare: [], read: kinds)) == .shouldRequest
        let r = await lastRings(), z = await asleep(), w = await recentWorkouts()
        // It may have been switched off in the meantime
        guard on else { return }
        rings = r; sleep = z; workouts = w
        let all = await metricsInOwnUnits()
        // A card at a time, so the first numbers don't wait for the last ones
        for g in Metric.Group.allCases {
            let fresh = await read(all.filter { $0.group == g })
            guard on else { return }
            readings = readings.filter { $0.metric.group != g } + fresh
        }
        loaded = true
        log.notice("health read: \(self.readings.count, privacy: .public) kinds, workouts \(w.count, privacy: .public), rings \(r.count, privacy: .public)")
    }

    /// Kilometers or miles, whichever the Health app is set to
    private func metricsInOwnUnits() async -> [Metric] {
        let types = Set(Metric.all.filter(\.ownUnit).map(\.type))
        let units = (try? await store.preferredUnits(for: types)) ?? [:]
        return Metric.all.map { m in
            guard m.ownUnit, let unit = units[m.type], unit != m.unit else { return m }
            var own = m
            own.unit = unit
            own.label = unit.unitString.replacingOccurrences(of: "/hr", with: "/h").replacingOccurrences(of: "deg", with: "°")
            // A stride of 1.05 m reads better than 1 m, but 105 cm doesn't need decimals
            if m.kind == .runningStrideLength, unit == .meterUnit(with: .centi) || unit == .inch() { own.digits = 0 }
            return own
        }
    }

    private func read(_ metrics: [Metric]) async -> [Reading] {
        await withTaskGroup(of: (Int, Reading?).self) { group in
            for (i, m) in metrics.enumerated() { group.addTask { (i, await self.read(m)) } }
            var found: [Int: Reading] = [:]
            for await (i, one) in group { found[i] = one }
            return found.sorted { $0.key < $1.key }.map(\.value)
        }
    }
    private func read(_ m: Metric) async -> Reading? {
        // Asking HealthKit for a unit that doesn't fit would crash
        guard m.type.is(compatibleWith: m.unit) else { log.notice("health unit: \(m.id, privacy: .public)"); return nil }
        guard let s = await newest(m) else { return nil }
        let days = await daily(m)
        if m.addsUp {
            guard let newest = days.last else { return nil }
            return Reading(metric: m, value: newest.value, note: newest.day == Day.today ? nil : Self.when(newest.day), days: days)
        }
        let day = Day.index(s.endDate)
        return Reading(metric: m, value: s.quantity.doubleValue(for: m.unit),
                       note: day == Day.today ? s.endDate.formatted(date: .omitted, time: .shortened) : Self.when(day), days: days)
    }
    private static func when(_ day: Int) -> String { day == Day.today - 1 ? "Yesterday" : Day.short(day) }
    private var recent: NSPredicate {
        HKQuery.predicateForSamples(withStart: Day.date(Day.today - Self.span + 1), end: nil, options: .strictStartDate)
    }
    /// One value for each day that has any. Health counts a walk once, even when a watch and the phone both saw it.
    private func daily(_ m: Metric) async -> [Reading.DayValue] {
        let options: HKStatisticsOptions = m.addsUp ? .cumulativeSum : [.discreteAverage, .discreteMin, .discreteMax]
        let query = HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: m.type, predicate: recent), options: options,
                                                          anchorDate: Day.date(Day.today), intervalComponents: DateComponents(day: 1))
        var out: [Int: Reading.DayValue] = [:]
        for s in (try? await query.result(for: store))?.statistics() ?? [] {
            let day = Day.index(s.startDate)
            out[day] = value(s, m, day)
        }
        // iOS 27 sometimes leaves days out of the query above, so recent gaps are asked for one by one
        for day in Day.today - 13...Day.today where out[day] == nil {
            let one = HKQuery.predicateForSamples(withStart: Day.date(day), end: Day.date(day + 1), options: .strictStartDate)
            let single = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: m.type, predicate: one), options: options)
            if let s = try? await single.result(for: store) { out[day] = value(s, m, day) }
        }
        return out.values.sorted { $0.day < $1.day }
    }
    private func value(_ s: HKStatistics, _ m: Metric, _ day: Int) -> Reading.DayValue? {
        if m.addsUp {
            guard let n = s.sumQuantity()?.doubleValue(for: m.unit), n > 0 else { return nil }
            return Reading.DayValue(day: day, value: n, low: 0, high: n)
        }
        guard let n = s.averageQuantity()?.doubleValue(for: m.unit) else { return nil }
        return Reading.DayValue(day: day, value: n, low: s.minimumQuantity()?.doubleValue(for: m.unit) ?? n, high: s.maximumQuantity()?.doubleValue(for: m.unit) ?? n)
    }
    private func newest(_ m: Metric) async -> HKQuantitySample? {
        let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: m.type, predicate: recent)],
                                            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        return (try? await query.result(for: store))?.first
    }

    /// The rings of the last seven days, today last
    private func lastRings() async -> [HKActivitySummary] {
        func parts(_ day: Int) -> DateComponents {
            var c = Calendar.current.dateComponents([.era, .year, .month, .day], from: Day.date(day))
            c.calendar = Calendar.current
            return c
        }
        let week = HKQuery.predicate(forActivitySummariesBetweenStart: parts(Day.today - 6), end: parts(Day.today))
        let found = (try? await HKActivitySummaryQueryDescriptor(predicate: week).result(for: store)) ?? []
        return found.sorted { Self.day($0) < Self.day($1) }
    }
    static func day(_ rings: HKActivitySummary) -> Int {
        Calendar.current.date(from: rings.dateComponents(for: Calendar.current)).map(Day.index) ?? Day.today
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
        let query = HKSampleQueryDescriptor(predicates: [.workout(recent)], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 20)
        let found = (try? await query.result(for: store)) ?? []
        let far = HKQuantityType(.distanceWalkingRunning)
        let own = (try? await store.preferredUnits(for: [far]))?[far] ?? .meterUnit(with: .kilo)
        return found.map { w in
            var details: [String] = []
            for kind in [HKQuantityTypeIdentifier.distanceWalkingRunning, .distanceCycling, .distanceSwimming] {
                if let n = w.statistics(for: HKQuantityType(kind))?.sumQuantity()?.doubleValue(for: own), n >= 0.05 {
                    details.append(n.formatted(.number.precision(.fractionLength(1))) + " " + own.unitString)
                }
            }
            if let n = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()), n >= 1 { details.append("\(Int(n.rounded())) cal") }
            if let n = w.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute())) { details.append("\(Int(n.rounded())) bpm") }
            return Workout(id: w.uuid, name: Self.name(w.workoutActivityType), day: Day.index(w.startDate), minutes: Int((w.duration / 60).rounded()), details: details)
        }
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
        case .hockey: return "Hockey"
        case .volleyball: return "Volleyball"
        case .badminton: return "Badminton"
        case .tennis: return "Tennis"
        case .skatingSports: return "Skating"
        case .downhillSkiing: return "Skiing"
        case .snowboarding: return "Snowboarding"
        case .yoga: return "Yoga"
        case .pilates: return "Pilates"
        case .cardioDance, .socialDance: return "Dance"
        case .elliptical: return "Elliptical"
        case .rowing: return "Rowing"
        case .stairClimbing: return "Stairs"
        case .jumpRope: return "Jump rope"
        case .coreTraining: return "Core"
        case .cooldown: return "Cooldown"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Strength"
        case .highIntensityIntervalTraining: return "Intervals"
        default: return "Workout"
        }
    }

    // MARK: Made-up numbers for the screenshots, never saved

    func showSample() {
        on = true
        rings = (0..<7).map { i in
            let r = HKActivitySummary()
            r.activeEnergyBurned = HKQuantity(unit: .kilocalorie(), doubleValue: 340 + Double(i * 97 % 260))
            r.activeEnergyBurnedGoal = HKQuantity(unit: .kilocalorie(), doubleValue: 500)
            r.appleExerciseTime = HKQuantity(unit: .minute(), doubleValue: 12 + Double(i * 11 % 25))
            r.exerciseTimeGoal = HKQuantity(unit: .minute(), doubleValue: 30)
            r.appleStandHours = HKQuantity(unit: .count(), doubleValue: 7 + Double(i * 3 % 6))
            r.standHoursGoal = HKQuantity(unit: .count(), doubleValue: 12)
            return r
        }
        readings = Metric.all.map { m in
            let days = (0..<Self.span).map { i -> Reading.DayValue in
                let n = m.usual * (1 + 0.12 * sin(Double(i) * 1.7) + 0.05 * cos(Double(i) * 0.6)) * (m.unit == .percent() ? 0.94 : 1)
                return Reading.DayValue(day: Day.today - Self.span + 1 + i, value: n, low: m.addsUp ? 0 : n * 0.85, high: m.addsUp ? n : n * 1.3)
            }
            return Reading(metric: m, value: days.last?.value ?? m.usual, note: m.addsUp ? nil : "3:40 PM", days: days)
        }
        workouts = [Workout(id: UUID(), name: "Basketball", day: Day.today - 1, minutes: 45, details: ["410 cal", "146 bpm"]),
                    Workout(id: UUID(), name: "Run", day: Day.today - 3, minutes: 24, details: ["3.6 km", "265 cal", "158 bpm"])]
        loaded = true
    }
    /// Every query is really made once here, because HealthKit crashes on one that is put together wrong
    func checkQueries() async {
        log.notice("health check: started")
        _ = await lastRings()
        _ = await recentWorkouts()
        await withTaskGroup(of: Void.self) { group in
            for m in Metric.all { group.addTask { _ = await self.newest(m); _ = await self.daily(m) } }
        }
        log.notice("health check: \(Metric.all.filter { $0.type.is(compatibleWith: $0.unit) }.count, privacy: .public) of \(Metric.all.count, privacy: .public) kinds fit")
    }
}
