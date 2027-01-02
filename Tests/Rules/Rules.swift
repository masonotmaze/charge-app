import XCTest
import SwiftUI
@testable import Charge

/// The planning rules, without the screen
@MainActor
final class Rules: XCTestCase {
    func testPreviousSaveWithoutNewKeys() throws {
        var old = SavedData()
        old.xp = 512
        old.energyByDay[t-1] = 44
        let raw = try JSONEncoder().encode(old)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        for key in ["autoRecap", "recapWeek", "morning", "focus", "readingTimes"] { XCTAssertNil(json[key]) }
        let decoded = try Backup.decode(raw)
        XCTAssertEqual(decoded.xp, 512)
        XCTAssertEqual(decoded.energyByDay[t-1], 44)
        XCTAssertNil(decoded.focus)
    }

    func testWeeklyHistory() {
        var d = SavedData()
        let last = WeekReport(d, today: t).end
        XCTAssertEqual(Day.weekday(last), 1)
        d.energyByDay = [last: 85, last-4: 25, last-7: 90]
        let week = WeekReport(d, today: t)
        XCTAssertEqual(week.average, 55)
        XCTAssertEqual(week.high, last)
        XCTAssertEqual(week.low, last-4)
        d.energyByDay = [t-7: 30, t-14: 60]
        XCTAssertNil(WeekReport.suggestion(d, today: t))
        d.energyByDay[t-21] = 90
        XCTAssertEqual(WeekReport.suggestion(d, today: t), 60)
    }

    func testTimerBackupAndMorning() throws {
        var d = SavedData()
        XCTAssertEqual(Reminders.morningNote(d, day: t)?.minute, 480)
        d.energyByDay[t] = 55
        XCTAssertEqual(Reminders.morningNote(d, day: t)?.id, "morning.read")
        d.finished[t] = ["read"]
        XCTAssertNil(Reminders.morningNote(d, day: t))
        d.morning = false
        XCTAssertNil(Reminders.morningNote(d, day: t+1))
        let start = Date()
        var clock = FocusClock(block: Block(kind: .read, title: "Read", detail: "", minutes: 5), remaining: 300)
        clock.toggle(start)
        d.focus = clock
        let restored = try Backup.decode(JSONEncoder().encode(d))
        XCTAssertEqual(restored.focus?.left(start.addingTimeInterval(17)), 283)
        clock.toggle(start.addingTimeInterval(23))
        XCTAssertEqual(clock.left(start.addingTimeInterval(90)), 277)
        d.energy = -1
        XCTAssertThrowsError(try Backup.decode(JSONEncoder().encode(d)))
    }

    private var t: Int { Day.today }

    private func store(_ energy: Int = 72, _ change: (inout SavedData) -> Void = { _ in }) -> Store {
        let s = Store()
        var d = SavedData()
        d.energy = energy
        d.restDays = [Day.weekday(t)]
        change(&d)
        s.data = d
        return s
    }

    func testNames() {
        XCTAssertEqual(Day.name(t), "Today")
        XCTAssertEqual(Day.name(t + 3), Day.weekdayName(t + 3))
        XCTAssertEqual(Day.name(t + 14), Day.short(t + 14), "Two weeks away can't just say a weekday")
        XCTAssertEqual(Day.length(45), "45 min")
        XCTAssertEqual(Day.length(120), "2 h")
        XCTAssertEqual(Day.length(125), "2 h 5 min")
        XCTAssertEqual(count(1, "rep"), "1 rep")
    }

