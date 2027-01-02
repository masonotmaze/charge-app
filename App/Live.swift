import SwiftUI
import ActivityKit
import AppIntents

struct ChargeActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var end: Date?
        var detail: String
        var next: String
        var timer: Bool
    }
    var session: UUID
}

// LiveActivityIntent performs in the app process, including from the Lock Screen.
struct ToggleChargeTimer: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause or resume Charge"
    @Parameter(title: "Session") var session: String
    init() {}
    init(_ id: UUID) { session = id.uuidString }
    @MainActor static var toggle: ((String) async -> Void)?
    @MainActor func perform() async throws -> some IntentResult {
        await Self.toggle?(session)
        return .result()
    }
}
