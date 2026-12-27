import XCTest
@testable import Charge

/// The planning rules, without the screen
@MainActor
final class Rules: XCTestCase {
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
}
