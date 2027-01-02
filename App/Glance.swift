import SwiftUI
import Security

// The part of the day the widgets show. The app writes it, the widgets read it, and both are built from this file.

struct Glance: Codable, Equatable {
    struct Item: Codable, Equatable {
        var title: String
        /// "4:00", "All day" or "Any time"
        var when: String
        /// Minutes after midnight. No start means it has no time.
        var start: Int?
        var end: Int
        /// "20 min" or "until 6:30"
        var side: String
    }
    /// The start of the day it's about
    var day: Date
    var energy: Int
    var done: Int
    var total: Int
    /// All the time in the day's plan, like "1 h 20 min"
    var length: String
    /// What isn't done yet, in order
    var items: [Item]
    var theme: String

    func isToday(_ now: Date) -> Bool { Calendar.current.isDate(day, inSameDayAs: now) }
    var completedFraction: Double { total > 0 ? min(1, max(0, Double(done) / Double(total))) : 0 }
    var completionText: String { total > 0 ? "\(done) of \(total) done" : "No tasks planned" }
    /// What isn't over yet
    func ahead(_ now: Date) -> [Item] {
        let m = Self.minute(now)
        return items.filter { $0.start == nil || $0.end > m }
    }
    static func minute(_ d: Date) -> Int { Calendar.current.component(.hour, from: d) * 60 + Calendar.current.component(.minute, from: d) }

    /// For the widget gallery, before there is a day to show
    static let example = Glance(day: Calendar.current.startOfDay(for: Date()), energy: 59, done: 1, total: 4, length: "1 h 20 min", items: [
        Item(title: "Workout", when: "4:00", start: nil, end: 0, side: "10 min"),
        Item(title: "Dentist", when: "5:00", start: nil, end: 0, side: "until 5:45"),
        Item(title: "Homework", when: "8:00", start: nil, end: 0, side: "20 min"),
    ], theme: Theme.mountains.rawValue)
}

enum Theme: String, CaseIterable {
    case mountains, winter, beach, mall, home
    var name: String { rawValue.capitalized }
}

// MARK: - From the app to the widgets

