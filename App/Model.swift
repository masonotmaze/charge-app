import SwiftUI
import UserNotifications

// MARK: - Days

/// Whole local days counted from 1 January 2001, so "tomorrow" is just +1.
enum Day {
    static var today: Int { index(Date()) }
    private static var epoch: Date { Calendar.current.startOfDay(for: Date(timeIntervalSinceReferenceDate: 43_200)) }
    static func index(_ date: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: epoch, to: cal.startOfDay(for: date)).day ?? 0
    }
    static func date(_ day: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: day, to: epoch) ?? Date()
    }
    /// 1 is Sunday, 7 is Saturday
    static func weekday(_ day: Int) -> Int { Calendar.current.component(.weekday, from: date(day)) }
    static func name(_ day: Int) -> String {
        switch day - today {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        // A weekday alone only says enough within a week
        case -6...6: return weekdayName(day)
        default: return short(day)
        }
    }
    static func weekdayName(_ day: Int) -> String { date(day).formatted(.dateTime.weekday(.wide)) }
    /// "45 min", "2 h", "1 h 20 min"
    static func length(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }
    /// Minutes after midnight, as a moment on a day and back
    static func moment(_ day: Int, _ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: date(day)) ?? date(day)
    }
    static func minute(_ d: Date) -> Int { Calendar.current.component(.hour, from: d) * 60 + Calendar.current.component(.minute, from: d) }
    /// Minutes after midnight right now. The made-up data can hold the clock still.
    static func now(_ date: Date = Date()) -> Int {
        let held = UserDefaults.standard.bool(forKey: "demo") ? UserDefaults.standard.integer(forKey: "now") : 0
        return held > 0 ? held : minute(date)
    }
    static func clock(_ minutes: Int) -> String { moment(today, minutes).formatted(date: .omitted, time: .shortened) }
    /// Just the numbers, for the narrow column in Today
    static func dial(_ minutes: Int) -> String { String(format: "%d:%02d", (minutes / 60 + 11) % 12 + 1, minutes % 60) }
    static func short(_ day: Int) -> String { date(day).formatted(.dateTime.month(.abbreviated).day()) }
}

// MARK: - Saved things

struct Todo: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var minutes = 15
    var day = Day.today
    var due: Int? = nil
    var homework = false
    var important = false
    var doneOn: Int? = nil
    /// Minutes after midnight. Only a task with a set time has one.
    var start: Int? = nil
    var notes: String? = nil
    /// The day it was put on by hand. A low battery doesn't push it off that day.
    var pinned: Int? = nil
    /// Never pushed to another day by a low battery
    func stays(on today: Int) -> Bool { important || start != nil || pinned == today || (due.map { $0 <= today + 1 } ?? false) }
}

/// Something big on the calendar. No start time means all day.
struct Event: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var day = Day.today
    var start: Int? = nil
    var end: Int? = nil
    var notes: String? = nil
    /// The calendar it came from, for events that belong to the iPhone's Calendar. Those are never saved or edited here.
    var calendar: String? = nil
}

struct Habit: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var days: Set<Int> = []
}

struct Goal: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var unit = ""
    var target = 10
    var now = 0
}

struct JournalEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var day = Day.today
    var mood = 2
    var question = ""
    var text = ""
}

struct SetLog: Codable, Equatable { var reps: Int; var weight: Int }

struct ExerciseLog: Codable, Identifiable, Equatable {
    var id = UUID()
    var day = Day.today
    var exercise = ""
    var sets: [SetLog] = []
}

struct OutsideLog: Codable, Identifiable, Equatable {
    var id = UUID()
    var day = Day.today
    var kind = ""
    var minutes = 0
    var calories: Int? = nil
    var miles: Double? = nil
}

