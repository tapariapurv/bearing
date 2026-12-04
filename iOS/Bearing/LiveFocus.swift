import ActivityKit
import WidgetKit
import SwiftUI

/// Mirrors the focus timer into a Live Activity. The clock runs on the system side, so it only updates on state changes.
@MainActor enum LiveFocus {
    static func sync() {
        let f = Focus.shared
        guard f.active else { end(); return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let total = f.phase == .rest ? f.restLength : f.workLength
        let s = FocusAttributes.ContentState(
            title: f.title.isEmpty ? "Focus" : f.title, resting: f.phase == .rest, paused: f.paused,
            started: Date().addingTimeInterval(-f.worked), ends: f.mode == .stopwatch || f.paused ? nil : Date().addingTimeInterval(f.phaseLeft),
            length: max(total, 1), frozen: f.display,
            round: f.mode == .pomodoro ? "Round \(f.cycle) of \(f.prefs.cycles)" : "",
            color: Store.shared.goal(f.goalID).map { goalColor($0.color).hexString } ?? "#2E9E74")
        let content = ActivityContent(state: s, staleDate: nil)
        if let a = Activity<FocusAttributes>.activities.first { Task { await a.update(content) } }
        else { _ = try? Activity.request(attributes: FocusAttributes(), content: content) }
    }
    static func end() { for a in Activity<FocusAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } } }
}

/// Writes today's snapshot for the widgets and StandBy.
@MainActor enum WidgetBridge {
    static func publish() {
        let st = Store.shared, now = Date()
        let sessions = st.data.sessions.filter { Calendar.current.isDateInToday($0.start) }
        let tomorrow = Calendar.current.startOfDay(for: now).addingTimeInterval(86400)
        let due = st.data.tasks.filter { !$0.done && ($0.due ?? .distantFuture) < tomorrow }.sorted { $0.priority > $1.priority }
        let blocks = st.data.blocks.filter { $0.end > now }.sorted { $0.start < $1.start }.prefix(6).map {
            WidgetSnap.Item(title: $0.title, start: $0.start, end: $0.end, color: st.goal($0.goalID).map { goalColor($0.color).hexString } ?? "#2E9E74")
        }
        WidgetSnap(name: st.data.prefs.profile?.name.split(separator: " ").first.map(String.init) ?? "", score: st.dayScore,
                   focused: sessions.reduce(0) { $0 + $1.seconds }, planned: st.blocks(on: now).reduce(0) { $0 + $1.end.timeIntervalSince($1.start) },
                   due: due.count, tasks: due.prefix(3).map(\.title), blocks: Array(blocks)).save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
