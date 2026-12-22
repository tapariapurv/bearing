import SwiftUI
#if os(iOS)
import ActivityKit
#endif

/// What the app hands the widgets: today at a glance, written to the shared app group.
struct WidgetSnap: Codable {
    struct Item: Codable, Hashable { var title: String; var start: Date; var end: Date; var color: String }
    var name = ""
    var score = 0
    var focused = 0.0
    var planned = 0.0
    var due = 0
    var tasks: [String] = []
    var oneThing: String?
    var oneDone: Bool?
    var blocks: [Item] = []      // upcoming, soonest first
    #if os(macOS)
    static let group = "9556SWHS6Q.com.tapariapurv.bearing"   // team-prefixed: no provisioning profile needed on the Mac
    #else
    static let group = "group.com.tapariapurv.bearing"
    #endif
    static func load() -> WidgetSnap {
        guard let d = UserDefaults(suiteName: group)?.data(forKey: "snap"), let s = try? JSONDecoder().decode(WidgetSnap.self, from: d) else { return .sample }
        return s
    }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults(suiteName: Self.group)?.set(d, forKey: "snap") } }
    func next(at t: Date) -> Item? { blocks.first { $0.end > t } }
    static let sample = WidgetSnap(name: "Alex", score: 44, focused: 2400, planned: 5400, due: 2, tasks: ["Outline chapter 7", "Read chapter 5"],
                                   blocks: [Item(title: "Outline chapter 7", start: .now.addingTimeInterval(1800), end: .now.addingTimeInterval(7200), color: "#38BDF8")])
}

#if os(iOS)
/// A running focus session on the Lock Screen and in the Dynamic Island.
struct FocusAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var resting: Bool
        var paused: Bool
        var started: Date        // stopwatch origin (paused time removed)
        var ends: Date?          // countdown end; nil for stopwatch
        var length: Double       // this phase's full length, for the progress bar
        var frozen: String       // what the clock reads while paused
        var round: String        // "Round 2 of 4", or ""
        var color: String
    }
}
#endif

extension Color {
    init(hexString h: String) {
        let v = UInt32(h.replacingOccurrences(of: "#", with: ""), radix: 16) ?? 0x2E9E74
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}
