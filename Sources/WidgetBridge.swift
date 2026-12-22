import SwiftUI
import WidgetKit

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
        let snap = WidgetSnap(name: st.data.prefs.profile?.name.split(separator: " ").first.map(String.init) ?? "", score: st.dayScore,
                   focused: sessions.reduce(0) { $0 + $1.seconds }, planned: st.blocks(on: now).reduce(0) { $0 + $1.end.timeIntervalSince($1.start) },
                   due: due.count, tasks: due.prefix(3).map(\.title), oneThing: st.oneThing?.title, oneDone: st.oneThing.map { $0.done == true || st.task($0.taskID)?.done == true }, blocks: Array(blocks))
        snap.save()
        #if os(iOS)
        WatchLink.shared.send(snap)
        #endif
        WidgetCenter.shared.reloadAllTimelines()
    }
}