    func testOldDataStillOpens() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Old","minutes":15,"day":9000,"homework":false,"important":false}"#
        XCTAssertNil(try JSONDecoder().decode(Todo.self, from: Data(old.utf8)).pinned)
    }

    func testTaskPutOnTodayStays() {
        let s = store(15) { $0.todos = [Todo(title: "Big", minutes: 90, day: Day.today + 2)] }
        s.move(s.data.todos[0].id, to: t)
        XCTAssertEqual(s.layout[s.data.todos[0].id], t)
    }

    func testLowBatteryMovesAndFullBringsBack() {
        let s = store(15) { $0.todos = [Todo(title: "Big", minutes: 90)] }
        XCTAssertNotEqual(s.layout[s.data.todos[0].id], t)
        s.setEnergy(100)
        XCTAssertEqual(s.layout[s.data.todos[0].id], t)
    }

    func testUntickingKeepsTheDay() {
        let s = store { $0.todos = [Todo(title: "Later", day: Day.today + 3)] }
        s.toggle(s.data.todos[0]); XCTAssertEqual(s.data.xp, 10)
        s.toggle(s.data.todos[0]); XCTAssertEqual(s.data.xp, 0)
        XCTAssertEqual(s.data.todos[0].day, t + 3)
    }

    func testTimedHomeworkShowsOnce() {
        let s = store { $0.todos = [Todo(title: "Essay", homework: true, start: 17 * 60)] }
        XCTAssertNil(s.nextHomework)
        XCTAssertEqual(s.extras.map(\.title), ["Essay"])
    }

    func testNothingOverlapsOrRunsPastTen() {
        for energy in [15, 40, 59, 80, 100] {
            for events in [[], [(960, 1080)], [(960, 1260)], [(420, 1320)], [(1080, 1200), (1230, 1300)]] {
                let s = store(energy) { d in
                    d.events = events.map { Event(title: "E", start: $0.0, end: $0.1) }
                    d.todos = (0..<12).map { Todo(title: "T\($0)", minutes: 25, important: true) } + [Todo(title: "Timed", minutes: 30, start: 1000)]
                }
                let spans = s.plan.compactMap { p in p.start.map { $0..<p.end } }.sorted { $0.lowerBound < $1.lowerBound }
                XCTAssertEqual(s.plan.count, s.blocks.count + 12)
                for (a, b) in zip(spans, spans.dropFirst()) { XCTAssertLessThanOrEqual(a.upperBound, b.lowerBound, "\(energy) \(events)") }
                for x in spans {
                    XCTAssertLessThanOrEqual(x.upperBound, Store.evening, "\(energy) \(events)")
                    for e in events { XCTAssertFalse(x.overlaps(e.0..<e.1), "\(energy) \(events)") }
                }
            }
        }
    }

    func testBonusOnce() {
        let s = store()
        for b in s.blocks { s.finish(b.kind, minutes: 5, xp: 10) }
        XCTAssertEqual(s.data.xp, s.blocks.count * 10 + 50)
        s.finish(.read, minutes: 5, xp: 10)
        XCTAssertEqual(s.data.xp, s.blocks.count * 10 + 60)
        XCTAssertEqual(s.streak, 1)
    }

    func testEveryEnergyHasAWorkout() {
        for energy in 15...100 {
            for rest in [true, false] {
                let s = store(energy) { $0.restDays = rest ? [Day.weekday(Day.today)] : [] }
                let session = Trainer.session(s.data, day: t)
                XCTAssertFalse(session.steps.isEmpty)
                XCTAssertTrue(session.steps.allSatisfy { $0.sets > 0 && $0.reps > 0 && $0.weight <= s.data.maxWeight })
            }
        }
    }

    func testCatchUp() {
        let s = store(59) { $0.todos = [Todo(title: "Small", minutes: 15)] }
        let read = s.blocks.first { $0.kind == .read }!
        s.finish(.read, minutes: 5, xp: 0)
        for now in stride(from: 18 * 60, through: 21 * 60 + 30, by: 30) {
            s.catchUp(at: now)
            for p in s.plan {
                if case .block(let b) = p.part, b.kind == .read { XCTAssertEqual(p.start, 7 * 60 + 30, "Done things stay where they were"); XCTAssertEqual(b, read); continue }
                if let start = p.start { XCTAssertGreaterThanOrEqual(start, now); XCTAssertLessThanOrEqual(p.end, Store.evening) }
            }
            XCTAssertFalse(s.isBehind(at: now))
        }
        XCTAssertFalse(s.isBehind(at: Store.evening))
    }

    func testStreakForgivesOneDay() {
        func streak(_ ago: Int...) -> (Int, Int) {
            let s = store { d in for a in ago { d.finished[Day.today - a] = ["read"] } }
            return (s.streak, s.bestStreak)
        }
        XCTAssertTrue(streak(0, 1, 2) == (3, 3))
        XCTAssertTrue(streak(1, 2) == (2, 2), "Today isn't over yet")
        XCTAssertTrue(streak(0, 2, 3) == (3, 3), "One missed day is skipped")
        XCTAssertTrue(streak(2, 3) == (2, 2), "Yesterday missed, today still open")
        XCTAssertTrue(streak(3, 4) == (0, 2), "Two in a row end it")
        XCTAssertTrue(streak(0, 3, 4, 5) == (1, 3))
        XCTAssertTrue(streak() == (0, 0))
    }

    func testReminders() {
        var d = SavedData()
        d.todos = [Todo(title: "Essay", due: t + 1, homework: true), Todo(title: "Call", day: t, start: 17 * 60), Todo(title: "Gone", day: t, start: 9 * 60), Todo(title: "Any time")]
        d.events = [Event(title: "Game", day: t, start: 18 * 60), Event(title: "Trip", day: t + 1)]
        XCTAssertEqual(Reminders.notes(d, day: t, minute: 12 * 60).map { "\($0.title) \($0.day - t) \($0.minute)" }, ["Call 0 1020", "Game 0 1070", "Essay 0 1200"])
        XCTAssertEqual(Reminders.notes(d, day: t, minute: 21 * 60).map { "\($0.title) \($0.day - t) \($0.minute) \($0.body)" }, ["Essay 1 450 Due today."])
        d.todos[0].doneOn = t
        XCTAssertTrue(Reminders.notes(d, day: t, minute: 21 * 60).isEmpty)
    }

    func testUndo() {
        let s = store { $0.todos = ["A", "B", "C"].map { Todo(title: $0) }; $0.events = [Event(title: "E")] }
        s.remove(s.data.todos[1]); XCTAssertEqual(s.data.todos.map(\.title), ["A", "C"])
        s.notice?.undo?(s); XCTAssertEqual(s.data.todos.map(\.title), ["A", "B", "C"])
        s.remove(s.data.events![0]); XCTAssertEqual(s.data.events, [])
        s.notice?.undo?(s); XCTAssertEqual(s.data.events?.count, 1)
    }

    func testLevelIsCelebratedOnce() {
        let s = store { $0.xp = 95; $0.topLevel = 1; $0.todos = [Todo(title: "A")] }
        s.leveled = nil
        s.toggle(s.data.todos[0]); XCTAssertEqual(s.leveled, 2); s.leveled = nil
        s.toggle(s.data.todos[0]); s.toggle(s.data.todos[0]); XCTAssertNil(s.leveled)
    }

    func testSentences() {
        func read(_ s: String) -> Reader { Reader(s, today: 100, weekday: 3, now: 15 * 60, year: 2026) { _, m, d in m * 40 + d } }
        func check(_ s: String, _ title: String, _ day: Int?, _ start: Int?, _ end: Int? = nil, line: UInt = #line) {
            let r = read(s)
            XCTAssertEqual(r.title, title, line: line); XCTAssertEqual(r.day, day, s, line: line)
            XCTAssertEqual(r.start, start, s, line: line); XCTAssertEqual(r.end, end, s, line: line)
        }
        check("Schedule a trip to the mall with a friend on Monday from 4 to 5 pm", "Trip to the mall with a friend", 106, 960, 1020)
        check("mall trip monday 4 to 5", "Mall trip", 106, 960, 1020)
        check("dentist tomorrow at 9:30", "Dentist", 101, 570)
        check("read 5 to 10 pages", "Read 5 to 10 pages", nil, nil)
        check("buy 2 sun hats", "Buy 2 sun hats", nil, nil)
        check("dinner with grandma friday at 7:30", "Dinner with grandma", 103, 1170)
        check("dinner tomorrow at 8", "Dinner", 101, 1200)
        check("concert monday march 30 at 7 pm", "Concert", 150, 1140)
        check("dentist on the 25th at 3", "Dentist", 105, 900)
        let essay = read("essay due friday")
        XCTAssertTrue(essay.due); XCTAssertEqual(essay.day, 103); XCTAssertEqual(essay.title, "Essay")
        XCTAssertEqual(Reader("essay due tomorrow").todo.due, t + 1)
        XCTAssertEqual(Reader("run tomorrow for 20 minutes").todo.minutes, 20)
        XCTAssertEqual(Reader("game tomorrow at 6 pm").event.end, 19 * 60)
    }

    func testMoveBack() {
        let s = store(59) { d in
            d.events = [Event(title: "Tryouts", start: 17 * 60, end: 18 * 60)]
            d.todos = [Todo(title: "Call", minutes: 10, start: 19 * 60), Todo(title: "Late", minutes: 20, start: 23 * 60 + 30), Todo(title: "Other", day: Day.today + 2, start: 600)]
        }
        func read() -> Int? { s.plan.first { if case .block(let b) = $0.part { return b.kind == .read } else { return false } }?.start }
        let before = read()
        s.moveBack(t); s.moveBack(t)
        XCTAssertEqual(s.data.todos.map(\.start), [20 * 60, 23 * 60 + 30, 600])
        XCTAssertEqual(s.data.events?[0].start, 17 * 60, "An event moved")
        if School.on(t) != .school { XCTAssertEqual(read(), before.map { $0 + 60 }) }
        s.notice?.undo?(s)
        XCTAssertEqual(s.data.todos[0].start, 19 * 60 + 30)
        XCTAssertEqual(s.data.movedBack, [t: 30])
        s.moveBack(t + 2)
        XCTAssertEqual(s.data.todos[2].start, 630)
        XCTAssertFalse(s.canMoveBack(t + 4))
        for _ in 0..<40 { s.moveBack(t) }
        for p in s.plan { if p.start != nil { XCTAssertLessThanOrEqual(p.end, Store.evening) } }
    }

    func testNoBasketball() {
        for energy in 15...100 { for day in 0..<14 { XCTAssertNotEqual(Plan.outsideKind(energy: energy, day: day, rest: false), "Basketball") } }
    }

    func testGlance() throws {
        let s = store(59) { d in
            d.events = [Event(title: "Tryouts", start: 17 * 60, end: 18 * 60 + 30), Event(title: "Trip")]
            d.todos = [Todo(title: "Call", minutes: 10, start: 19 * 60), Todo(title: "Laundry")]
        }
        XCTAssertEqual(s.glance.done, 0)
        XCTAssertEqual(s.glance.total, s.blocks.count + 2)
        XCTAssertTrue(s.glance.items.contains { $0.title == "Tryouts" && $0.when == "5:00" && $0.side == "until 6:30" })
        XCTAssertEqual(s.glance.items.last?.when, "All day")
        s.toggle(s.data.todos[0]); s.finish(.read, minutes: 5, xp: 10)
        XCTAssertEqual(s.glance.done, 2)
        XCTAssertFalse(s.glance.items.contains { $0.title == "Call" || $0.title == "Read" }, "Done things are still next")
        let starts = s.glance.items.compactMap(\.start)
        XCTAssertEqual(starts, starts.sorted())
        XCTAssertEqual(try JSONDecoder().decode(Glance.self, from: JSONEncoder().encode(s.glance)), s.glance)
        s.glance.save()
        XCTAssertEqual(Glance.load(), s.glance)
        XCTAssertFalse(s.glance.isToday(Day.date(t + 1)), "Yesterday's day shows in the morning")
    }

    /// Pictures of every widget and theme, in /tmp/charge-shots
    func testWidgetPictures() throws {
        var g = Glance.example
        g.items[0].start = 16 * 60; g.items[0].end = 16 * 60 + 26
        let now = Day.moment(t, 15 * 60 + 35)
        func home(_ theme: Theme, _ g: Glance?) -> some View {
            HStack(spacing: 20) {
                MediumGlance(glance: g, now: now).padding(16).frame(width: 338, height: 158).background { ThemeArt(theme: theme.rawValue) }.clipShape(.rect(cornerRadius: 24))
                SmallGlance(glance: g, now: now).padding(16).frame(width: 158, height: 158).background { ThemeArt(theme: theme.rawValue) }.clipShape(.rect(cornerRadius: 24))
            }
        }
        var old = g, done = g
        old.day = Day.date(t - 1)
        done.items = []; done.done = 4; done.energy = 100
        let all = VStack(spacing: 20) {
            ForEach(Theme.allCases, id: \.self) { home($0, g) }
            home(.mountains, old); home(.winter, done); home(.beach, nil)
            HStack(spacing: 16) { ForEach([15, 28, 32, 36, 40, 59, 80, 100], id: \.self) { Mascot(energy: $0).frame(width: 60) } }
            HStack(spacing: 20) { ForEach(Array([g, old, nil].enumerated()), id: \.offset) { LockGlance(glance: $1, now: now).frame(width: 160, height: 72) } }
        }
        .padding(20).background(Color(white: 0.25)).environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: all)
        renderer.scale = 2
        let png = try XCTUnwrap(renderer.uiImage?.pngData())
        try FileManager.default.createDirectory(atPath: "/tmp/charge-shots", withIntermediateDirectories: true)
        try png.write(to: URL(fileURLWithPath: "/tmp/charge-shots/widgets.png"))
    }
}
