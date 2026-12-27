import SwiftUI
import PhotosUI

@main
struct ChargeApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Root()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .onChange(of: phase) { _, now in
                    if now == .active { store.rollOver() } else { store.saveNow() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in store.rollOver() }
        }
    }
}

struct Root: View {
    @EnvironmentObject private var store: Store
    @State private var tab = UserDefaults.standard.integer(forKey: "tab")

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "battery.75percent", value: 0) { TodayView() }
            Tab("To-Do", systemImage: "checklist", value: 1) { TodoView() }
            Tab("Week", systemImage: "calendar", value: 2) { WeekView() }
            Tab("Better", systemImage: "mountain.2", value: 3) { BetterView() }
            Tab("Progress", systemImage: "chart.bar", value: 4) { ProgressTab() }
        }
        .tint(energyColor(Double(store.data.energy)))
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
            // The light goes down with your battery
            .overlay(Color.black.opacity((store.data.background == "denali" ? 0.12 : 0.34) + 0.32 * Double(100 - store.data.energy) / 85))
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
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let title { Text(title).font(.display(38)).padding(.top, 8) }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { Backdrop() }
    }
}

extension View {
    func panel(_ radius: CGFloat = 24) -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: radius))
    }
}

struct Heading: View {
    var text: String
    var side: String = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.headline)
            Spacer()
            Text(side).font(.subheadline).foregroundStyle(Ink.soft).contentTransition(.numericText())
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
                Capsule().fill(color).frame(width: max(height, g.size.width * min(1, max(0, part))))
            }
        }
        .frame(height: height)
        .animation(.spring(duration: 0.6), value: part)
        .accessibilityHidden(true)
    }
}

struct BigButton: View {
    var title: String
    var action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).foregroundStyle(Ink.dark).frame(maxWidth: .infinity).padding(.vertical, 8)
        }
        .buttonStyle(.glassProminent)
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var denied = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Background") {
                    Picker("Photo", selection: $store.data.background) {
                        Text("Denali at dusk").tag("denali")
                        Text("Kobuk Valley snow").tag("kobuk")
                        if FileManager.default.fileExists(atPath: Backdrop.ownPhoto.path) { Text("My photo").tag("own") }
                    }
                    PhotosPicker("Use my own photo", selection: $photo, matching: .images)
                }
                Section {
                    ForEach(1...7, id: \.self) { d in
                        Toggle(Calendar.current.weekdaySymbols[d - 1], isOn: Binding(
                            get: { store.data.restDays.contains(d) },
                            set: { on in if on { store.data.restDays.insert(d) } else if store.data.restDays.count > 1 { store.data.restDays.remove(d) } }))
                    }
                } header: { Text("Rest days") } footer: { Text("Stretching and an easy walk only. Keep at least one, two is better: muscles grow while you rest.") }
                Section {
                    Stepper("Heaviest dumbbell: \(store.data.maxWeight) lb", value: $store.data.maxWeight, in: 1...25)
                } footer: { Text("The trainer never picks more than this.") }
                Section {
                    Toggle("Reminders", isOn: Binding(get: { store.data.reminders }, set: { on in
                        Task {
                            let ok = on ? await Reminders.turnOn() : false
                            denied = on && !ok
                            store.data.reminders = ok
                            Reminders.update(store.data)
                        }
                    }))
                    Toggle("Sounds", isOn: $store.data.sound)
                    Toggle("Vibration", isOn: $store.data.haptics)
                } footer: {
                    Text(denied ? "Notifications are off for Charge. Turn them on in the iPhone's Settings app." : "7:25 am to set your battery, and 8 pm the night before homework is due.")
                }
                Section { Text("Photos: National Park Service, public domain. Everything you enter stays on this iPhone.").font(.footnote).foregroundStyle(Ink.soft) }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: photo) { _, item in
            Task {
                guard let raw = try? await item?.loadTransferable(type: Data.self), let full = UIImage(data: raw) else { return }
                let scale = min(1, 1600 / max(full.size.width, full.size.height))
                let size = CGSize(width: full.size.width * scale, height: full.size.height * scale)
                let small = UIGraphicsImageRenderer(size: size).image { _ in full.draw(in: CGRect(origin: .zero, size: size)) }
                guard (try? small.jpegData(compressionQuality: 0.85)?.write(to: Backdrop.ownPhoto)) != nil else { return }
                Backdrop.forget()
                store.data.background = "own"
                store.objectWillChange.send()
            }
        }
    }
}
