import SwiftUI
import Speech
import AVFoundation
import os

private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "charge", category: "voice")

// MARK: - Listening

/// Turns speech into text on the iPhone itself. Nothing is recorded or sent.
@MainActor
final class Listener: ObservableObject {
    enum Phase: Equatable { case waiting, listening, heard, failed(String), refused }
    @Published private(set) var phase = Phase.waiting
    @Published private(set) var words = ""
    /// How loud it is, 0 to 1
    @Published private(set) var level = 0.0

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var watch: Task<Void, Never>?
    private var changed = Date()
    /// Parts from before a pause. Recognition on the iPhone can start over after one.
    private var settled = ""
    private var part = ""
    /// Results of an earlier try don't count
    private var round = 0
    private var ending = false
    /// Words to expect, so "mall trip" isn't heard as "all trip"
    var hints: [String] = []
    private static let common = ["schedule a mall trip", "mall trip", "dentist", "doctor", "haircut", "practice", "basketball", "tryouts", "homework", "study", "movie", "sleepover", "birthday party", "on Monday", "from 4 to 5 PM"]

    func start() async {
        stop()
        round += 1
        let mine = round
        words = ""; settled = ""; part = ""; phase = .waiting
        guard await Self.allowed() else { if mine == round { phase = .refused }; return }
        guard mine == round else { return }
        guard let speech = Self.recognizer(), speech.isAvailable else {
            phase = .failed("This iPhone can't turn speech into text by itself yet. Turn on Dictation in Settings, General, Keyboard, then try again.")
            return
        }
        do { try listen(speech, mine) } catch {
            log.error("microphone: \(error.localizedDescription, privacy: .public)")
            stop()
            phase = .failed("The microphone didn't start. It may be in use by a call or another app.")
        }
    }

    private func listen(_ speech: SFSpeechRecognizer, _ mine: Int) throws {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = speech.supportsOnDeviceRecognition
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.contextualStrings = Array((Self.common + hints).prefix(100))
        self.request = request
        // The tests can play a file instead of speaking
        if UserDefaults.standard.bool(forKey: "demo"), let file = UserDefaults.standard.string(forKey: "hear") { try Self.play(file, request) } else { try open(request) }
        follow(speech, request, mine)
    }
    private func open(_ request: SFSpeechAudioBufferRecognitionRequest) throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .default, options: .duckOthers)
        try? audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try audio.setActive(true, options: .notifyOthersOnDeactivation)
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw CocoaError(.featureUnsupported) }

        Self.tap(engine.inputNode, format, request) { [weak self] loud in
            Task { @MainActor in self?.level = loud }
        }
        engine.prepare()
        try engine.start()
    }
    private func follow(_ speech: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest, _ mine: Int) {
        task = Self.recognize(speech, request) { [weak self] text, over in
            Task { @MainActor in
                guard let self, mine == self.round, self.phase == .listening else { return }
                if let text, !text.isEmpty { self.hear(text) }
                if over { self.done() }
            }
        }
        changed = Date()
        phase = .listening
        // Stops by itself once you do
        watch = Task { [weak self] in
            let began = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled else { return }
                let quiet = Date().timeIntervalSince(self.changed)
                // "On" or "from" at the end means there's more to come
                let more = self.words.range(of: #"\b(?:on|at|from|to|for|and|the|a|next|with)\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil
                if quiet > (self.words.isEmpty ? 8 : more ? 3.5 : 1.8) || Date().timeIntervalSince(began) > 30 { self.finish(); return }
            }
        }
    }
    private func hear(_ text: String) {
        // Much shorter than a moment ago means it started over
        if part.count > 6, text.count * 2 < part.count { settled += part + " " }
        // The last result can hold everything again
        else if !settled.isEmpty, text.lowercased().hasPrefix(settled.lowercased().prefix(8)) { settled = "" }
        part = text
        guard settled + text != words else { return }
        words = settled + text
        changed = Date()
    }

    /// Closes the microphone and waits a moment for the last words, which come in after you stop
    func finish() {
        guard phase == .listening, !ending else { return }
        ending = true
        closeMicrophone()
        request?.endAudio()
        let mine = round
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if mine == round { done() }
        }
    }
    private func done() {
        guard phase == .listening else { return }
        stop()
        phase = words.isEmpty ? .failed("I didn't hear anything.") : .heard
    }
    func stop() {
        watch?.cancel(); watch = nil
        closeMicrophone()
        request?.endAudio()
        task?.cancel()
        request = nil; task = nil; ending = false
    }
    private func closeMicrophone() {
        guard engine.isRunning else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // These run on the system's own threads, so they stay off the main actor

    nonisolated private static func allowed() async -> Bool {
        let speech = await withCheckedContinuation { go in SFSpeechRecognizer.requestAuthorization { go.resume(returning: $0) } }
        guard speech == .authorized else { return false }
        return await withCheckedContinuation { go in AVAudioApplication.requestRecordPermission { go.resume(returning: $0) } }
    }
    /// The sentences it understands are English, so another language on the iPhone still gets an English one
    nonisolated private static func recognizer() -> SFSpeechRecognizer? {
        let mine = Locale.current.language.languageCode == .english ? [Locale.current] : []
        return (mine + [Locale(identifier: "en-CA"), Locale(identifier: "en-US")]).lazy
            .compactMap { SFSpeechRecognizer(locale: $0) }.first { $0.supportsOnDeviceRecognition || UserDefaults.standard.bool(forKey: "demo") }
    }
    nonisolated private static func play(_ path: String, _ request: SFSpeechAudioBufferRecognitionRequest) throws {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        guard let all = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return }
        try file.read(into: all)
        request.append(all)
    }
    nonisolated private static func tap(_ input: AVAudioInputNode, _ format: AVAudioFormat, _ request: SFSpeechAudioBufferRecognitionRequest, _ loud: @escaping @Sendable (Double) -> Void) {
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
            // From -50 decibels, a quiet room, to -10, right into the microphone
            let decibels = 10 * log10(Double(sum) / Double(buffer.frameLength) + 1e-10)
            loud(min(1, max(0, (decibels + 50) / 40)))
        }
    }
    nonisolated private static func recognize(_ speech: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest, _ result: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        speech.recognitionTask(with: request) { found, error in
            result(found?.bestTranscription.formattedString, error != nil || found?.isFinal ?? false)
        }
    }
}

