import SwiftUI
import PhotosUI
import UserNotifications

@main
struct ChargeApp: App {
    @StateObject private var store = Store()
    @StateObject private var route = MorningRoute()
    @StateObject private var calendar = PhoneCalendar()
    @StateObject private var health = Health()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Root()
                .environmentObject(store)
                .environmentObject(route)
                .onAppear {
                    UNUserNotificationCenter.current().delegate = route
                    ToggleChargeTimer.toggle = { id in
                        guard store.data.focus?.id.uuidString == id else { return }
                        store.toggleFocus()
                        await store.syncFocus()
                    }
                }
                .environmentObject(calendar)
                .environmentObject(health)
                .preferredColorScheme(.dark)
                .fontDesign(.rounded)
                .onChange(of: phase) { _, now in
                    if now == .active { store.rollOver(); store.share(); Reminders.update(store.data); calendar.refresh(); Task { await health.refresh() } } else { store.saveNow() }
                }
                .onReceive(calendar.$events) { store.phoneEvents = $0 }
                .task {
                    // Only for the simulator check, where nobody can tap the switches
                    guard store.demo, UserDefaults.standard.bool(forKey: "connect") else { return }
                    await calendar.turnOn()
                    await health.turnOn()
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in store.rollOver() }
        }
    }
}

struct Root: View {
    @EnvironmentObject private var store: Store
    @State private var tab = min(4, max(0, UserDefaults.standard.integer(forKey: "tab")))
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var compact = false
    @State private var taps = 0

    @State private var opened: Set<Int> = []
    @State private var typing = false
    /// Only for the simulator check. The gear in Today opens it otherwise.
    @State private var settings = UserDefaults.standard.bool(forKey: "demo") && UserDefaults.standard.string(forKey: "open") == "settings"

    var body: some View {
        ZStack {
            Backdrop()
            // A tab is made on its first visit and then kept, so it stays where you left it
            ForEach(GlassTabs.items.indices, id: \.self) { i in
                if i == tab || opened.contains(i) {
                    screen(i)
                        .opacity(i == tab ? 1 : 0)
                        .allowsHitTesting(i == tab)
                        .accessibilityHidden(i != tab)
                }
            }
        }
        .clockSafe()
        .animation(.smooth(duration: 0.25), value: tab)
        // On Week it stays above the plus
        .overlay(alignment: .bottom) {
            if let n = store.notice { NoticeBar(notice: n).padding(.bottom, tab == 1 ? 68 : 8).id(n.id).transition(.blurReplace) }
        }
        .animation(.smooth(duration: 0.35), value: store.notice?.id)
        // A bar, not an inset: what scrolls behind the tabs fades out instead of showing through below them
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if !typing {
                VStack(spacing: 3) {
                    if let clock = store.data.focus {
                        TimelineView(.periodic(from: .now, by: 1)) { tick in
                            FocusStrip(now: tick.date, clock: clock)
                        }
                    }
                    GlassTabs(tab: $tab, color: UIColor(energyColor(Double(store.data.energy)))) {
                        taps += 1; compact = false; Feel.pick(store.data)
                    }
                    .ignoresSafeArea(.container, edges: .bottom)
                    .frame(height: compact ? 46 : 57)
                    .animation(calm ? nil : .smooth(duration: 0.22), value: compact)
                }
            }
        }
        .overlay {
            if store.celebrating {
                VStack {
                    Mascot(energy: 100).frame(width: 110, height: 110)
                    Text("Goal reached!").font(.headline)
                }.padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
                    .allowsHitTesting(false).transition(calm ? .opacity : .scale.combined(with: .opacity))
                    .task { try? await Task.sleep(for: .seconds(1.5)); store.celebrating = false }
            }
        }.animation(calm ? nil : .spring, value: store.celebrating)
        .modifier(LaunchFlow(tab: $tab, settings: $settings))
        .task(id: taps) {
            guard taps > 0 else { return }
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { compact = true }
        }
        .onChange(of: tab, initial: true) { _, now in
            opened.insert(now)
            hideKeyboard()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in withAnimation(.smooth(duration: 0.2)) { typing = true } }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in withAnimation(.smooth(duration: 0.2)) { typing = false } }
        .keyboardSafe()
        .scrollIndicators(.never)
        .overlay { if let level = store.leveled { LevelUp(level: level).transition(.opacity) } }
        .animation(.smooth(duration: 0.4), value: store.leveled)
        .sheet(isPresented: $settings) { SettingsView() }
        .tint(energyColor(Double(store.data.energy)))
    }

    @ViewBuilder private func screen(_ i: Int) -> some View {
        switch i {
        case 0: TodayView()
        case 1: WeekView()
        case 2: BetterView()
        case 3: ProgressTab(active: tab == 3)
        default: HealthTab(active: tab == 4)
        }
    }
}

/// The iPhone's own tab bar: Liquid Glass you can slide a finger along.