struct SavedData: Codable {
    var energy = 59
    var energyByDay: [Int: Int] = [:]
    var minutesByDay: [Int: Int] = [:]
    var finished: [Int: Set<String>] = [:]
    var bonusDays: Set<Int> = []
    var lastDay = Day.today
    var todos: [Todo] = []
    var habits: [Habit] = [Habit(title: "Make my bed"), Habit(title: "Stretch for two minutes"), Habit(title: "Phone away by 10")]
    var goals: [Goal] = [Goal(title: "50 push-ups in one workout", unit: "push-ups", target: 50, now: 0)]
    var journal: [JournalEntry] = []
    var exercises: [ExerciseLog] = []
    var outside: [OutsideLog] = []
    var levels: [String: Int] = [:]
    var xp = 0
    /// Optional, so data saved before this existed still opens
    var xpByDay: [Int: Int]? = nil
    var events: [Event]? = nil
    /// School days marked as a late start
    var lateDays: Set<Int>? = nil
    /// The minute a day was caught up. What wasn't done by then starts from there.
    var catchUp: [Int: Int]? = nil
    /// Minutes the rest of a day was moved back
    var movedBack: [Int: Int]? = nil
    /// The highest level so far, so losing and earning back a few XP isn't celebrated twice
    var topLevel: Int? = nil
    var restDays: Set<Int> = [1, 4]
    var maxWeight = 10
    var sound = true
    var haptics = true
    var reminders = false
    var background = "denali"
    /// The picture behind the Home Screen widgets
    var autoRecap: Bool?
    var recapWeek: Int?
    var morning: Bool?
    var readingTimes: [Int: Int]?
    var focus: FocusClock?
    var widgetTheme: String? = nil
}

// MARK: - The plan for one day

enum BlockKind: String, Codable { case read, study, workout, outside }

struct Block: Identifiable, Equatable, Codable {
    var kind: BlockKind
    var title: String
    var detail: String
    var minutes: Int
    var id: String { kind.rawValue }
}

enum Plan {
    /// From here up it's a full day: the home workout and a walk, on rest days too
    static let fullDay = 95
    /// Minutes at 15%, 59% and 100%. Everything in between slides smoothly.
    private static func slide(_ e: Int, _ low: Double, _ mid: Double, _ high: Double) -> Int {
        let x = Double(min(100, max(15, e)))
        let v = x <= 59 ? low + (mid - low) * (x - 15) / 44 : mid + (high - mid) * (x - 59) / 41
        return Int(v.rounded())
    }
    static func read(_ e: Int) -> Int { slide(e, 5, 20, 30) }
    static func study(_ e: Int) -> Int { slide(e, 5, 20, 35) }
    static func workout(_ e: Int, rest: Bool = false) -> Int {
        if rest, e >= fullDay { return 20 }
        return rest ? min(8, slide(e, 3, 5, 8)) : slide(e, 5, 10, 35)
    }
    static func outside(_ e: Int) -> Int { slide(e, 0, 10, 20) }
    /// Room left for to-dos on top of the blocks
    static func todoRoom(_ e: Int) -> Int { slide(e, 10, 45, 90) }

    static func outsideKind(energy: Int, day: Int, rest: Bool) -> String {
        if rest || energy < 45 || energy >= fullDay { return "Walk" }
        return "Run"
    }

    static func summary(_ e: Int) -> String {
        switch e {
        case ..<25: return "Small things today, then rest."
        case ..<50: return "A light day."
        case ..<75: return "About half a day. The important things stay."
        case ..<95: return "Most of your list fits."
        default: return "Your whole list fits."
        }
    }
}

// MARK: - Store

/// A line above the tabs that goes away by itself
struct Notice: Identifiable {
    var id = UUID()
    var text: String
    var undo: (@MainActor (Store) -> Void)?
}

@MainActor
final class Store: ObservableObject {
    @Published var batteryRequest = 0
    private(set) var newInstall = false
    @Published var showFocus = false
    @Published var workoutActive = false
    @Published var celebrating = false
    @Published var restoring = false
    private var replacing = false
    private var protectedFile = false
    private var backupDay: Int?
    @Published var data: SavedData {
        didSet {
            if replacing { return }
            let gained = data.xp - oldValue.xp
            if gained != 0 {
                data.xpByDay = (data.xpByDay ?? [:]).merging([today: gained], uniquingKeysWith: +)
                let top = max(data.topLevel ?? 1, Store.level(oldValue.xp).number), now = level.number
                data.topLevel = max(top, now)
                if now > top { leveled = now }
            }
            save()
        }
    }
    @Published var today = Day.today
    /// From the iPhone's calendars, by day. Not part of the saved data.
    @Published var phoneEvents: [Int: [Event]] = [:] { didSet { if phoneEvents != oldValue { share() } } }
    /// What the widgets were last given
    var shared: Glance?
    @Published var notice: Notice?
    /// A level that was just reached and not celebrated yet
    @Published var leveled: Int?
    let demo: Bool
    private let file: URL

