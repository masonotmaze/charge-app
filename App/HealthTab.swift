import SwiftUI
import Charts
import HealthKit
import HealthKitUI

/// Today's rings and numbers from Apple Health. Anything without data stays hidden, and a tap on a number shows its trend.
struct HealthTab: View {
    var active: Bool
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var health: Health
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picked: Reading?

    var body: some View {
        Screen(title: "Health") {
            if !health.on {
                VStack(alignment: .leading, spacing: 14) {
                    Text(health.trouble ?? "See your rings, steps, heart rate and more here. Charge only reads them, and they stay on this iPhone.")
                    BigButton("Connect Apple Health") { Task { await health.turnOn() } }
                }
                .panel()
            } else {
                if health.canAskMore {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Charge can show more from your iPhone and Apple Watch now. iOS needs your OK first.")
                        BigButton("Choose what to share") { Task { await health.turnOn() } }
                    }
                    .panel()
                }
                if !health.rings.isEmpty { RingsCard(week: health.rings).panel() }
                ForEach(Metric.Group.allCases, id: \.self) { g in
                    let mine = health.readings.filter { $0.metric.group == g }
                    if !mine.isEmpty { card(g.rawValue, mine) }
                }
                if !health.workouts.isEmpty { workouts }
                if let n = health.sleep {
                    VStack(alignment: .leading, spacing: 12) {
                        Heading(text: "Sleep")
                        Hairline()
                        row("Last night", nil, "\(n / 60) h \(n % 60) min")
                    }
                    .panel()
                }
                if health.isEmpty, !health.canAskMore {
                    Text(health.loaded ? "Nothing from Health yet. If you didn't allow Charge, change that in the Health app." : "Reading your numbers from Health.").panel()
                }
            }
        }
        .animation(.smooth(duration: 0.4), value: health.loaded)
        .task(id: active) {
            guard active else { return }
            guard store.demo else { return await health.refresh() }
            health.showSample()
            if UserDefaults.standard.string(forKey: "open") == "trend" { picked = health.reading(.heartRate) }
            await health.checkQueries()
        }
        .sheet(item: $picked) { TrendPage(reading: $0) }
    }

    private func card(_ title: String, _ readings: [Reading]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(text: title)
            ForEach(readings) { r in
                Hairline()
                Button {
                    Feel.pick(store.data)
                    picked = r
                } label: { row(r.metric.name, r.note, r.metric.text(r.value), r.days) }
                    .buttonStyle(Press())
                    .accessibilityHint("Shows the last 30 days")
            }
        }
        .panel()
    }
    private var workouts: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(text: "Workouts")
            ForEach(health.workouts.prefix(8)) { w in
                Hairline()
                row(w.name, ([w.day > store.today - 7 ? Day.name(w.day) : Day.short(w.day)] + w.details).joined(separator: ", "), "\(w.minutes) min")
            }
        }
        .panel()
    }

    private func row(_ name: String, _ note: String?, _ value: String, _ days: [Reading.DayValue] = []) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).multilineTextAlignment(.leading)
                if let note { Text(note).font(.footnote).foregroundStyle(Ink.soft).multilineTextAlignment(.leading) }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if days.count > 2 && typeSize <= .large {
                Spark(days: days.suffix(14).map(\.value))
                    .stroke(energyColor(Double(store.data.energy)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    .frame(width: 40, height: 20).accessibilityHidden(true)
            }
            Text(value).font(.system(.title3, weight: .semibold).monospacedDigit())
                .fixedSize(horizontal: false, vertical: true).layoutPriority(1)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The last two weeks as a small line
private struct Spark: Shape {
    var days: [Double]
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard let low = days.min(), let high = days.max(), days.count > 1 else { return p }
        for (i, n) in days.enumerated() {
            let at = CGPoint(x: r.width * Double(i) / Double(days.count - 1), y: high > low ? r.height * (1 - (n - low) / (high - low)) : r.midY)
            if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
        }
        return p
    }
}

/// One number over the last week or month
private struct TrendPage: View {
    var reading: Reading
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var length = 30

    private var metric: Metric { reading.metric }
    private var days: [Reading.DayValue] { reading.days.filter { $0.day > store.today - length } }

    var body: some View {
        let color = energyColor(Double(store.data.energy))
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                CloseButton { dismiss() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(metric.name).font(.title3.weight(.medium))
                    Text(metric.text(reading.value)).font(.display(48)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(reading.note ?? "Today").foregroundStyle(Ink.soft)
                }
                Picker("Time", selection: $length) { Text("Week").tag(7); Text("Month").tag(30) }.pickerStyle(.segmented)
                if days.isEmpty {
                    Text("Nothing in the last \(length) days.").panel()
                } else {
                    chart(color).panel()
                    VStack(alignment: .leading, spacing: 12) {
                        fact(metric.addsUp ? "Average day" : "Average", days.reduce(0) { $0 + $1.value } / Double(days.count))
                        Hairline()
                        fact("Highest", days.map(\.high).max() ?? 0)
                        Hairline()
                        fact("Lowest", days.map { metric.addsUp ? $0.value : $0.low }.min() ?? 0)
                    }
                    .panel()
                }
            }
            .padding(24)
        }
        .background { Backdrop() }
        .animation(.smooth(duration: 0.35), value: length)
    }

    private func chart(_ color: Color) -> some View {
        let scale = metric.unit == .percent() ? 100.0 : 1
        return Chart(days) { d in
            if metric.addsUp {
                BarMark(x: .value("Day", Day.date(d.day), unit: .day), y: .value(metric.name, d.value * scale), width: .ratio(0.62))
                    .foregroundStyle(color).cornerRadius(4)
            } else {
                // From the lowest to the highest of the day, with the average as a line
                BarMark(x: .value("Day", Day.date(d.day), unit: .day), yStart: .value("Lowest", d.low * scale), yEnd: .value("Highest", d.high * scale), width: .ratio(0.4))
                    .foregroundStyle(color.opacity(0.35)).cornerRadius(4)
                LineMark(x: .value("Day", Day.date(d.day), unit: .day), y: .value("Average", d.value * scale))
                    .foregroundStyle(color)
                PointMark(x: .value("Day", Day.date(d.day), unit: .day), y: .value("Average", d.value * scale))
                    .foregroundStyle(color).symbolSize(18)
            }
        }
        .chartXScale(domain: Day.date(store.today - length + 1)...Day.date(store.today + 1))
        .chartYScale(domain: .automatic(includesZero: metric.addsUp))
        .chartXAxis {
            // In a month the last date is a week before the edge, so there's room for all of it
            AxisMarks(values: (length == 7 ? Array(0..<7) : [7, 14, 21, 28]).map { Day.date(store.today - $0) }) { _ in
                AxisValueLabel(format: length == 7 ? .dateTime.weekday(.narrow) : .dateTime.month(.abbreviated).day()).foregroundStyle(Ink.soft)
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(Ink.line)
                AxisValueLabel().foregroundStyle(Ink.soft)
            }
        }
        .frame(height: 210)
    }
    private func fact(_ name: String, _ value: Double) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer()
            Text(metric.text(value)).font(.system(.title3, weight: .semibold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

/// Apple's own ring view. Its rules: a black circle behind it, and labels in the ring's color.
private struct RingsCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var store: Store
    var week: [HKActivitySummary]

    private struct Rings: UIViewRepresentable {
        var summary: HKActivitySummary
        func makeUIView(context: Context) -> HKActivityRingView { HKActivityRingView() }
        func updateUIView(_ view: HKActivityRingView, context: Context) {
            if view.activitySummary != summary { view.setActivitySummary(summary, animated: true) }
        }
    }

    /// The made-up rings have no date, so those count back from today
    private func day(_ i: Int) -> Int {
        let real = Health.day(week[i])
        return store.demo ? store.today - week.count + 1 + i : real
    }

    var body: some View {
        if let summary = week.last { card(summary) }
    }
    private func card(_ summary: HKActivitySummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            let last = day(week.count - 1)
            Heading(text: "Activity rings", side: last == store.today ? "" : Day.name(last))
            let layout = typeSize > .large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                Rings(summary: summary)
                    .frame(width: 118, height: 118)
                    .padding(8)
                    .background(.black)
                    .clipShape(.rect(cornerRadius: 67))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    if summary.activityMoveMode == .appleMoveTime {
                        ring("Move", summary.appleMoveTime, summary.appleMoveTimeGoal, .minute(), "min", Color(red: 250 / 255, green: 17 / 255, blue: 79 / 255))
                    } else {
                        ring("Move", summary.activeEnergyBurned, summary.activeEnergyBurnedGoal, .kilocalorie(), "cal", Color(red: 250 / 255, green: 17 / 255, blue: 79 / 255))
                    }
                    // Without a watch there is only the Move ring
                    if let goal = summary.exerciseTimeGoal { ring("Exercise", summary.appleExerciseTime, goal, .minute(), "min", Color(red: 166 / 255, green: 1, blue: 0)) }
                    if let goal = summary.standHoursGoal { ring("Stand", summary.appleStandHours, goal, .count(), "h", Color(red: 0, green: 1, blue: 246 / 255)) }
                }
            }
            if week.count > 1 {
                Hairline()
                HStack(spacing: 0) {
                    ForEach(week.indices, id: \.self) { i in
                        VStack(spacing: 4) {
                            Rings(summary: week[i]).frame(width: 32, height: 32).padding(3).background(.black).clipShape(.rect(cornerRadius: 19))
                            Text(Day.date(day(i)).formatted(.dateTime.weekday(.narrow))).font(.caption).foregroundStyle(Ink.soft)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)
            }
        }
    }
    private func ring(_ name: String, _ now: HKQuantity, _ goal: HKQuantity, _ unit: HKUnit, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.footnote)
            Text("\(Int(now.doubleValue(for: unit).rounded()))/\(Int(goal.doubleValue(for: unit).rounded())) \(label)")
                .font(.system(.title3, weight: .semibold).monospacedDigit()).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}