struct GlassTabs: UIViewRepresentable {
    @Binding var tab: Int
    var color: UIColor
    var picked: () -> Void
    static let items = [("Today", "battery.75percent"), ("Week", "calendar"), ("Better", "mountain.2"),
                        ("Progress", "chart.bar"), ("Health", "heart")]

    func makeUIView(context: Context) -> UITabBar {
        let bar = UITabBar()
        bar.items = Self.items.enumerated().map { i, item in
            UITabBarItem(title: item.0, image: UIImage(systemName: item.1), tag: i)
        }
        bar.selectedItem = bar.items?[tab]
        bar.delegate = context.coordinator
        return bar
    }
    func updateUIView(_ bar: UITabBar, context: Context) {
        context.coordinator.now = self
        bar.tintColor = color
        if bar.selectedItem?.tag != tab { bar.selectedItem = bar.items?[tab] }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITabBar, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITabBarDelegate {
        var now: GlassTabs
        init(_ now: GlassTabs) { self.now = now }
        func tabBar(_ bar: UITabBar, didSelect item: UITabBarItem) {
            now.picked()
            now.tab = item.tag
        }
    }
}

// MARK: - Shared look

/// The blurred landscape behind every screen
struct Backdrop: View {
    @EnvironmentObject private var store: Store
    private static var cache: [String: UIImage] = [:]
    static var ownPhoto: URL { URL.applicationSupportDirectory.appending(path: "background.jpg") }
    static func forget() { cache["own"] = nil }

    private var image: UIImage? {
        let name = store.data.background
        if let hit = Self.cache[name] { return hit }
        let found = name == "own" ? UIImage(contentsOfFile: Self.ownPhoto.path) : UIImage(named: name + ".jpg")
        Self.cache[name] = found
        return found
    }
    var body: some View {
        Color.black
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .blur(radius: store.data.background == "own" ? 9 : 0, opaque: true)
                }
            }
            .overlay { if store.data.background != "own" { MountainLight() } }
            // The light goes down with your battery
            .overlay(Color.black.opacity((store.data.background == "denali" ? 0.32 : 0.46) + 0.19 * Double(100 - store.data.energy) / 85))
            .animation(.easeOut(duration: 0.7), value: store.data.energy)
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

struct Screen<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                if let title { Text(title).font(.display(36)).accessibilityAddTraits(.isHeader).padding(.top, 8) }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Card.side)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

extension View {
    func panel() -> some View {
        padding(Card.inside).frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: Card.radius))
            .background(Ink.dark.opacity(0.52), in: RoundedRectangle(cornerRadius: Card.radius))
            .overlay { RoundedRectangle(cornerRadius: Card.radius).strokeBorder(.white.opacity(0.12), lineWidth: 1).allowsHitTesting(false) }
    }
    /// A form that looks like the cards: the landscape behind it, glassy rows, same corners and margins
    func cardForm() -> some View {
        scrollContentBackground(.hidden)
            .contentMargins(.horizontal, Card.side, for: .scrollContent)
            // Darker than behind the cards, so the headings and notes between the rows stay readable
            .background { Backdrop().overlay(Color.black.opacity(0.35).ignoresSafeArea()) }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.never)
            .keyboardSafe()
    }
    /// What scrolls up fades into the landscape before it reaches the clock and the battery of the iPhone
    func clockSafe() -> some View {
        overlay {
            GeometryReader { g in
                let top = g.safeAreaInsets.top
                Color.clear.overlay { Backdrop() }
                    .mask {
                        VStack(spacing: 0) {
                            LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                                .frame(height: top + 6)
                            Spacer(minLength: 0)
                        }
                    }
                    .ignoresSafeArea()
            }
            .allowsHitTesting(false)
        }
    }
    /// Lifts the page above the keyboard and puts a Done button on top of it, also for number pads
    func keyboardSafe() -> some View { modifier(KeyboardSafe()) }
}

struct KeyboardSafe: ViewModifier {
    @State private var typing = false
    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
                if typing {
                    Button { hideKeyboard() } label: {
                        Text("Done").font(.headline).padding(.horizontal, 18).frame(height: 44).contentShape(Capsule())
                    }
                    .buttonStyle(Press())
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(.trailing, Card.side).padding(.vertical, 8)
                    .transition(.opacity)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in withAnimation(.smooth(duration: 0.2)) { typing = true } }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in withAnimation(.smooth(duration: 0.2)) { typing = false } }
    }
}

@MainActor func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

struct Heading: View {
    var text: String
    var side: String = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if !side.isEmpty {
                Spacer(minLength: 8)
                Text(side).font(.subheadline.monospacedDigit()).foregroundStyle(Ink.soft)
                    .multilineTextAlignment(.trailing).contentTransition(.numericText())
            }
        }
    }
}

struct Hairline: View { var body: some View { Rectangle().fill(Ink.line).frame(height: 0.5) } }