    init() {
        demo = UserDefaults.standard.bool(forKey: "demo")
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appending(path: "charge.json")
        if demo {
            data = Store.sample()
        } else if let raw = try? Data(contentsOf: file) {
            if let old = try? JSONDecoder().decode(SavedData.self, from: raw) {
                data = old
            } else {
                // Keep a file that can't be read instead of writing over it.
                do {
                    try FileManager.default.moveItem(at: file, to: folder.appending(path: "charge-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
                } catch { protectedFile = true }
                restoring = true
                data = SavedData()
            }
        } else {
            protectedFile = FileManager.default.fileExists(atPath: file.path)
            newInstall = !protectedFile
            restoring = protectedFile
            data = SavedData()
        }
        rollOver()
    }

    private var pending: Task<Void, Never>?
    /// Dragging the battery changes data many times a second, so writing waits until it is quiet.
    private func save() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.saveNow() }
        }
    }
    func saveNow() {
        pending?.cancel()
        share()
        guard !demo, let raw = try? JSONEncoder().encode(data) else { return }
        guard !protectedFile else { return }
        do {
            if backupDay != today, !restoring, FileManager.default.fileExists(atPath: file.path) {
                do { try Backup.rotate(file, day: today) } catch { say("Automatic backup unavailable.") }
                backupDay = today
            }
            try raw.write(to: file, options: .atomic)
        } catch { say("Couldn’t save changes. Check iPhone storage."); return }
        Reminders.update(data)
    }
    func restore(_ raw: Data) throws {
        guard !protectedFile, !demo else { throw CocoaError(.fileWriteNoPermission) }
        var replacement = try Backup.decode(raw)
        replacement.focus = nil
        replacement.reminders = data.reminders
        let current = try JSONEncoder().encode(data)
        if !restoring { try current.write(to: Backup.previous, options: .atomic) }
        try JSONEncoder().encode(replacement).write(to: file, options: .atomic)
        replacing = true
        data = replacement
        replacing = false
        notice = nil; leveled = nil; restoring = false
        Reminders.stopTimer()
        Task { await syncFocus() }
        rollOver(); saveNow()
    }

    func say(_ text: String, undo: (@MainActor (Store) -> Void)? = nil) { notice = Notice(text: text, undo: undo) }

    // MARK: Energy

    func setEnergy(_ e: Int) {
        guard e != data.energy || data.energyByDay[today] == nil else { return }
        var d = data
        d.energy = e
        d.energyByDay[today] = e
        data = d
    }

    var isRestDay: Bool { data.restDays.contains(Day.weekday(today)) }

    /// On a new day, moves that were only shown become real and unfinished things come along.
    func rollOver() {
        let now = Day.today
        if now != data.lastDay {
            var d = data
            let shown = Store.layout(d.todos, today: d.lastDay, energy: d.energyByDay[d.lastDay] ?? d.energy)
            for i in d.todos.indices where d.todos[i].doneOn == nil {
                if let day = shown[d.todos[i].id] { d.todos[i].day = day }
                if d.todos[i].day < now { d.todos[i].day = now }
            }
            d.lastDay = now
            data = d
        }
        today = now
    }

    // MARK: To-dos

    /// Which day each open to-do is on at this energy. Raising the battery brings things back.
    static func layout(_ todos: [Todo], today: Int, energy: Int) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        var load: [Int: Int] = [:]
        let open = todos.filter { $0.doneOn == nil }
        for t in open where t.day > today {
            result[t.id] = t.day
            load[t.day, default: 0] += t.minutes
        }
        let mine = open.filter { $0.day <= today }.enumerated().sorted { a, b in
            let x = a.element, y = b.element
            if x.stays(on: today) != y.stays(on: today) { return x.stays(on: today) }
            let dx = x.due ?? .max, dy = y.due ?? .max
            return dx != dy ? dx < dy : a.offset < b.offset
        }.map(\.element)
        var room = Plan.todoRoom(energy)
        for t in mine {
            if t.stays(on: today) || t.minutes <= room || energy >= 100 {
                result[t.id] = today
                room -= t.minutes
            } else {
                let last = min(today + 5, max(today + 1, (t.due ?? .max) - 1))
                let day = (today + 1...last).min { load[$0, default: 0] < load[$1, default: 0] } ?? today + 1
                result[t.id] = day
                load[day, default: 0] += t.minutes
            }
        }
        return result
    }

    var layout: [UUID: Int] { Store.layout(data.todos, today: today, energy: data.energy) }

    func todos(on day: Int) -> [Todo] {
        let where_ = layout
        return data.todos.filter { t in
            if let done = t.doneOn { return done == day }
            return where_[t.id] == day
        }
    }
    func isLate(_ day: Int) -> Bool { data.lateDays?.contains(day) ?? false }
    func schoolStarts(_ day: Int) -> Int { isLate(day) ? School.lateStart : School.starts }
    func setLate(_ day: Int, _ on: Bool) {
        var days = data.lateDays ?? []
        if on { days.insert(day) } else { days.remove(day) }
        data.lateDays = days
    }
    func events(on day: Int) -> [Event] {
        ((data.events ?? []).filter { $0.day == day } + (phoneEvents[day] ?? [])).sorted { ($0.start ?? -1) < ($1.start ?? -1) }
    }
    func wasMoved(_ t: Todo) -> Bool { t.doneOn == nil && t.day <= today && layout[t.id] != today }

    func toggle(_ t: Todo) {
        guard let i = data.todos.firstIndex(where: { $0.id == t.id }) else { return }
        var d = data
        if d.todos[i].doneOn == nil {
            d.todos[i].doneOn = today
            d.xp += 10
        } else {
            d.todos[i].doneOn = nil
            d.todos[i].day = max(today, d.todos[i].day)
            d.xp = max(0, d.xp - 10)
        }
        data = d
        Feel.tap(data)
    }
    func put(_ t: Todo) {
        if let i = data.todos.firstIndex(where: { $0.id == t.id }) {
            var new = t
            if new.day != data.todos[i].day { new.pinned = new.day }
            data.todos[i] = new
        } else { data.todos.append(t) }
    }
    func put(_ e: Event) {
        var list = data.events ?? []
        if let i = list.firstIndex(where: { $0.id == e.id }) { list[i] = e } else { list.append(e) }
        data.events = list
    }

    // Everything deleted can come back, in its old place

    func remove(_ t: Todo) {
        guard let i = data.todos.firstIndex(where: { $0.id == t.id }) else { return }
        let old = data.todos.remove(at: i)
        say("Deleted \(old.title)") { $0.data.todos.insert(old, at: min(i, $0.data.todos.count)) }
    }
    func remove(_ h: Habit) {
        guard let i = data.habits.firstIndex(where: { $0.id == h.id }) else { return }
        let old = data.habits.remove(at: i)
        say("Deleted \(old.title)") { $0.data.habits.insert(old, at: min(i, $0.data.habits.count)) }
    }
    func remove(_ g: Goal) {
        guard let i = data.goals.firstIndex(where: { $0.id == g.id }) else { return }
        let old = data.goals.remove(at: i)
        say("Deleted \(old.title)") { $0.data.goals.insert(old, at: min(i, $0.data.goals.count)) }
    }
    func remove(_ e: Event) {
        guard let old = data.events?.first(where: { $0.id == e.id }) else { return }
        data.events?.removeAll { $0.id == e.id }
        say("Deleted \(old.title)") { $0.put(old) }
    }
    func move(_ id: UUID, to day: Int) {
        guard let i = data.todos.firstIndex(where: { $0.id == id }) else { return }
        var d = data
        d.todos[i].day = day
        d.todos[i].pinned = day
        data = d
    }
    /// Homework with a set time has its own place in the day, so the homework timer takes the next one.
    var nextHomework: Todo? {
        data.todos.filter { $0.homework && $0.doneOn == nil && $0.start == nil }.min { ($0.due ?? .max) < ($1.due ?? .max) }
    }

    /// The homework already covered by the homework timer isn't listed or counted a second time.
    var extras: [Todo] { todos(on: today).filter { $0.id != nextHomework?.id } }
    /// Homework due tomorrow gets the time it needs, even on a low battery.
    private var studyMinutes: Int {
        let plan = Plan.study(data.energy)
        guard let h = nextHomework, h.stays(on: today) else { return plan }
        return max(plan, h.minutes)
    }
    var allDone: Bool { blocks.allSatisfy(isDone) && extras.allSatisfy { $0.doneOn != nil } }

    // MARK: Blocks

    var blocks: [Block] {
        let e = data.energy
        var list = [Block(kind: .read, title: "Read", detail: "Any book you like", minutes: Plan.read(e))]
        var study = "Go over today's notes"
        if let h = nextHomework { study = h.title + (h.due.map { ", due " + Day.name($0).lowercasedIfRelative } ?? "") }
        let session = Trainer.session(data, day: today)
        list.append(Block(kind: .workout, title: session.title, detail: session.summary, minutes: Plan.workout(e, rest: isRestDay)))
        let out = Plan.outside(e)
        if out >= 3 {
            let kind = Plan.outsideKind(energy: e, day: today, rest: isRestDay)
            let detail = ["Walk": "Easy pace, outside", "Run": "Slow enough to talk"][kind] ?? ""
            list.append(Block(kind: .outside, title: kind, detail: detail, minutes: out))
        }
        list.append(Block(kind: .study, title: nextHomework == nil ? "Study" : "Homework", detail: study, minutes: studyMinutes))
        return list
    }
    func isDone(_ b: Block) -> Bool { data.finished[today]?.contains(b.id) ?? false }

    // MARK: Times

    /// A part of today's plan and when it happens. No start means it fits nowhere, so it's for whenever there's time.
    struct Planned {
        enum Part { case block(Block), todo(Todo) }
        var part: Part
        var home: Int
        var start: Int?
        var moved: Bool
        var end = 0
    }
    func isDone(_ p: Planned) -> Bool {
        switch p.part { case .block(let b): return isDone(b); case .todo(let t): return t.doneOn != nil }
    }
    /// The plan never runs later than this
    static let evening = 22 * 60

    /// Reading before school, moving after school, homework in the evening, and to-dos in what's left.
    /// A part that an event overlaps moves to an hour after that event. If it would end after ten in the evening,
    /// it goes in the latest gap before the event, or before ten, instead. After catching up, what isn't done starts from then. School, events and tasks with a set time never move.
    var plan: [Planned] {
        var homes: [(home: Int, room: Int, parts: [Planned.Part])] = [(7 * 60 + 30, 30, []), (16 * 60, 60, []), (20 * 60, 120, [])]
        for b in blocks {
            let i = b.kind == .read ? 0 : b.kind == .study ? 2 : 1
            homes[i].parts.append(.block(b)); homes[i].room -= b.minutes
        }
        for t in extras where t.start == nil {
            let i = homes.firstIndex { t.minutes <= $0.room } ?? 2
            homes[i].parts.append(.todo(t)); homes[i].room -= t.minutes
        }

        let school = School.on(today) == .school
        let events = events(on: today).compactMap { e in e.start.map { $0..<max($0 + 1, e.end ?? $0 + 60) } }
        var taken = extras.compactMap { t in t.start.map { $0..<$0 + max(1, t.minutes) } }
        if school { taken.append(schoolStarts(today)..<School.ends) }

        let caught = data.catchUp?[today] ?? 0, back = data.movedBack?[today] ?? 0
        var list: [Planned] = []
        for h in homes {
            var next = h.home, waited = false
            for part in h.parts {
                let long: Int
                // Short parts still get room for their name in the day view
                switch part { case .block(let b): long = max(26, b.minutes); case .todo(let t): long = max(1, t.minutes) }
                let done = isDone(Planned(part: part, home: h.home, moved: false))
                // Moved back with the button in Week, from the first thing that isn't done
                if !done, !waited { next += back; waited = true }
                let from = done || caught == 0 ? 0 : caught + back
                var at = max(next, from), before: Int?
                while true {
                    let span = at..<at + long
                    if let e = events.first(where: { $0.overlaps(span) }) {
                        before = min(before ?? .max, e.lowerBound)
                        at = e.upperBound + 60
                    } else if let t = taken.first(where: { $0.overlaps(span) }) {
                        at = t.upperBound
                    } else { break }
                }
                var start: Int? = at
                if at + long > Self.evening {
                    let first = max(from, school ? School.ends : 7 * 60 + 30)
                    start = stride(from: min(before ?? Self.evening, Self.evening) - long, through: first, by: -5).first { s in !(events + taken).contains { $0.overlaps(s..<s + long) } }
                }
                let moved = start != next
                if !moved { next += long }
                if let start { taken.append(start..<start + long) }
                list.append(Planned(part: part, home: h.home, start: start, moved: moved, end: (start ?? 0) + long))
            }
        }
        return list
    }

    /// Something in the plan went by without being done, and there's still evening left for it
    func isBehind(at now: Int) -> Bool {
        now < Self.evening - 15 && plan.contains { $0.start != nil && $0.end <= now && !isDone($0) }
    }
    /// Plans what's left from now on
    func catchUp(at now: Int) {
        var d = data
        d.catchUp = [today: (now + 4) / 5 * 5]
        d.movedBack = nil
        data = d
    }

    /// Something on this day isn't done and can still go later. School and events stay where they are.
    func canMoveBack(_ day: Int) -> Bool {
        todos(on: day).contains { $0.start != nil && $0.doneOn == nil } || (day == today && plan.contains { $0.start != nil && !isDone($0) })
    }
    /// Everything on this day that isn't done goes later
    func moveBack(_ day: Int, by minutes: Int = 30) {
        let old = data, tasks = Set(todos(on: day).filter { $0.start != nil && $0.doneOn == nil }.map(\.id))
        let times = plan.map(\.start)
        var d = data
        for i in d.todos.indices where tasks.contains(d.todos[i].id) {
            // Nothing goes past midnight
            if let at = d.todos[i].start, at + minutes + d.todos[i].minutes <= 24 * 60 { d.todos[i].start = at + minutes }
        }
        if day == today { d.movedBack = [today: (d.movedBack?[today] ?? 0) + minutes] }
        data = d
        if d.todos == old.todos, plan.map(\.start) == times {
            data = old
            say("There's no room left to move things back")
            return
        }
        say("\(Day.name(day)) moved back \(minutes) minutes") { s in
            var d = s.data
            d.movedBack = old.movedBack
            for t in old.todos where tasks.contains(t.id) { if let i = d.todos.firstIndex(where: { $0.id == t.id }) { d.todos[i].start = t.start } }
            s.data = d
        }
    }

    func finish(_ kind: BlockKind, minutes: Int, xp: Int) {
        var d = data
        if kind == .read {
            var times = d.readingTimes ?? [:]
            times[today] = Day.minute(Date())
            d.readingTimes = times
        }
        d.finished[today, default: []].insert(kind.rawValue)
        d.minutesByDay[today, default: 0] += minutes
        d.xp += xp
        let name = blocks.first { $0.kind == kind }?.title ?? kind.rawValue.capitalized
        data = d
        var line = "\(name) done, +\(xp) XP"
        // A low-energy day earns the same bonus as a full one.
        if !data.bonusDays.contains(today), blocks.allSatisfy(isDone) {
            data.bonusDays.insert(today)
            data.xp += 50
            line = "Your whole plan is done, +\(xp + 50) XP"
        }
        say(line)
        Feel.success(data)
    }

    // MARK: Level and streak

    /// Level 2 takes 100 XP, level 3 another 150, then 200, and so on.
    var level: (number: Int, into: Int, size: Int) { Self.level(data.xp) }
    static func level(_ xp: Int) -> (number: Int, into: Int, size: Int) {
        var n = 1, left = xp, size = 100
        while left >= size { left -= size; n += 1; size += 50 }
        return (n, left, size)
    }
    /// All the XP it takes to reach a level
    static func xpNeeded(for level: Int) -> Int { (level - 1) * 100 + 25 * (level - 1) * (level - 2) }
    func wasActive(_ day: Int) -> Bool { !(data.finished[day]?.isEmpty ?? true) }
    /// The days you did something. One missed day is skipped, two in a row end it. Today only counts once it's done.
    var streak: Int {
        var d = wasActive(today) ? today : today - 1, n = 0
        while wasActive(d) || wasActive(d - 1) {
            if wasActive(d) { n += 1 }
            d -= 1
        }
        return n
    }
    var bestStreak: Int {
        var best = 0, run = 0, before = -1_000_000
        for d in data.finished.filter({ !$0.value.isEmpty }).keys.sorted() {
            run = d - before <= 2 ? run + 1 : 1
            before = d
            best = max(best, run)
        }
        return best
    }
    var bestPushUps: Int {
        data.exercises.filter { $0.exercise == "pushup" }.map { $0.sets.reduce(0) { $0 + $1.reps } }.max() ?? 0
    }
    func last(_ exercise: String) -> ExerciseLog? {
        data.exercises.last { $0.exercise == exercise && !$0.sets.isEmpty }
    }

    // MARK: Made-up data for screenshots, never saved

    static func sample() -> SavedData {
        var d = SavedData()
        let t = Day.today
        let e = UserDefaults.standard.integer(forKey: "energy")
        d.energy = e == 0 ? 72 : e
        d.todos = [
            Todo(title: "Math worksheet", minutes: 20, due: t + 1, homework: true),
            Todo(title: "Clean my room", minutes: 25),
            Todo(title: "Science vocab cards", minutes: 15, due: t + 3, homework: true),
            Todo(title: "Laundry", minutes: 15),
            Todo(title: "Pack gym bag", minutes: 5),
            Todo(title: "Call grandma", minutes: 20, day: t + 1, start: 18 * 60),
            Todo(title: "History essay outline", minutes: 30, day: t + 2, due: t + 5, homework: true),
        ]
        for i in 1...12 {
            d.energyByDay[t - i] = [62, 80, 45, 30, 71, 90, 100, 55, 48, 77, 66, 84][i - 1]
            d.minutesByDay[t - i] = [55, 80, 40, 25, 70, 95, 110, 50, 45, 75, 60, 85][i - 1]
            if i < 9 { d.finished[t - i] = ["read", "workout"] }
        }
        let xp = UserDefaults.standard.integer(forKey: "xp")
        d.xp = xp == 0 ? 640 : xp
        d.xpByDay = [t: 45]
        d.events = [Event(title: "Volleyball tryouts", day: t, start: 17 * 60, end: 18 * 60 + 30, notes: "Bring both shoes"), Event(title: "Dentist", day: t + 2, start: 16 * 60 + 30), Event(title: "Science fair", day: t + 9)]
        d.restDays = [Day.weekday(t + 3)]
        d.exercises = [ExerciseLog(day: t - 5, exercise: "pushup", sets: [SetLog(reps: 10, weight: 0), SetLog(reps: 10, weight: 0), SetLog(reps: 9, weight: 0)]),
                       ExerciseLog(day: t - 2, exercise: "pushup", sets: [SetLog(reps: 12, weight: 0), SetLog(reps: 11, weight: 0), SetLog(reps: 10, weight: 0)]),
                       ExerciseLog(day: t - 2, exercise: "curl", sets: [SetLog(reps: 12, weight: 8), SetLog(reps: 10, weight: 8)])]
        d.outside = [OutsideLog(day: t - 3, kind: "Walk", minutes: 25, calories: 90), OutsideLog(day: t - 1, kind: "Run", minutes: 18, calories: 150, miles: 1.6)]
        d.habits[0].days = Set((0...4).map { t - $0 })
        d.habits[1].days = [t - 1, t - 3]
        d.goals[0].now = 33
        d.journal = [(9, 1, "Tired all day. Went to bed early."), (6, 3, "Helped my brother with his project."), (4, 2, "Quiet day."), (1, 4, "Made six free throws in a row.")]
            .map { JournalEntry(day: t - $0.0, mood: $0.1, question: "What went well today?", text: $0.2) }
        return d
    }
}