/// The widgets are a program of their own and can't open the app's files. What they may share depends on how the app
/// was signed, so this uses an app group if the signature has one, and the keychain as well.
extension Glance {
    private static let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "charge.glance", kSecAttrAccount: "today"]

    func save() {
        guard let raw = try? JSONEncoder().encode(self) else { return }
        if let folder = Self.folder { try? raw.write(to: folder.appending(path: "glance.json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        // Readable on the Lock Screen too, and never copied to another device
        let new: [CFString: Any] = [kSecValueData: raw, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(Self.query as CFDictionary, new as CFDictionary) == errSecItemNotFound {
            SecItemAdd(Self.query.merging(new) { $1 } as CFDictionary, nil)
        }
    }
    static func load() -> Glance? {
        if let folder, let raw = try? Data(contentsOf: folder.appending(path: "glance.json")), let g = try? JSONDecoder().decode(Glance.self, from: raw) { return g }
        var found: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &found) == errSecSuccess,
              let raw = found as? Data else { return nil }
        return try? JSONDecoder().decode(Glance.self, from: raw)
    }

    private static let folder: URL? = groups.lazy.compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }.first
    /// The app groups in the profile it was signed with. The simulator has no profile and uses the last one.
    private static var groups: [String] {
        var list: [String] = []
        // The widgets sit in Charge.app/PlugIns/ChargeWidgets.appex, and a signer may leave the profile only in the app
        let here = Bundle.main.bundleURL
        for place in [here, here.deletingLastPathComponent().deletingLastPathComponent()] {
            guard let raw = try? Data(contentsOf: place.appending(path: "embedded.mobileprovision")),
                  let from = raw.range(of: Data("<?xml".utf8)), let to = raw.range(of: Data("</plist>".utf8), in: from.lowerBound..<raw.endIndex),
                  let plist = try? PropertyListSerialization.propertyList(from: raw.subdata(in: from.lowerBound..<to.upperBound), format: nil) as? [String: Any],
                  let rights = plist["Entitlements"] as? [String: Any] else { continue }
            list += rights["com.apple.security.application-groups"] as? [String] ?? []
        }
        return list + ["group.com.bhoupjl.lxowshbsia"]
    }
}

// MARK: - How the widgets look

/// The picture behind a Home Screen widget, dark enough to read on
struct ThemeArt: View {
    var theme: String
    var body: some View {
        Color.black
            .overlay { Image((Theme(rawValue: theme) ?? .mountains).rawValue).resizable().scaledToFill() }
            // The bright pictures need more of it
            .overlay { LinearGradient(colors: [Ink.dark.opacity(theme == "mall" ? 0.68 : theme == "beach" || theme == "home" ? 0.54 : 0.45), Ink.dark.opacity(0.82)], startPoint: .top, endPoint: .bottom) }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// Charge's mascot: a mountain that fills up like the battery. Its eyes open as it does.
struct Mascot: View {
    var energy: Double

    private static func shape(_ points: [(Double, Double)]) -> Path {
        var p = Path()
        p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        p.closeSubpath()
        return p
    }
    private static let outline = shape([(40, 340), (128, 196), (150, 208), (214, 72), (262, 150), (280, 142), (364, 340)])
    private static let shade = shape([(214, 72), (262, 150), (280, 142), (364, 340), (222, 340), (204, 270), (226, 210), (200, 150)])
    private static let line = Color(red: 0.957, green: 0.945, blue: 0.894)

    private var eyes: Path {
        let wide: Double, high: Double
        switch energy {
        case ..<30: (wide, high) = (26, 7)
        case ..<59: (wide, high) = (13, 14 + (energy - 30) / 29 * 10)
        default: (wide, high) = (13.5, 24 + (energy - 59) / 41 * 14)
        }
        let middle = energy < 30 ? 253.5 : 248 - (high - 24) * 0.2
        var p = Path()
        for x in [172.0, 240.0] {
            p.addRoundedRect(in: CGRect(x: x - wide / 2, y: middle - high / 2, width: wide, height: high), cornerSize: CGSize(width: min(wide, high) / 2, height: min(wide, high) / 2))
        }
        return p
    }
    var body: some View {
        Canvas { context, size in
            // The drawing without its empty edges
            let scale = size.width / 336
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -34, y: -66)
            context.fill(Self.outline, with: .color(Color(red: 0.11, green: 0.149, blue: 0.169)))
            let filled = CGRect(x: 0, y: 340 - 268 * energy / 100, width: 400, height: 268)
            var inside = context
            inside.clip(to: Self.outline)
            inside.fill(Path(filled), with: .color(energyColor(energy)))
            inside.fill(Self.shade, with: .color(Color(red: 0.047, green: 0.078, blue: 0.086).opacity(0.2)))
            context.stroke(Self.outline, with: .color(Self.line), style: StrokeStyle(lineWidth: 9, lineJoin: .round))
            // Light on the empty part, dark on the full part, so they show wherever the edge is
            context.fill(eyes, with: .color(Self.line))
            var over = context
            over.clip(to: Path(filled))
            over.fill(eyes, with: .color(Color(red: 0.106, green: 0.165, blue: 0.141)))
        }
        .aspectRatio(336.0 / 280, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private struct SmallBattery: View {
    var energy: Int
    var body: some View {
        HStack(spacing: 4) {
            GeometryReader { g in
                RoundedRectangle(cornerRadius: 5).fill(energyColor(Double(energy))).frame(width: g.size.width * Double(min(100, max(0, energy))) / 100)
            }
            .padding(2)
            .background { RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.46), lineWidth: 1) }
            Capsule().fill(.white.opacity(0.55)).frame(width: 3, height: 8)
        }
        .frame(height: 18)
        .accessibilityHidden(true)
    }
}

private struct Percent: View {
    var energy: Int
    var size: Double
    var body: some View {
        // Three digits are smaller, so the mountain keeps its place
        let size = energy > 99 ? size * 0.8 : size
        HStack(alignment: .bottom, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(verbatim: "\(energy)").font(.display(size, .medium)).contentTransition(.numericText(value: Double(energy)))
                Text(verbatim: "%").font(.display(size * 0.44, .medium))
            }
            .foregroundStyle(energyColor(Double(energy)))
            .fixedSize()
            Spacer(minLength: 0)
            Mascot(energy: Double(energy)).frame(maxWidth: 52)
                // Level with the bottom of the digits
                .padding(.bottom, size * 0.2)
        }
        .lineLimit(1)
        .frame(height: 44)
        .accessibilityElement(children: .ignore).accessibilityLabel("Battery \(energy) percent")
    }
}

/// "in 25 min" in the last hour before it starts, then "now"
private func soon(_ item: Glance.Item, _ now: Date) -> String? {
    guard let start = item.start else { return nil }
    let wait = start - Glance.minute(now)
    return wait <= 0 ? "now" : wait <= 60 ? "in \(wait) min" : nil
}

struct SmallGlance: View {
    var glance: Glance?
    var now: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let glance, glance.isToday(now) {
                let next = glance.ahead(now).first
                Percent(energy: glance.energy, size: 44)
                Spacer(minLength: 6)
                SmallBattery(energy: glance.energy)
                Spacer(minLength: 6)
                Text(next.map { "NEXT · " + (soon($0, now) ?? $0.when) } ?? "PLAN PROGRESS")
                    .font(.display(11, .semibold)).foregroundStyle(energyColor(Double(glance.energy)))
                Text(next?.title ?? (glance.total == 0 ? "No tasks planned" : glance.done == glance.total ? "All done" : "Nothing upcoming"))
                    .font(.display(16)).lineLimit(2).minimumScaleFactor(0.78)
                if next == nil && glance.total > 0 {
                    Text(glance.completionText).font(.display(11, .medium)).foregroundStyle(Ink.soft)
                }
            } else {
                SetBattery(known: glance != nil)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct MediumGlance: View {
    var glance: Glance?
    var now: Date
    var body: some View {
        if let glance, glance.isToday(now) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).font(.display(12, .medium))
                    Spacer(minLength: 4)
                    Percent(energy: glance.energy, size: 40)
                    Spacer(minLength: 4)
                    SmallBattery(energy: glance.energy)
                    Text(glance.completionText).font(.display(11, .medium)).foregroundStyle(Ink.soft)
                        .lineLimit(1).minimumScaleFactor(0.75).padding(.top, 4)
                }
                .frame(width: 118)
                day(glance)
            }
            .lineLimit(1)
            .foregroundStyle(.white)
        } else {
            SetBattery(known: glance != nil).foregroundStyle(.white)
        }
    }
    private func day(_ glance: Glance) -> some View {
        let rows = Array(glance.ahead(now).prefix(3))
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Up next").font(.display(14))
                Spacer(minLength: 6)
                Text(glance.length).font(.display(12, .medium)).foregroundStyle(Ink.soft)
            }
            .frame(height: 26, alignment: .top)
            ForEach(rows.indices, id: \.self) { i in
                let item = rows[i], first = i == 0
                Rectangle().fill(Ink.line).frame(height: 0.5)
                HStack(spacing: 6) {
                    Text(item.when).font(.display(13, first ? .semibold : .medium)).minimumScaleFactor(0.7).frame(width: 40, alignment: .leading)
                        .foregroundStyle(first ? energyColor(Double(glance.energy)) : Ink.soft)
                    Text(item.title).font(.display(14, first ? .semibold : .medium)).foregroundStyle(first ? energyColor(Double(glance.energy)) : .white)
                        .minimumScaleFactor(0.8).layoutPriority(1)
                    Spacer(minLength: 4)
                    Text((first ? soon(item, now) : nil) ?? item.side).font(.display(11, .medium)).minimumScaleFactor(0.75)
                        .foregroundStyle(first ? energyColor(Double(glance.energy)) : Ink.soft)
                }
                .frame(maxHeight: 32)
            }
            if rows.isEmpty {
                Rectangle().fill(Ink.line).frame(height: 0.5)
                Text(glance.total == 0 ? "No tasks planned." : glance.done == glance.total ? "All done. The rest of the day is yours." : "\(glance.completionText). Nothing else upcoming.")
                    .font(.display(14, .medium)).lineLimit(3).padding(.top, 8)
            }
            Spacer(minLength: 0)
        }
    }
}