/// The tick draws itself
struct Check: View {
    var on: Bool
    var color: Color
    struct Mark: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.width * 0.27, y: r.height * 0.53))
            p.addLine(to: CGPoint(x: r.width * 0.44, y: r.height * 0.69))
            p.addLine(to: CGPoint(x: r.width * 0.75, y: r.height * 0.34))
            return p
        }
    }
    var body: some View {
        ZStack {
            Circle().strokeBorder(.white.opacity(on ? 0 : 0.55), lineWidth: 1.6)
            Circle().fill(color).scaleEffect(on ? 1 : 0.2).opacity(on ? 1 : 0)
            Mark().trim(from: 0, to: on ? 1 : 0).stroke(Ink.dark, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 26, height: 26)
        .animation(.spring(duration: 0.35, bounce: 0.3), value: on)
    }
}

/// A bar that fills with movement
struct Meter: View {
    var part: Double
    var color: Color
    var height: CGFloat = 10
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                // Nothing done shows as empty, not as a dot
                Capsule().fill(color).frame(width: max(height, g.size.width * min(1, max(0, part)))).opacity(part > 0 ? 1 : 0)
            }
        }
        .frame(height: height)
        .animation(.spring(duration: 0.6), value: part)
        .accessibilityHidden(true)
    }
}

struct BigButton: View {
    @EnvironmentObject private var store: Store
    var title: String
    var action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).foregroundStyle(Ink.dark).frame(maxWidth: .infinity, minHeight: 48).contentShape(Capsule())
        }
        .buttonStyle(Press())
        .frame(minHeight: 48)
        .glassEffect(.regular.tint(energyColor(Double(store.data.energy))).interactive(), in: .capsule)
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var denied = false
    @State private var badPhoto = false

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("Background") {
                        Picker("Photo", selection: $store.data.background) {
                            Text("Denali at dusk").tag("denali")
                            Text("Kobuk Valley snow").tag("kobuk")
                            if FileManager.default.fileExists(atPath: Backdrop.ownPhoto.path) { Text("My photo").tag("own") }
                        }
                        PhotosPicker("Use my own photo", selection: $photo, matching: .images)
                        if badPhoto { Text("That photo didn't open. Try another one.").font(.footnote).foregroundStyle(Ink.soft) }
                    }
                    WidgetSection()
                    Section {
                        ForEach(1...7, id: \.self) { d in
                            Toggle(Calendar.current.weekdaySymbols[d - 1], isOn: Binding(
                                get: { store.data.restDays.contains(d) },
                                set: { on in if on { store.data.restDays.insert(d) } else if store.data.restDays.count > 1 { store.data.restDays.remove(d) } }))
                                // The last one stays on
                                .disabled(store.data.restDays == [d])
                        }
                    } header: { Text("Rest days") } footer: { Text("Stretching and an easy walk, or a shorter home workout when your battery is at 95% or more. Keep at least one, two is better: muscles grow while you rest.") }
                    Section {
                        Stepper("Heaviest dumbbell: \(store.data.maxWeight) lb", value: $store.data.maxWeight, in: 1...25)
                    } footer: { Text("The trainer never picks more than this.") }
                    Section {
                        Toggle("Reminders", isOn: Binding(get: { store.data.reminders }, set: { on in
                            Task {
                                let ok = on ? await Reminders.turnOn() : false
                                denied = on && !ok
                                store.data.reminders = ok
                            }
                        }))
                        if store.data.reminders {
                            Toggle("8 AM check-in", isOn: Binding(get: { store.data.morning ?? true }, set: { store.data.morning = $0 }))
                        }
                        Toggle("Sounds", isOn: $store.data.sound)
                        Toggle("Vibration", isOn: $store.data.haptics)
                    } footer: {
                        Text(denied ? "Notifications are off for Charge. Turn them on in the iPhone's Settings app." : "Optional morning check-in, event and task alerts, and homework reminders.")
                    }
                    ReviewSettings()
                    ConnectSections()
                    Section { Text("Photos: National Park Service, public domain. Everything you enter stays on this iPhone.").font(.footnote).foregroundStyle(Ink.soft) }
                }
                .listRowBackground(Color.white.opacity(0.12))
            }
            .cardForm()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                // Ready to pick the same photo again
                defer { photo = nil }
                badPhoto = false
                guard let raw = try? await item.loadTransferable(type: Data.self), let full = UIImage(data: raw) else { badPhoto = true; return }
                let scale = min(1, 1600 / max(full.size.width, full.size.height))
                let size = CGSize(width: full.size.width * scale, height: full.size.height * scale)
                // One pixel per point. The screen's scale would make it nine times as large.
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in full.draw(in: CGRect(origin: .zero, size: size)) }
                guard (try? small.jpegData(compressionQuality: 0.85)?.write(to: Backdrop.ownPhoto)) != nil else { badPhoto = true; return }
                Backdrop.forget()
                store.data.background = "own"
                store.objectWillChange.send()
            }
        }
    }
}