extension String {
    /// "Today" and "Tomorrow" are lowercase mid-sentence, weekday names keep their capital.
    var lowercasedIfRelative: String { ["Today", "Tomorrow", "Yesterday"].contains(self) ? lowercased() : self }
}

// MARK: - Reminders

enum Reminders {
    static func turnOn() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
    struct Note: Equatable { var id: String, title: String, body: String, day: Int, minute: Int }

    /// What is still to come after this moment, soonest first. An iPhone keeps 64 at most.
    static func notes(_ data: SavedData, day: Int, minute: Int) -> [Note] {
        var list: [Note] = []
        for t in data.todos where t.doneOn == nil {
            if let at = t.start { list.append(Note(id: t.id.uuidString, title: t.title, body: "Planned for now.", day: t.day, minute: at)) }
            guard t.homework, let due = t.due else { continue }
            // Added after 8 in the evening, it still gets one the next morning
            let late = (day, minute) >= (due - 1, 20 * 60)
            list.append(Note(id: t.id.uuidString + ".due", title: t.title, body: late ? "Due today." : "Due tomorrow.", day: late ? due : due - 1, minute: late ? 7 * 60 + 30 : 20 * 60))
        }
        for e in data.events ?? [] {
            guard let at = e.start else { continue }
            list.append(Note(id: e.id.uuidString, title: e.title, body: "Starts at \(Day.clock(at)).", day: e.day, minute: max(0, at - 10)))
        }
        return Array(list.filter { ($0.day, $0.minute) > (day, minute) }.sorted { ($0.day, $0.minute) < ($1.day, $1.minute) }.prefix(60))
    }
    static func morningNote(_ data: SavedData, day: Int) -> Note? {
        guard data.morning != false else { return nil }
        let logged = data.energyByDay[day] != nil
        if logged, data.finished[day]?.isEmpty == false { return nil }
        let streak = [day - 1, day - 2].contains { data.finished[$0]?.isEmpty == false }
        return Note(id: logged ? "morning.read" : "morning.energy",
                    title: logged ? "Time for a few pages?" : "How are you feeling today?",
                    body: logged ? (streak ? "Keep your streak going with a little reading." : "Start with a short read.") : "Set your energy to plan your day.",
                    day: day, minute: 480)
    }