/// A new day starts in the app
private struct SetBattery: View {
    var known: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "battery.75percent").font(.system(size: 26))
            Spacer(minLength: 0)
            Text(known ? "Set your battery" : "Open Charge").font(.display(17))
            Text(known ? "How much have you got today?" : "Your day shows up here.").font(.display(12, .medium)).foregroundStyle(Ink.soft)
        }
        .lineLimit(2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Under the clock on the Lock Screen, where iOS picks the one color
struct LockGlance: View {
    var glance: Glance?
    var now: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let glance, glance.isToday(now) {
                HStack(spacing: 5) {
                    Mascot(energy: Double(glance.energy)).frame(width: 27)
                    Text(verbatim: "\(glance.energy)%").font(.display(22)).contentTransition(.numericText(value: Double(glance.energy)))
                    Spacer(minLength: 4)
                    Text(glance.completionText).font(.display(13))
                }
                Capsule().fill(.white.opacity(0.25)).frame(height: 7)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in Capsule().fill(.white).frame(width: g.size.width * glance.completedFraction) }
                    }
                    .accessibilityHidden(true)
            } else {
                Text(glance == nil ? "Open Charge" : "Set your battery").font(.display(16))
                Text(glance == nil ? "Your day shows up here." : "A new day in Charge").font(.display(12, .medium)).opacity(0.8)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
