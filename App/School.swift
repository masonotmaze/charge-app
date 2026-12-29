import Foundation

/// Toronto District School Board, secondary schools, 2026-27.
/// From the board's key dates: https://www.tdsb.on.ca/About-Us/School-Year-Calendar
/// Add the next year's dates here when the board publishes them.
enum School {
    static let starts = 9 * 60, ends = 15 * 60 + 15
    /// Late start days are marked by hand on the day's page
    static let lateStart = 9 * 60 + 55
    static let lunch = (start: 11 * 60 + 45, end: 12 * 60 + 35)

    enum Status: Equatable { case school, off(String), weekend, unknown }

    private static func day(_ y: Int, _ m: Int, _ d: Int) -> Int {
        Day.index(Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: m, day: d, hour: 12)) ?? Date())
    }
    private static let year = day(2026, 9, 8)...day(2027, 6, 28)
    static let lastDay = year.upperBound
    private static let breaks: [(ClosedRange<Int>, String)] = [
        (day(2026, 10, 12)...day(2026, 10, 12), "Thanksgiving"),
        (day(2026, 11, 20)...day(2026, 11, 20), "PA day"),
        (day(2026, 12, 21)...day(2027, 1, 1), "Winter break"),
        (day(2027, 2, 2)...day(2027, 2, 2), "PA day"),
        (day(2027, 2, 12)...day(2027, 2, 12), "PA day"),
        (day(2027, 2, 15)...day(2027, 2, 15), "Family Day"),
        (day(2027, 3, 15)...day(2027, 3, 19), "March break"),
        (day(2027, 3, 26)...day(2027, 3, 26), "Good Friday"),
        (day(2027, 3, 29)...day(2027, 3, 29), "Easter Monday"),
        (day(2027, 5, 24)...day(2027, 5, 24), "Victoria Day"),
    ]
    static func on(_ d: Int) -> Status {
        guard year.contains(d) else { return .unknown }
        if [1, 7].contains(Day.weekday(d)) { return .weekend }
        if let b = breaks.first(where: { $0.0.contains(d) }) { return .off(b.1) }
        return .school
    }
}