    /// Runs every time the data is saved
    static func update(_ data: SavedData) {
        let center = UNUserNotificationCenter.current()
        guard !UserDefaults.standard.bool(forKey: "demo") else { return }
        center.getPendingNotificationRequests { old in
            center.removePendingNotificationRequests(withIdentifiers: old.map(\.identifier).filter { $0 != "timer" })
            guard data.reminders else { return }
            let today = Day.today, minute = Day.minute(Date())
            var pending = notes(data, day: today, minute: minute)
            if data.morning != false {
                for offset in 0...13 where offset > 0 || minute < 480 {
                    if let note = morningNote(data, day: today + offset) {
                        var item = note
                        item.id += ".\(item.day)"
                        pending.append(item)
                    }
                }
            }
            for n in pending.sorted(by: { ($0.day, $0.minute) < ($1.day, $1.minute) }).prefix(63) {
                var when = Calendar.current.dateComponents([.year, .month, .day], from: Day.date(n.day))
                when.hour = n.minute / 60; when.minute = n.minute % 60
                add(n.id, n.title, n.body, when, repeats: false)
            }
        }
    }
    private static func add(_ id: String, _ title: String, _ body: String, _ when: DateComponents, repeats: Bool) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: repeats)))
    }
    static func timer(_ title: String, in seconds: Double) {
        stopTimer()
        guard seconds > 1 else { return }
        let c = UNMutableNotificationContent()
        c.title = "Time's up"; c.body = title; c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "timer", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
    }
    static func stopTimer() { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["timer"]) }
}

// MARK: - Sentences

extension Reader {
    /// Read as if said right now
    init(_ sentence: String) {
        self.init(sentence, today: Day.today, weekday: Day.weekday(Day.today), now: Day.now(), year: Calendar.current.component(.year, from: Date())) { y, m, d in
            let parts = DateComponents(calendar: .current, year: y, month: m, day: d)
            return parts.isValidDate ? parts.date.map(Day.index) : nil
        }
    }
    /// With a time and no due date it belongs at that time
    var timed: Bool { start != nil && !due }
    var event: Event {
        Event(title: title, day: day ?? Day.today, start: start, end: start.map { min(24 * 60 - 1, end ?? $0 + 60) })
    }
    /// Put on its day by hand, so a low battery leaves it there
    var todo: Todo {
        let on = due ? Day.today : day ?? Day.today
        let long = length ?? start.flatMap { a in end.map { $0 - a } } ?? 15
        return Todo(title: title, minutes: min(180, max(5, long)), day: on, due: due ? day : nil, homework: due, start: due ? nil : start, pinned: due ? nil : on)
    }
}
