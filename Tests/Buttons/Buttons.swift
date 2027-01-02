import XCTest

/// Presses the app's buttons with its made-up data and checks what they do. Pictures land in /tmp/charge-shots.
final class Buttons: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = true }

    private func start(_ more: String...) {
        app.launchArguments = ["-demo", "YES"] + more
        app.launch()
    }
    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(atPath: "/tmp/charge-shots", withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/charge-shots/\(name).png"))
    }
    private func tab(_ name: String) { app.tabBars.buttons[name].tap() }
    private func text(_ s: String) -> XCUIElement { app.staticTexts[s].firstMatch }
    private func like(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }
    private func button(_ s: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", s)).firstMatch }
    private func sees(_ e: XCUIElement, _ what: String, line: UInt = #line) { XCTAssertTrue(e.waitForExistence(timeout: 4), "Missing: \(what)", line: line) }
    private func gone(_ e: XCUIElement, _ what: String, line: UInt = #line) { XCTAssertTrue(e.waitForNonExistence(timeout: 4), "Still there: \(what)", line: line) }
    /// Scrolls until it's clear of the tab bar
    private func reach(_ e: XCUIElement) {
        for _ in 0..<9 where !(e.exists && e.isHittable && e.frame.maxY < app.frame.height - 110) { app.swipeUp(velocity: 500) }
    }
    private func flip(_ name: String) { app.switches[name].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
    private func on(_ name: String) -> Bool { app.switches[name].firstMatch.value as? String == "1" }

    func testTabs() {
        start()
        for name in ["Week", "Better", "Progress", "Health"] {
            tab(name); sees(text(name), name)
            sleep(1); shot("tab-\(name)")
            app.swipeUp(); sleep(1); shot("tab-\(name)-lower")
            app.swipeUp(); app.swipeUp(); sleep(1); shot("tab-\(name)-end")
        }
        tab("Today"); sees(app.buttons["Settings"], "Settings button")
    }

    /// The first tap right after opening the app has to count
    func testFirstTap() {
        for i in 1...8 {
            start(); tab("Better")
            let there = button("Make my bed").waitForExistence(timeout: 4)
            if !there { shot("first-tap-\(i)") }
            XCTAssertTrue(there, "Try \(i): Better selected \(app.tabBars.buttons["Better"].isSelected), Today selected \(app.tabBars.buttons["Today"].isSelected)")
        }
    }

    func testBattery() {
        start("-energy", "59")
        let bar = app.descendants(matching: .any)["Energy"].firstMatch
        sees(bar, "battery")
        let top = bar.frame.minY
        func point(_ x: Double, _ y: Double = 0.5) -> XCUICoordinate { bar.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        point(0.5).press(forDuration: 0.05, thenDragTo: point(0.5, -1.2))
        sleep(1)
        XCTAssertEqual(bar.value as? String, "59 percent", "Scrolling from the battery changed the energy")
        shot("today-scrolled")
        app.swipeDown(); app.swipeDown(); sleep(1)
        point(0.57).press(forDuration: 0.1, thenDragTo: point(0.95)); sleep(1)
        XCTAssertGreaterThan(Int((bar.value as? String ?? "").prefix { $0.isNumber }) ?? 0, 85)
        XCTAssertEqual(bar.frame.minY, top, accuracy: 1, "The battery jumped while the text above it changed")
        shot("today-high")
        point(0.25).tap(); sleep(1)
        XCTAssertLessThan(Int((bar.value as? String ?? "").prefix { $0.isNumber }) ?? 99, 35)
        XCTAssertEqual(bar.frame.minY, top, accuracy: 1)
        shot("today-low")
        app.swipeUp(); sleep(1); shot("today-low-lower")
    }

    func testSettings() {
        start()
        app.buttons["Settings"].tap()
        sees(app.switches["Sunday"], "rest days")
        shot("settings")
        // The made-up data has one rest day, which can't be switched off
        let days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let last = days.first { on($0) } ?? "", other = days.first { !on($0) } ?? ""
        flip(last); XCTAssertTrue(on(last), "The last rest day went off")
        flip(other); XCTAssertTrue(on(other), "\(other) didn't go on")
        flip(last); XCTAssertFalse(on(last), "\(last) didn't go off")
        // The widget previews push this row below the initial Form viewport.
        let decrease = app.steppers.firstMatch.buttons.element(boundBy: 0)
        reach(decrease)
        sees(decrease, "Dumbbell weight control")
        decrease.tap()
        sees(like("Heaviest dumbbell: 9 lb"), "9 lb")
        reach(app.switches["Vibration"])
        for name in ["Sounds", "Vibration"] { let was = on(name); flip(name); XCTAssertNotEqual(on(name), was, name) }
        shot("settings-lower")
        app.swipeUp(); app.swipeUp(); sleep(1); shot("settings-end")
        for name in ["Add Google Calendar", "Add Google Health"] where like(name).exists && like(name).isHittable { like(name).tap() }
        app.buttons["Done"].firstMatch.tap()
        gone(app.switches["Vibration"], "settings")
    }

    func testBackgroundPicker() {
        start()
        app.buttons["Settings"].tap()
        button("Photo").tap()
        sees(app.buttons["Kobuk Valley snow"], "photo choice")
        app.buttons["Kobuk Valley snow"].tap(); sleep(1); shot("kobuk-settings")
        app.buttons["Done"].firstMatch.tap(); sleep(1); shot("kobuk")
    }

    func testReadingTimer() {
        start()
        button("Read").tap(); sees(app.buttons["Start"], "Start")
        app.buttons["Close"].tap(); gone(app.buttons["Start"], "timer")
        button("Read").tap(); app.buttons["Start"].tap()
        sees(app.buttons["Pause"], "Pause")
        app.buttons["Minimize timer"].tap()
        tab("Week")
        button("Open timer").tap()
        sees(app.buttons["Pause"], "still running")
        sleep(32)
        app.buttons["Close"].tap(); sees(app.alerts.firstMatch, "question before leaving")
        shot("timer-leave")
        app.alerts.buttons["Go back"].tap()
        sees(app.buttons["Resume"], "Resume"); shot("timer-paused")
        app.buttons["Save time"].tap()
        tab("Today")
        sees(like("Done"), "reading marked done")
        sleep(1); shot("today-read-done")
    }

    func testWorkout() {
        start("-energy", "50", "-open", "workout")
        sees(app.buttons["Finish set"], "Finish set"); sleep(1); shot("workout")
        app.steppers.firstMatch.buttons.element(boundBy: 1).tap()
        app.buttons["Finish set"].tap()
        sees(app.buttons["Skip rest"], "Skip rest"); shot("workout-rest")
        app.buttons["Close"].tap(); sees(app.alerts.firstMatch, "question before leaving"); app.alerts.buttons["Go back"].tap()
        app.buttons["Skip rest"].tap(); sees(app.buttons["Finish set"], "next set")
        app.buttons["Something hurts"].tap(); app.alerts.buttons["I'm fine, go back"].tap()
        for _ in 0..<20 where app.buttons["Finish set"].exists {
            app.buttons["Finish set"].tap()
            if app.buttons["Skip rest"].waitForExistence(timeout: 1.5) { app.buttons["Skip rest"].tap(); _ = app.buttons["Finish set"].waitForExistence(timeout: 2) }
        }
        sees(app.buttons["Just right"], "how it felt"); shot("workout-done")
        app.buttons["Just right"].tap()
        gone(app.buttons["Just right"], "workout")
        // Enough sets for a new level
        if app.buttons["Keep going"].waitForExistence(timeout: 3) { app.buttons["Keep going"].tap() }
        sees(app.buttons["Settings"], "Today again")
    }

    func testWorkoutHurts() {
        start("-energy", "50", "-open", "workout")
        app.buttons["Finish set"].tap()
        app.buttons["Something hurts"].tap(); app.alerts.buttons["End workout"].tap()
        sees(text("1 set logged."), "1 set logged")
        XCTAssertFalse(app.buttons["Easy"].exists, "Asked how a workout that hurt felt"); shot("workout-hurt")
        app.buttons["Save"].tap(); sees(app.buttons["Settings"], "Today again")
    }

    func testOutside() {
        start("-energy", "100")
        let walk = button("Walk"); reach(walk); walk.tap()
        sees(like("then log it here"), "walk page"); shot("outside")
        app.steppers.firstMatch.buttons.element(boundBy: 1).tap(); sees(like("21 minutes"), "21 minutes")
        app.textFields.element(boundBy: 0).tap(); app.typeText("120"); sleep(1); shot("outside-typing")
        app.buttons["Done"].firstMatch.tap()
        reach(app.buttons["Save"]); app.buttons["Save"].tap()
        gone(like("then log it here"), "walk page")
        tab("Progress")
        let row = like("120 calories"); reach(row); sees(row, "walk in Progress"); shot("progress-outside")
    }

    func testTodayOverview() {
        start("-energy", "100", "-now", "420")
        let progress = app.staticTexts["day-completion"]
        sees(progress, "Today's completion count")
        XCTAssertTrue(progress.label.hasPrefix("0 of "))
        let next = app.buttons["jump-to-next"]
        sees(next, "Next activity")
        XCTAssertTrue(next.label.contains("Read"))
        next.tap()
        XCTAssertTrue(button("Read").isHittable)
        let bag = button("Pack gym bag")
        reach(bag)
        bag.tap()
        XCTAssertTrue(progress.label.hasPrefix("1 of "))
        app.swipeDown()
        shot("today-progress")
    }

    func testTicksGiveXP() {
        start("-energy", "100")
        let bag = button("Pack gym bag"); reach(bag); bag.tap()
        tab("Progress"); sees(like("55 XP"), "10 more XP")
        tab("Today"); bag.tap()
        tab("Progress"); sees(like("45 XP"), "XP taken back")
    }

    func testWeekAdds() {
        start()
        tab("Week")
        app.buttons["Add"].tap(); sleep(1); shot("dock")
        app.buttons["Add to-do"].tap()
        let title = app.textFields["What is it?"]; sees(title, "to-do page")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        title.tap(); title.typeText("Water plants"); sleep(1); shot("todo-typing")
        app.buttons["Done"].firstMatch.tap()
        app.swipeUp()
        flip("Set a time"); flip("Homework"); sleep(1); shot("todo")
        app.buttons["Save"].tap()
        sees(button("Water plants"), "the new to-do"); sleep(1); shot("week-added")
        let row = button("Water plants"); reach(row); row.tap()
        sees(app.navigationBars["Edit"], "Edit")
        app.swipeUp(); app.swipeUp(); reach(app.buttons["Delete"]); app.buttons["Delete"].tap()
        gone(button("Water plants"), "the deleted to-do")
        sees(app.buttons["Undo"], "Undo"); shot("undo"); app.buttons["Undo"].tap()
        sees(button("Water plants"), "the to-do brought back")

        app.swipeDown(); app.swipeDown()
        app.buttons["Add"].tap(); app.buttons["Add event"].tap()
        let name = app.textFields["What's happening?"]; sees(name, "event page")
        name.tap(); name.typeText("Concert"); app.buttons["Done"].firstMatch.tap()
        flip("All day"); gone(app.staticTexts["Starts"], "times of an all day event"); flip("All day")
        app.buttons["Save"].tap()
        sees(button("Concert"), "the new event"); sleep(1); shot("week-event")
        tab("Today"); let there = like("Concert"); reach(there); sees(there, "event in Today"); shot("today-event")
    }

    func testTaskCancel() {
        start()
        tab("Week"); app.buttons["Add"].tap(); app.buttons["Add task"].tap()
        sees(app.navigationBars["New task"], "New task"); app.buttons["Cancel"].tap()
    }

    func testWeekMove() {
        start("-energy", "15")
        tab("Week")
        let row = button("Laundry"); reach(row)
        row.press(forDuration: 1.2)
        let today = app.buttons["Move to today"]; sees(today, "menu"); sleep(1); shot("week-menu"); today.tap()
        sleep(1)
        tab("Today"); let there = button("Laundry"); reach(there); sees(there, "Laundry on today, also at 15%")
    }

    func testDayAndCalendar() {
        start()
        tab("Week")
        text("27").exists ? text("27").tap() : app.otherElements.matching(NSPredicate(format: "label BEGINSWITH 'Today, '")).firstMatch.tap()
        sees(app.buttons["Close"], "day page"); sleep(1); shot("day")
        app.swipeUp(); sleep(1); shot("day-lower")
        let hour = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add an event at 2:00'")).firstMatch
        reach(hour); hour.tap(); sees(app.navigationBars["New event"], "event from an hour"); app.buttons["Cancel"].tap()
        for _ in 0..<4 where !app.buttons["Close"].isHittable { app.swipeDown() }
        app.buttons["Close"].tap(); sees(app.buttons["Calendar"], "Week again"); sleep(1)

        app.buttons["Calendar"].tap(); sees(app.buttons["Next month"], "calendar"); sleep(1)
        let before = Date().formatted(.dateTime.month(.wide).year())
        app.buttons["Next month"].tap(); gone(text(before), before)
        app.buttons["Previous month"].tap(); sees(text(before), before)
        for _ in 0..<2 { app.buttons["Next month"].tap(); sleep(1) }
        let school = app.buttons.matching(NSPredicate(format: "label CONTAINS ', school'")).firstMatch
        sees(school, "a school day"); shot("calendar-later"); school.tap()
        let late = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Late start'")).firstMatch
        sees(late, "late start"); sleep(1); shot("school-day")
        late.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); sleep(1)
        XCTAssertEqual(late.value as? String, "1"); shot("school-day-late")
        app.buttons["Close"].tap(); sees(app.buttons["Calendar"], "Week again")
        sleep(1); app.buttons["Calendar"].tap(); sees(app.buttons["Next month"], "calendar again"); sleep(1)
        button("Dentist").tap(); sees(app.buttons["Close"], "Dentist's day"); sleep(1); shot("dentist")
    }

    func testHealth() {
        start()
        tab("Health")
        let row = button("Heart rate"); reach(row); sees(row, "heart rate"); row.tap()
        sees(app.buttons["Week"].firstMatch, "trend"); sleep(1); shot("trend")
        app.segmentedControls.buttons["Week"].tap(); sleep(1); shot("trend-week")
        app.buttons["Close"].tap(); gone(app.segmentedControls.firstMatch, "trend")
    }

    func testBetter() {
        start()
        tab("Better")
        let bed = button("Make my bed"); sees(bed, "habit")
        sees(text("1 of 3"), "1 of 3"); bed.tap(); sees(text("0 of 3"), "0 of 3"); bed.tap(); sees(text("1 of 3"), "1 of 3 again")
        let add = app.textFields.element(boundBy: 0); add.tap(); add.typeText("Drink water\n")
        sees(button("Drink water"), "new habit")
        button("Drink water").press(forDuration: 1.2); app.buttons["Rename"].tap()
        let name = app.alerts.textFields.firstMatch; sees(name, "rename question"); name.typeText(" daily"); shot("rename")
        app.alerts.buttons["Save"].tap(); sees(button("Drink water daily"), "new name")
        button("Drink water").press(forDuration: 1.2); app.buttons["Delete"].tap(); gone(button("Drink water"), "deleted habit")
        let plus = button("Add one to"); reach(plus); plus.tap(); sees(like("34 of 50"), "goal went up")
        app.buttons["Add a goal"].tap()
        let goal = app.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Goal'")).firstMatch
        sees(goal, "goal page"); goal.tap(); goal.typeText("Read books"); sleep(1); shot("goal")
        app.buttons["Save"].tap(); sees(like("Read books"), "new goal")
        let answer = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'Write a line or two'")).firstMatch
        reach(answer); answer.tap(); app.typeText("Good practice"); sleep(1); shot("journal-typing")
        app.buttons["Done"].firstMatch.tap(); sleep(1)
        reach(app.buttons["Save today"])
        let great = app.buttons["Great"]; if great.isHittable { great.tap(); XCTAssertTrue(great.isSelected, "Great") }
        app.buttons["Save today"].tap(); sees(app.buttons["Update"], "journal saved"); sleep(1); shot("journal-saved")
        reach(app.buttons["Show all 4"]); app.buttons["Show all 4"].tap(); sees(like("Tired all day"), "the oldest entry"); shot("journal-all")
    }

    func testNowAndCatchUp() {
        start("-energy", "72", "-now", "965")
        let late = app.buttons["Catch up"]; sees(late, "Catch up"); reach(late)
        sees(text("Now"), "what's on now"); shot("behind")
        late.tap(); gone(late, "Catch up after using it"); sleep(1); shot("caught-up")
        app.swipeUp(); sleep(1); shot("caught-up-lower")
    }

    func testTypeToAdd() {
        start("-energy", "100", "-now", "600")
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Add something'")).firstMatch; reach(field); field.tap()
        field.typeText("Haircut today 4pm")
        sees(text("Haircut"), "what it understood"); sees(like("Event, today, 4:00"), "day and time"); sleep(1); shot("typing")
        app.buttons["Add"].firstMatch.tap()
        sees(app.buttons["Undo"], "Undo"); sleep(1); shot("typed")
        let row = button("Haircut"); reach(row); row.tap(); sees(app.navigationBars["Edit event"], "event page"); app.buttons["Cancel"].tap()
        let bag = button("Pack gym bag"); reach(bag); bag.press(forDuration: 1.2)
        sees(app.buttons["Move to tomorrow"], "menu in Today"); shot("today-menu"); app.buttons["Move to tomorrow"].tap()
        gone(button("Pack gym bag"), "the moved to-do"); app.buttons["Undo"].tap(); sees(button("Pack gym bag"), "the to-do back on today")
        button("Pack gym bag").press(forDuration: 1.2); app.buttons["Edit"].tap(); sees(app.navigationBars["Edit"], "Edit")
    }

    func testVoice() {
        start("-say", "Schedule a trip to the mall with a friend on Monday from 4 to 5 pm")
        tab("Week"); app.buttons["Say an event"].tap()
        sees(app.textFields["What's happening?"], "what it understood")
        XCTAssertEqual(app.textFields["What's happening?"].value as? String, "Trip to the mall with a friend")
        sleep(1); shot("voice")
        app.buttons["Save"].firstMatch.tap(); gone(app.textFields["What's happening?"], "the page")
        sees(button("Trip to the mall"), "the event in Week"); sleep(1); shot("voice-saved")
    }

    func testVoiceListening() {
        start("-tab", "1", "-open", "voice")
        sees(like("mall trip on Monday"), "the example"); sleep(1); shot("listening"); app.buttons["Cancel"].tap()
        sees(app.buttons["Say an event"], "Week again"); shot("week-top")
    }

    func testLevelUp() {
        start("-energy", "100", "-xp", "695")
        let bag = button("Pack gym bag"); reach(bag); bag.tap()
        let go = app.buttons["Keep going"]; sees(go, "the new level"); sleep(2); shot("level-up"); go.tap()
        gone(go, "the new level"); tab("Progress"); sees(like("day streak"), "the streak"); sleep(1); shot("streak")
    }

    /// Says yes to whatever iOS asks
    private func allow() {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<3 {
            guard system.alerts.firstMatch.waitForExistence(timeout: 4) else { return }
            let yes = system.alerts.buttons.matching(NSPredicate(format: "label IN {'Allow', 'OK', 'Allow Full Access'}")).firstMatch
            if yes.exists { yes.tap() }
            sleep(1)
        }
    }
    private func said(_ name: String) {
        let field = app.textFields["What's happening?"]
        let there = field.waitForExistence(timeout: 25)
        shot("robot-\(name)")
        XCTAssertTrue(there, "\(name): " + app.staticTexts.allElementsBoundByIndex.suffix(4).map(\.label).joined(separator: " | "))
        guard there else { return }
        print("HEARD \(name): \(like("You said").label)")
        let words = like("You said").label
        XCTAssertTrue(words.lowercased().contains("trip") && words.contains("Wednesday"), "\(name): \(words)")
        // The clear voice has to be right to the letter
        if name == "Samantha" { XCTAssertEqual(field.value as? String, "Mall trip with a friend", words) }
        let day = Calendar.current.nextDate(after: Date(), matching: DateComponents(weekday: 4), matchingPolicy: .nextTime)!
        XCTAssertTrue(like(day.formatted(.dateTime.month(.abbreviated).day())).exists, "\(name): day")
        XCTAssertTrue(app.buttons["4:00 PM"].exists || like("4:00").exists, "\(name): start")
        XCTAssertTrue(like("5:00").exists, "\(name): end")
    }
    /// These need the "A robot voice" step, so they only run when picked
    func testRobotFiles() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: "/tmp/robot-Fred.wav"))
        // Fred is so old that half his words are heard wrong from a file, so he only plays out loud below
        for voice in ["Samantha", "Daniel"] {
            start("-real", "YES", "-hear", "/tmp/robot-\(voice).wav")
            tab("Week"); app.buttons["Say an event"].tap(); allow()
            said(voice)
        }
    }
    func testRobotOutLoud() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: "/tmp/robot-Fred.wav"))
        start("-real", "YES")
        tab("Week"); app.buttons["Say an event"].tap(); allow()
        FileManager.default.createFile(atPath: "/tmp/charge-listen", contents: nil)
        sleep(2); shot("robot-listening")
        said("out-loud")
        guard app.buttons["Save to Calendar"].exists || app.buttons["Save"].exists else { return }
        app.buttons["Save"].firstMatch.tap(); allow(); shot("robot-saved")
    }
    /// The iPhone's real calendar, with the words given
    func testRobotCalendar() {
        start("-real", "YES", "-say", "Mall trip with a friend tomorrow from 4 to 5 PM")
        tab("Week"); app.buttons["Say an event"].tap()
        sees(app.textFields["What's happening?"], "what it understood")
        app.buttons["Save"].firstMatch.tap(); allow()
        shot("calendar-saved")
        sees(button("Mall trip with a friend"), "the calendar's event in Week")
        // It has to come back from the calendar itself, not from the app
        start("-real", "YES", "-say", "Chess club tomorrow at 6 PM"); tab("Week")
        sees(button("Mall trip with a friend"), "the calendar's event after a new start")
        app.buttons["Say an event"].tap(); sees(app.textFields["What's happening?"], "what it understood")
        app.buttons["Save"].firstMatch.tap(); sees(like("Chess club is in your calendar"), "saved to the iPhone's Calendar"); shot("calendar-undo")
        app.buttons["Undo"].tap(); gone(button("Chess club"), "the event taken back")
    }

    func testMoveBackAndMascot() {
        for e in ["15", "59", "100"] { start("-energy", e); sleep(2); shot("mascot-\(e)") }
        start("-energy", "59", "-now", "420"); tab("Week")
        let back = app.buttons["Move back 30 min"].firstMatch
        sees(back, "Move back"); shot("move-back-1"); back.tap()
        sees(like("moved back 30 minutes"), "the note"); shot("move-back-2")
        tab("Today"); app.swipeUp(); sleep(1); shot("move-back-3")
    }

    /// Puts Charge on the Home Screen the way a person does. Takes a picture at every step, since iOS names its buttons differently every year.
    func testWidgetOnHomeScreen() {
        start("-energy", "59"); sleep(2)
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.press(.home); sleep(2)
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.5); sleep(1)
        shot("widget-1-hold")
        if board.buttons["Edit"].firstMatch.waitForExistence(timeout: 4) { board.buttons["Edit"].firstMatch.tap(); sleep(1) }
        let add = board.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'widget'")).firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 4), "No Add Widget button"); if add.exists { add.tap() }
        sleep(2)
        let search = board.searchFields.firstMatch
        if search.waitForExistence(timeout: 4) { search.tap(); search.typeText("Charge"); sleep(2) }
        shot("widget-2-search")
        let ours = board.cells.matching(NSPredicate(format: "label CONTAINS 'Charge'")).firstMatch
        let found = ours.waitForExistence(timeout: 4) ? ours : board.staticTexts["Charge"].firstMatch
        XCTAssertTrue(found.exists, "Charge has no widgets in the gallery"); if found.exists { found.tap() }
        sleep(2); shot("widget-3-small")
        board.swipeLeft(); sleep(2); shot("widget-4-medium")
        let put = board.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Add Widget'")).firstMatch
        if put.exists { put.tap(); sleep(2) }
        XCUIDevice.shared.press(.home); sleep(3)
        shot("widget-5-home")
    }
}