// MARK: - The page behind the microphone in Week

struct VoiceSheet: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var calendar: PhoneCalendar
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var listener = Listener()
    /// What was said and what it became
    @State private var sentence = ""
    @State private var event: Event?
    @State private var typed = ""
    @State private var saving = false
    private var color: Color { energyColor(Double(store.data.energy)) }
    /// The simulator has nobody to listen to
    private var rehearsal: Bool { store.demo && !UserDefaults.standard.bool(forKey: "real") }
    private var said: String? { store.demo ? UserDefaults.standard.string(forKey: "say") : nil }

    var body: some View {
        NavigationStack {
            Group {
                if event != nil { form } else { listening }
            }
            .navigationTitle(event == nil ? "Say what's happening" : "New event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if let event {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save(event) }.disabled(saving || event.title.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
        .presentationDetents(event == nil ? [.medium] : [.medium, .large])
        .task {
            listener.hints = (store.data.events ?? []).suffix(40).map(\.title) + store.data.todos.suffix(40).map(\.title)
            if let said { understand(said) } else if !rehearsal { await listener.start() }
        }
        .onChange(of: listener.phase) { _, now in
            if now == .listening { Feel.pick(store.data) }
            if now == .heard { understand(listener.words) }
        }
        .onDisappear { listener.stop() }
    }

    private var listening: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            switch listener.phase {
            case .failed(let why):
                Text(why).multilineTextAlignment(.center)
                again
                typing
            case .refused:
                Text("Charge needs the microphone and speech recognition for this. Allow both in the iPhone's Settings app.").multilineTextAlignment(.center)
                Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                typing
            default:
                Circle().fill(color.opacity(0.3)).frame(width: 92, height: 92)
                    .scaleEffect(1 + 0.45 * listener.level)
                    .animation(.easeOut(duration: 0.12), value: listener.level)
                    .overlay { Circle().fill(color).frame(width: 78, height: 78) }
                    .overlay { Image(systemName: "mic.fill").font(.system(size: 30, weight: .semibold)).foregroundStyle(Ink.dark) }
                    .padding(.vertical, 14)
                    .accessibilityHidden(true)
                Text(listener.words.isEmpty ? "Like \u{201C}mall trip on Monday from 4 to 5\u{201D}" : listener.words)
                    .font(.title3.weight(.medium)).foregroundStyle(listener.words.isEmpty ? Ink.soft : .white)
                    .multilineTextAlignment(.center).lineLimit(4)
                Spacer(minLength: 0)
                BigButton("Done") { listener.finish() }.disabled(listener.words.isEmpty)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Card.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Backdrop().overlay(Color.black.opacity(0.35).ignoresSafeArea()) }
    }
    private var again: some View { BigButton("Try again") { event = nil; Task { await listener.start() } } }
    private var typing: some View {
        TextField("Or type it", text: $typed, prompt: Text("Or type it").foregroundStyle(Ink.soft))
            .submitLabel(.done).onSubmit { if !typed.isEmpty { understand(typed) } }
            .panel()
    }

    private var form: some View {
        Form {
            Group {
                Section { EventFields(event: Binding(get: { event ?? Event() }, set: { event = $0 })) } header: {
                    Text("You said: \(sentence)").textCase(nil)
                } footer: {
                    Text(event?.start == nil ? "No time heard, so it's all day. Turn that off to set one." : "Goes into the iPhone's Calendar, and shows up in Today and Week.")
                }
                Section {
                    Button("Save to Calendar") { if let event { save(event) } }
                        .disabled(saving || (event?.title.trimmingCharacters(in: .whitespaces).isEmpty ?? true))
                    Button("Try again") { event = nil; Task { await listener.start() } }
                }
            }
            .listRowBackground(Color.white.opacity(0.12))
        }
        .cardForm()
    }

    private func understand(_ words: String) {
        sentence = words
        withAnimation(.smooth(duration: 0.3)) { event = Reader(words).event }
        Feel.tap(store.data)
    }
    private func save(_ event: Event) {
        saving = true
        Task {
            let when = Day.name(event.day).lowercasedIfRelative + (event.start.map { " at " + Day.clock($0) } ?? "")
            // Made-up data never reaches the real calendar
            if !rehearsal, let id = await calendar.add(event, remind: store.data.reminders) {
                store.say("\(event.title) is in your calendar, \(when)") { [calendar] _ in calendar.undo(id) }
            } else {
                store.put(event)
                store.say(rehearsal ? "\(event.title) added, \(when)" : "Saved in Charge only. Calendar access is off.") { $0.data.events?.removeAll { $0.id == event.id } }
            }
            Feel.success(store.data)
            dismiss()
        }
    }
}
