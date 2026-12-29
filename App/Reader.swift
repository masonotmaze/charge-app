import Foundation

/// Finds the day and the times in a short sentence, typed or spoken: "schedule a mall trip on Monday from 4 to 5 pm".
/// Only rules, no AI, so it works the same on every iPhone and never leaves it.
struct Reader: Equatable {
    var title = ""
    /// Counted like everywhere in the app. Nil when no day was named.
    var day: Int?
    /// Minutes after midnight
    var start: Int?
    var end: Int?
    /// "for 20 minutes"
    var length: Int?
    /// "essay due Friday": the day is when it has to be done
    var due = false

    /// `today` and `now` (minutes after midnight) decide what "Monday" and "at 4" mean.
    /// `weekday` is today's, 1 is Sunday.
    init(_ sentence: String, today: Int, weekday: Int, now: Int, year: Int, dayOf: (Int, Int, Int) -> Int?) {
        guard !sentence.allSatisfy(\.isWhitespace) else { return }
        var text = Text(sentence)

        // Days
        if let m = text.take(#"\b(?:the )?day after tomorrow\b"#) { _ = m; day = today + 2 }
        else if text.take(#"\b(?:tomorrow|tmrw|tmr)\b"#) != nil { day = today + 1 }
        else if text.take(#"\btoday\b"#) != nil { day = today }
        else if let m = text.take(#"\bin (\#(Self.number)) (days?|weeks?)\b"#), let n = Self.value(m[1]) { day = today + n * (m[2].hasPrefix("week") ? 7 : 1) }
        else if let m = text.take(#"\b(?:on )?(?:the )?(\#(Self.months))\.? (?:the )?(\d{1,2})(?:st|nd|rd|th)?\b(?!:)"#) { day = Self.date(m[1], m[2], today, year, dayOf) }
        else if let m = text.take(#"\b(?:on )?(?:the )?(\d{1,2})(?:st|nd|rd|th)? (?:of )?(\#(Self.months))\b"#) { day = Self.date(m[2], m[1], today, year, dayOf) }
        else if let m = text.take(#"\b(?:on )?the (\d{1,2})(?:st|nd|rd|th)\b(?! (?:grade|floor|period|time|place|day|week|round|game|class|chapter))"#), let n = Int(m[1]) {
            // "the 5th" is the next one there is
            day = (0..<24).compactMap { dayOf(year + $0 / 12, $0 % 12 + 1, n) }.first { $0 >= today }
        }
        var named: Int?, next = false
        // The last one counts, for when you correct yourself
        while let m = text.take(#"\b(?:on |this |coming )*(next )?(\#(Self.weekdays))s?\b\.?"#) {
            named = Self.weekday(m[2]); next = !m[1].isEmpty
        }

        // Times
        let night = text.take(#"\btonight\b"#) != nil
        if night, day == nil { day = today }
        // Nobody has dinner at 8 in the morning
        var late = night || text.string.range(of: #"\b(?:dinner|supper|movies?|party)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        if text.take(#"\b(?:in the )?morning\b"#) != nil { late = false; _ = readTimes(&text, half: "am") }
        else if text.take(#"\b(?:in the |this )?(?:afternoon|evening)\b"#) != nil { late = true; _ = readTimes(&text, half: "pm") }
        else { _ = readTimes(&text, half: late ? "pm" : nil) }
        if let m = text.take(#"\bfor (?:about )?(half an|an|a|\d+(?:\.\d+)?|\#(Self.number)) ?(hours?|hrs?|h|minutes?|mins?)( and a half)?\b"#) {
            let n = m[1] == "half an" ? 0.5 : Double(m[1]) ?? Self.value(m[1]).map(Double.init) ?? 1
            length = Int((m[2].hasPrefix("h") ? (n + (m[3].isEmpty ? 0 : 0.5)) * 60 : n).rounded())
        }
        if let start, end == nil, let length { end = min(24 * 60 - 1, start + length) }

        // "Monday January 18" is the 18th, not the Monday before it
        if let named, day == nil {
            var ahead = (named - weekday + 7) % 7
            // Said on a Monday, "Monday" is today only while that time is still to come
            if ahead == 0, !next, (start ?? 24 * 60) <= now || start == nil { ahead = 7 }
            if next {
                // The one in the next week, which starts on Monday
                let left = (8 - (weekday + 5) % 7 - 1)
                ahead = left + (named + 5) % 7
            }
            day = today + ahead
        }
        // A time that is already over today means tomorrow
        if day == nil, let start { day = start > now ? today : today + 1 }
        if day != nil, text.take(#"\bdue(?: on| by)?\b"#) != nil { due = true }
        title = Self.clean(text.string)
    }

    // MARK: Times

    private mutating func readTimes(_ text: inout Text, half: String?) -> Bool {
        let hour = #"(\d{1,2}|\#(Self.number))"#, minute = #"(?:[:.](\d{2})| (15|30|45|fifteen|thirty|forty[ -]five))?"#
        let mark = #"(?: ?([ap])\.? ?m\b\.?)?"#, clock = hour + minute + mark
        var found = false
        // The last one counts
        while let m = text.take(#"\b((?:from |at |between |or )*)"# + clock + #" ?(?:-|–|—|to|until|till|and) ?"# + clock + #"(?: ?o'?clock)?(?![\w:])(\s*[.,!?]?\s+$)?"#, where: { m in
            // "Read 5 to 10 pages" isn't a time either
            Self.hour(m[2]) != nil && Self.hour(m[6]) != nil && (!m[1].isEmpty || !m[5].isEmpty || !m[9].isEmpty || m[0].contains(":") || !m[10].isEmpty)
        }) {
            guard let a = Self.hour(m[2]), let b = Self.hour(m[6]) else { break }
            let from = a * 60 + Self.minute(m[3] + m[4]), to = b * 60 + Self.minute(m[7] + m[8])
            (start, end) = Self.span(from, m[5], to, m[9], half)
            found = true
        }
        while let m = text.take(#"\b(?:at |around |by |or )*(noon|midday|midnight)\b"#) {
            if !found { start = m[1] == "midnight" ? 0 : 12 * 60; found = true }
        }
        // One time needs "at", am or pm, or minutes. "Read 5 chapters" isn't a time.
        while let m = text.take(#"\b((?:at |around |or )*)"# + clock + #"( ?o'?clock)?(?![\w:])"#, where: { m in
            Self.hour(m[2]) != nil && (m[1].contains("at ") || m[1].contains("around ") || !m[5].isEmpty || !m[6].isEmpty || m[0].contains(":"))
        }) {
            guard let h = Self.hour(m[2]) else { break }
            if !found { start = Self.settle(h * 60 + Self.minute(m[3] + m[4]), m[5].isEmpty ? half : m[5] + "m") }
            found = true
        }
        return found
    }

    /// 1 to 7 without am or pm is in the afternoon, 8 to 11 in the morning
    private static func settle(_ time: Int, _ half: String?) -> Int {
        if time >= 13 * 60 || time < 60 { return time }
        let base = time % (12 * 60)
        switch half {
        case "am": return base
        case "pm": return base + 12 * 60
        default: return base < 8 * 60 ? base + 12 * 60 : time
        }
    }
    /// Only one of the two times has to say am or pm. The other takes the half of the day that keeps it shortest.
    private static func span(_ a: Int, _ ha: String, _ b: Int, _ hb: String, _ half: String?) -> (Int, Int?) {
        func both(_ t: Int, _ h: String) -> [Int] {
            if t >= 13 * 60 || t < 60 { return [t] }
            return h.isEmpty ? [t % 720, t % 720 + 720] : [settle(t, h + "m")]
        }
        let starts = ha.isEmpty && hb.isEmpty ? [settle(a, half)] : both(a, ha)
        let pairs = starts.flatMap { s in both(b, hb).filter { $0 > s }.map { (s, $0) } }
        guard let best = pairs.min(by: { $0.1 - $0.0 < $1.1 - $1.0 }) else { return (starts[0], nil) }
        return (best.0, best.1)
    }

    // MARK: Words

    private static let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
    private static let number = #"(?:\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)"#
    private static let weekdays = "sunday|monday|tuesday|wednesday|thursday|friday|saturday|mon|tues|tue|thurs|thur|thu|fri|(?:sun|sat|wed)(?= *(?:$|[.,\\d]|at |from |noon|for ))"
    private static let months = "january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec"

    private static func value(_ s: String) -> Int? { Int(s) ?? words.firstIndex(of: s).map { $0 + 1 } }
    private static func hour(_ s: String) -> Int? { value(s).flatMap { $0 < 24 ? $0 : nil } }
    private static func minute(_ s: String) -> Int {
        switch s { case "": return 0; case "fifteen": return 15; case "thirty": return 30; default: return s.hasPrefix("forty") ? 45 : min(59, Int(s) ?? 0) }
    }
    private static func weekday(_ s: String) -> Int { (["sun", "mon", "tue", "wed", "thu", "fri", "sat"].firstIndex(of: String(s.prefix(3))) ?? 0) + 1 }
    /// A date that is already over means next year's
    private static func date(_ month: String, _ day: String, _ today: Int, _ year: Int, _ dayOf: (Int, Int, Int) -> Int?) -> Int? {
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let m = names.firstIndex(of: String(month.prefix(3))), let d = Int(day), let this = dayOf(year, m + 1, d) else { return nil }
        return this >= today ? this : dayOf(year + 1, m + 1, d)
    }

    private static func clean(_ s: String) -> String {
        var t = Text(s)
        while t.take(#"^\s*(?:okay|ok|hey|so|please|can you|could you|i want to|i need to|i have|schedule|add|create|make|put in|put|book|plan|set up|remind me to|uh+|um+|er+)\b[,.]?"#) != nil {}
        while t.take(#"\b(?:uh+|um+)\b[,.]?"#) != nil {}
        while t.take(#"^\s*(?:an?|the|my)\s+(?=\S)"#) != nil {}
        while t.take(#"(?:\s|^)(?:on|at|from|for|or|and|to|in|by|this|next)\s*$"#) != nil {}
        let trimmed = t.string.replacingOccurrences(of: #"\s+([,.!?])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-–"))
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
    }

    /// A sentence that gives up the parts that were understood
    private struct Text {
        var string: String
        /// Always ends in a space, so a pattern can tell that it reached the end
        init(_ s: String) { string = (s + " ").replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\n", with: " ") }
        /// Cuts out the first match that passes and returns its groups in lowercase, "" for the ones that didn't take part
        mutating func take(_ pattern: String, where fits: ([String]) -> Bool = { _ in true }) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
            for m in regex.matches(in: string, range: NSRange(string.startIndex..., in: string)) {
                let groups = (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: string).map { string[$0].lowercased() } ?? "" }
                guard fits(groups), let r = Range(m.range, in: string) else { continue }
                string.replaceSubrange(r, with: " ")
                string = string.replacingOccurrences(of: "  ", with: " ")
                return groups
            }
            return nil
        }
    }
}
