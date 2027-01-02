import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct ChargeWidgets: WidgetBundle {
    var body: some Widget {
        HomeWidget()
        LockWidget()
        ChargeLive()
    }
}

struct Moment: TimelineEntry {
    var date: Date
    var glance: Glance?
}

struct Moments: TimelineProvider {
    func placeholder(in context: Context) -> Moment { Moment(date: Date(), glance: .example) }
    func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) {
        completion(Moment(date: Date(), glance: Glance.load() ?? (context.isPreview ? .example : nil)))
    }
    /// One entry for every time something changes: each minute of the last hour before something starts, when it's over, and midnight.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
        let glance = Glance.load(), now = Date(), cal = Calendar.current
        var entries = [Moment(date: now, glance: glance)]
        var all = true
        if let glance, glance.isToday(now) {
            var minutes: Set<Int> = []
            for i in glance.items {
                guard let start = i.start else { continue }
                minutes.formUnion(max(0, start - 60)...start)
                minutes.insert(i.end)
            }
            let ahead = minutes.filter { $0 > Glance.minute(now) && $0 < 24 * 60 }.sorted()
            // iOS asks again after the last one
            all = ahead.count <= 90
            entries += ahead.prefix(90).compactMap { m in cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: now).map { Moment(date: $0, glance: glance) } }
        }
        if all, let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) { entries.append(Moment(date: midnight, glance: glance)) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct HomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ChargeHome", provider: Moments()) { HomeView(moment: $0) }
            .configurationDisplayName("Your day")
            .description("Your battery and what's next.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct HomeView: View {
    var moment: Moment
    @Environment(\.widgetFamily) private var family
    var body: some View {
        Group {
            if family == .systemSmall { SmallGlance(glance: moment.glance, now: moment.date) } else { MediumGlance(glance: moment.glance, now: moment.date) }
        }
        .containerBackground(for: .widget) { ThemeArt(theme: moment.glance?.theme ?? "") }
    }
}

struct LockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ChargeLock", provider: Moments()) { moment in
            LockGlance(glance: moment.glance, now: moment.date).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Done today")
        .description("Your battery and how much of your day is done.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct ChargeLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ChargeActivity.self) { context in
            HStack {
                VStack(alignment: .leading) {
                    Text(context.state.title).font(.headline)
                    if !context.state.next.isEmpty { Text(context.state.next).font(.caption) }
                }
                Spacer()
                status(context.state)
                controls(context)
            }.padding().activityBackgroundTint(.black).foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Text(context.state.title) }
                DynamicIslandExpandedRegion(.trailing) { controls(context) }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack { status(context.state); Spacer(); Text(context.state.next).font(.caption) }
                }
            } compactLeading: {
                Image(systemName: context.state.timer ? "timer" : "dumbbell.fill")
            } compactTrailing: {
                if context.state.end != nil { status(context.state).frame(width: 54) }
                else { Image(systemName: context.state.timer ? "pause.fill" : "figure.strengthtraining.traditional") }
            } minimal: {
                Image(systemName: context.state.timer ? "timer" : "dumbbell.fill")
            }
        }
    }

    @ViewBuilder private func status(_ state: ChargeActivity.ContentState) -> some View {
        if let end = state.end {
            Text(timerInterval: Date.distantPast...end, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing)
        } else { Text(state.detail).monospacedDigit() }
    }

    @ViewBuilder private func controls(_ context: ActivityViewContext<ChargeActivity>) -> some View {
        if context.state.timer && !context.isStale {
            Button(intent: ToggleChargeTimer(context.attributes.session)) {
                Image(systemName: context.state.end == nil ? "play.fill" : "pause.fill")
            }.accessibilityLabel(context.state.end == nil ? "Resume" : "Pause")
        }
    }
}
