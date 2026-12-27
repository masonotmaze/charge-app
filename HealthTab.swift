import SwiftUI
import Charts
import HealthKit
import HealthKitUI

/// Today's rings and numbers from Apple Health. Anything without data stays hidden.
struct HealthTab: View {
    var active: Bool
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var health: Health

    var body: some View {
        Screen(title: "Health") {
            if !health.on {
                VStack(alignment: .leading, spacing: 14) {
                    Text(health.trouble ?? "See your rings, steps, calories and more here. Charge only reads them, and they stay on this iPhone.")
                    BigButton("Connect Apple Health") { Task { await health.turnOn() } }
                }
                .panel()
            } else {
                if health.canAskMore {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Charge can now show your rings, heart rate and more. iOS needs your OK first.")
                        BigButton("Choose what to share") { Task { await health.turnOn() } }
                    }
                    .panel()
                }
                if let r = health.rings { RingsCard(summary: r).panel() }
                if health.week.contains(where: { $0.steps > 0 }) { StepsCard(week: health.week).panel() }
                if !health.facts.isEmpty { list("Today", health.facts) }
                if !health.latest.isEmpty { list("Heart and fitness", health.latest) }
                if let n = health.sleep { list("Sleep", [Health.Fact(id: "sleep", name: "Last night", value: "\(n / 60) h \(n % 60) min")]) }
                if !health.workouts.isEmpty {
                    list("Workouts, last 7 days", health.workouts.map {
                        Health.Fact(id: $0.id.uuidString, name: $0.name, value: "\($0.minutes) min", note: Day.name($0.day))
                    })
                }
                if health.isEmpty, health.loaded, !health.canAskMore {
                    Text("Nothing from Health yet. If you didn't allow Charge, change that in the Health app.").panel()
                }
            }
        }
        .animation(.smooth(duration: 0.4), value: health.loaded)
        .task(id: active) {
            guard active else { return }
            if store.demo { health.showSample() } else { await health.refresh() }
        }
    }

    private func list(_ title: String, _ facts: [Health.Fact]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(text: title)
            ForEach(facts) { f in
                Hairline()
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.name)
                        if let note = f.note { Text(note).font(.footnote).foregroundStyle(Ink.soft) }
                    }
                    Spacer(minLength: 10)
                    Text(f.value).font(.system(.title3, weight: .semibold).monospacedDigit())
                }
                .accessibilityElement(children: .combine)
            }
        }
        .panel()
    }
}

/// Apple's own ring view. Its rules: a black circle behind it, and labels in the ring's color.
private struct RingsCard: View {
    var summary: HKActivitySummary

    private struct Rings: UIViewRepresentable {
        var summary: HKActivitySummary
        func makeUIView(context: Context) -> HKActivityRingView { HKActivityRingView() }
        func updateUIView(_ view: HKActivityRingView, context: Context) {
            if view.activitySummary != summary { view.setActivitySummary(summary, animated: true) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading(text: "Activity rings")
            HStack(spacing: 20) {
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

private struct StepsCard: View {
    @EnvironmentObject private var store: Store
    var week: [Health.DaySteps]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(text: "Steps", side: (week.last?.steps ?? 0).formatted() + " today")
            Chart(week) { d in
                BarMark(x: .value("Day", Day.date(d.day), unit: .day), y: .value("Steps", d.steps), width: .ratio(0.62))
                    .foregroundStyle(energyColor(Double(store.data.energy)))
                    .opacity(d.day == store.today ? 1 : 0.55)
                    .cornerRadius(5)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true).foregroundStyle(Ink.soft) }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Ink.line)
                    AxisValueLabel().foregroundStyle(Ink.soft)
                }
            }
            .frame(height: 150)
        }
    }
}
