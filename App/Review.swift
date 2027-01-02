import SwiftUI
import UniformTypeIdentifiers

struct WeekReport {
    let end: Int
    let days: [Int]
    let values: [Int: Int]
    let tip: String
    var high: Int? { days.filter { values[$0] != nil }.max { values[$0]! < values[$1]! } }
    var low: Int? { days.filter { values[$0] != nil }.min { values[$0]! < values[$1]! } }
    var average: Int? { values.isEmpty ? nil : Int((Double(values.values.reduce(0,+)) / Double(values.count)).rounded()) }

    init(_ data: SavedData, today: Int) {
        let last = today - (Day.weekday(today) + 5) % 7 - 1
        let week = Array((last-6)...last)
        let logged = data.energyByDay.filter { week.contains($0.key) }
        end = last; days = week; values = logged
        let times = week.compactMap { data.readingTimes?[$0] }
        let mornings = times.filter { $0 < 720 }.count
        if times.count >= 3, mornings * 3 >= times.count * 2 {
            tip = "You finished reading before noon on \(mornings) of \(times.count) reading days. Try keeping a morning slot free."
        } else if times.count >= 3, times.filter({ $0 >= 1080 }).count * 3 >= times.count * 2 {
            tip = "Most of your reading sessions ended in the evening. Try putting a book beside your bed."
        } else if logged.count >= 3, logged.values.contains(where: { $0 < 40 }) {
            tip = "On lower-energy days, try a short reading break before tackling a longer task."
        } else {
            tip = "Try checking in at the same time each morning to make your days easier to compare."
        }
    }
    static func suggestion(_ data: SavedData, today: Int) -> Int? {
        guard data.energyByDay[today] == nil else { return nil }
        let history = (1...8).compactMap { data.energyByDay[today - 7 * $0] }
        return history.count >= 3 ? history.reduce(0,+) / history.count : nil
    }
}

struct Recap: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let report = WeekReport(store.data, today: store.today)
        NavigationStack {
            Screen(title: nil) {
                Text(Day.short(report.end - 6) + " – " + Day.short(report.end)).foregroundStyle(Ink.soft)
                if let mean = report.average, let hi = report.high, let lo = report.low {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("\(mean)%").font(.display(68)).foregroundStyle(energyColor(Double(mean)))
                        Text("Average energy · \(report.values.count) of 7 days logged")
                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach(report.days, id: \.self) { day in
                                let value = report.values[day]
                                VStack {
                                    Text(value.map(String.init) ?? "–").font(.caption.monospacedDigit()).minimumScaleFactor(0.55)
                                    Capsule().fill(energyColor(Double(value ?? 15))).frame(width: 15, height: CGFloat(value ?? 0))
                                    Text(Day.date(day).formatted(.dateTime.weekday(.narrow))).font(.caption)
                                }
                                .frame(maxWidth: .infinity)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Day.weekdayName(day) + (value.map { ", \($0) percent" } ?? ", no entry"))
                            }
                        }
                        Hairline()
                        Text("High · \(Day.weekdayName(hi)) · \(report.values[hi] ?? 0)%")
                        Text("Low · \(Day.weekdayName(lo)) · \(report.values[lo] ?? 0)%")
                    }.panel()
                    VStack(alignment: .leading, spacing: 10) {
                        Heading(text: "Try this week")
                        Text(report.tip)
                    }.panel()
                } else { Text("No energy entries last week. Set your battery on Today to get started.").panel() }
            }
            .background { Backdrop() }
            .navigationTitle("Your week")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

enum Backup {
    static let folder = URL.applicationSupportDirectory
    static let previous = folder.appending(path: "before-restore.json")
    static func slot(_ day: Int) -> URL { folder.appending(path: "automatic-\(day % 7).json") }
    static var files: [URL] {
        ([previous] + (0..<7).map(slot)).filter { FileManager.default.fileExists(atPath: $0.path) }
            .sorted { modified($0) > modified($1) }
    }
    static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
    static func rotate(_ file: URL, day: Int) throws {
        let target = slot(day)
        if FileManager.default.fileExists(atPath: target.path), Day.index(modified(target)) == day { return }
        let raw = try Data(contentsOf: file)
        _ = try JSONDecoder().decode(SavedData.self, from: raw)
        try raw.write(to: target, options: .atomic)
    }
    static func decode(_ raw: Data) throws -> SavedData {
        let d = try JSONDecoder().decode(SavedData.self, from: raw)
        guard (15...100).contains(d.energy), d.energyByDay.values.allSatisfy({ (15...100).contains($0) }),
              (0...100_000_000).contains(d.xp), (0...1000).contains(d.maxWeight),
              d.goals.allSatisfy({ $0.target > 0 && $0.now >= 0 }),
              d.journal.allSatisfy({ (0...4).contains($0.mood) }),
              d.todos.allSatisfy({ (1...1440).contains($0.minutes) && (0..<1440).contains($0.start ?? 0) }),
              Set(d.todos.map(\.id)).count == d.todos.count,
              d.restDays.allSatisfy({ (1...7).contains($0) }), !d.restDays.isEmpty
        else { throw CocoaError(.fileReadCorruptFile) }
        return d
    }
}

struct ProgressFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let raw: Data
    init(data: SavedData) throws { raw = try JSONEncoder().encode(data) }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        raw = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: raw) }
}

struct ReviewSettings: View {
    @EnvironmentObject private var store: Store
    @State private var recap = false
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: Data?
    @State private var document: ProgressFile?
    @State private var result: String?
    var body: some View {
        Section("Your week") {
            Toggle("Show weekly recap", isOn: Binding(get: { store.data.autoRecap ?? true }, set: { store.data.autoRecap = $0 }))
            Button("View last week") { recap = true }
                .sheet(isPresented: $recap) { Recap() }
        }
        if !store.demo {
            Section {
                Button("Export progress") {
                    do { document = try ProgressFile(data: store.data); exporting = true }
                    catch { result = "Export failed." }
                }
                .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "Charge progress") {
                    if case .failure = $0 { result = "Export failed." }
                }
                Button("Import progress") { importing = true }
                    .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { selection in
                        do {
                            let url = try selection.get()
                            let access = url.startAccessingSecurityScopedResource()
                            defer { if access { url.stopAccessingSecurityScopedResource() } }
                            try stage(url)
                        } catch { result = "Couldn’t open that Charge backup." }
                    }
                if !Backup.files.isEmpty {
                    Menu("Restore a local backup") {
                        ForEach(Backup.files, id: \.self) { url in
                            Button((url == Backup.previous ? "Before restore · " : "") + Backup.modified(url).formatted()) {
                                do { try stage(url) } catch { result = "Couldn’t read that backup." }
                            }
                        }
                    }
                }
                if let result { Text(result).font(.footnote) }
            } header: { Text("Progress backups") } footer: {
                Text("Charge keeps up to seven daily copies on this device. Exports include journal entries and workout logs. Store them privately.")
            }
            .alert("Replace saved progress?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
                Button("Restore", role: .destructive) {
                    guard let pending else { return }
                    do { try store.restore(pending); result = "Progress restored." }
                    catch { result = "Restore failed. Your current progress was kept." }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
    private func stage(_ url: URL) throws {
        guard store.data.focus == nil else { result = "Finish your timer before restoring."; return }
        let raw = try Data(contentsOf: url)
        _ = try Backup.decode(raw)
        pending = raw
    }
}
