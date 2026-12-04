import WidgetKit
import SwiftUI
import ActivityKit
import AppIntents

@main struct BearingWidgets: WidgetBundle {
    var body: some Widget { TodayWidget(); FocusLiveActivity(); FocusControl(); AddTaskControl(); CoachControl() }
}

// MARK: Control Center, Lock Screen and Action button: the phone's stand-in for the Mac menu bar.
struct FocusControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "control.focus") {
            ControlWidgetButton(action: OpenURLIntent(URL(string: "bearing://focus")!)) { Label("Focus", systemImage: "timer") }
        }.displayName("Start Focus").description("Open the focus timer.")
    }
}
struct AddTaskControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "control.task") {
            ControlWidgetButton(action: OpenURLIntent(URL(string: "bearing://tasks")!)) { Label("Add Task", systemImage: "plus.circle") }
        }.displayName("Add Task").description("Open Tasks to add one.")
    }
}
struct CoachControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "control.coach") {
            ControlWidgetButton(action: OpenURLIntent(URL(string: "bearing://coach")!)) { Label("Coach", systemImage: "sparkles") }
        }.displayName("Ask Coach").description("Open the coach.")
    }
}

// MARK: Type: Avenir Next for words, New York for numbers, the same pairing as the app.
private extension Font {
    static func ui(_ size: CGFloat, _ w: Weight = .medium) -> Font { .custom("AvenirNext-Regular", size: size).weight(w) }
    static func num(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif).monospacedDigit() }
}
private let brand = Color(hexString: "#2E9E74")

// MARK: Today widget (Home Screen, Lock Screen, StandBy)
struct Entry: TimelineEntry { var date: Date; var snap: WidgetSnap }

struct Provider: TimelineProvider {
    func placeholder(in c: Context) -> Entry { Entry(date: .now, snap: .sample) }
    func getSnapshot(in c: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now, snap: c.isPreview ? .sample : .load())) }
    func getTimeline(in c: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let s = WidgetSnap.load(), now = Date()
        // A new entry whenever a block starts or ends, so "Up next" turns into "Now" on time.
        let marks = s.blocks.flatMap { [$0.start, $0.end] }.filter { $0 > now }.sorted().prefix(8)
        let entries = [Entry(date: now, snap: s)] + marks.map { Entry(date: $0, snap: s) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(900))))
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Provider()) { TodayView(e: $0) }
            .configurationDisplayName("Today")
            .description("Your score, what's next, and what's due.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct TodayView: View {
    var e: Entry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    private var s: WidgetSnap { e.snap }
    private var next: WidgetSnap.Item? { s.next(at: e.date) }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Gauge(value: Double(s.score), in: 0...100) { Image(systemName: "scope") } currentValueLabel: { Text("\(s.score)").font(.num(16)) }
                    .gaugeStyle(.accessoryCircularCapacity)
            case .accessoryInline:
                if let n = next { Text(n.start <= e.date ? "Now: \(n.title)" : "\(n.start.formatted(date: .omitted, time: .shortened)) \(n.title)") }
                else { Text("\(s.score)% of today done") }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(next.map { $0.start <= e.date ? "NOW" : "UP NEXT" } ?? "TODAY").font(.ui(11, .bold)).widgetAccentable()
                    Text(next?.title ?? "\(s.score)% done").font(.ui(15, .semibold)).lineLimit(1)
                    if let n = next { Text(n.start...n.end).font(.ui(12)).foregroundStyle(.secondary) } else { Text("\(s.due) due today").font(.ui(12)).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            case .systemSmall: small
            case .systemLarge: large
            default: medium
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
        .widgetURL(URL(string: "bearing://today"))
    }

    // StandBy shows systemSmall at full size, two side by side: big, legible, nothing fussy.
    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(s.score)").font(.num(44)).contentTransition(.numericText())
                Text("%").font(.num(20)).foregroundStyle(.secondary)
            }
            Text("of today done").font(.ui(12)).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if let n = next {
                Text(n.start <= e.date ? "NOW" : n.start.formatted(date: .omitted, time: .shortened)).font(.ui(11, .bold)).foregroundStyle(tint(n)).widgetAccentable()
                Text(n.title).font(.ui(14, .semibold)).lineLimit(2)
            } else {
                Text("\(s.due) due today").font(.ui(14, .semibold))
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 16) {
            small.frame(maxWidth: 130)
            VStack(alignment: .leading, spacing: 6) {
                Text("DUE TODAY").font(.ui(11, .bold)).foregroundStyle(.secondary)
                if s.tasks.isEmpty { Text("Nothing due.").font(.ui(14)).foregroundStyle(.secondary) }
                ForEach(s.tasks.prefix(3), id: \.self) { t in
                    HStack(spacing: 8) {
                        Circle().strokeBorder(.secondary, lineWidth: 1.5).frame(width: 14, height: 14)
                        Text(t).font(.ui(14)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 14) {
            medium.frame(height: 140)
            Divider()
            Text("LATER").font(.ui(11, .bold)).foregroundStyle(.secondary)
            ForEach(s.blocks.filter { $0.end > e.date }.prefix(4), id: \.self) { b in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2).fill(tint(b)).frame(width: 4, height: 30)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(b.title).font(.ui(14, .semibold)).lineLimit(1)
                        Text(b.start...b.end).font(.ui(12)).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func tint(_ b: WidgetSnap.Item) -> Color { mode == .fullColor ? Color(hexString: b.color) : .primary }
}

// MARK: Focus Live Activity + Dynamic Island
struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusAttributes.self) { ctx in
            LockFocus(s: ctx.state).padding(16).activityBackgroundTint(Color.black.opacity(0.55)).activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            let s = ctx.state, c = Color(hexString: s.color)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(s.resting ? "Break" : "Focus", systemImage: s.resting ? "cup.and.saucer.fill" : "scope").font(.ui(14, .semibold)).foregroundStyle(c).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Clock(s: s).font(.num(28)).foregroundStyle(.white).frame(maxWidth: 110, alignment: .trailing).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(s.title).font(.ui(16, .semibold)).lineLimit(1)
                        Bar(s: s, c: c)
                        if !s.round.isEmpty { Text(s.round).font(.ui(12)).foregroundStyle(.secondary) }
                    }.padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: s.resting ? "cup.and.saucer.fill" : "scope").foregroundStyle(c)
            } compactTrailing: {
                Clock(s: s).font(.num(14)).foregroundStyle(c).frame(maxWidth: 52)
            } minimal: {
                Image(systemName: s.paused ? "pause.fill" : s.resting ? "cup.and.saucer.fill" : "scope").foregroundStyle(c)
            }
            .widgetURL(URL(string: "bearing://focus"))
            .keylineTint(c)
        }
    }
}

/// The ticking clock: counts on the system side, so the app never has to push every second.
private struct Clock: View {
    var s: FocusAttributes.ContentState
    var body: some View {
        if s.paused { Text(s.frozen) }
        else if let end = s.ends { Text(timerInterval: Date.now...max(end, .now), countsDown: true).multilineTextAlignment(.trailing) }
        else { Text(s.started, style: .timer).multilineTextAlignment(.trailing) }
    }
}

private struct Bar: View {
    var s: FocusAttributes.ContentState; var c: Color
    var body: some View {
        if let end = s.ends, !s.paused {
            ProgressView(timerInterval: end.addingTimeInterval(-s.length)...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(c)
        } else {
            ProgressView(value: 0).tint(c).opacity(s.paused ? 0.5 : 0)
        }
    }
}

private struct LockFocus: View {
    var s: FocusAttributes.ContentState
    var body: some View {
        let c = Color(hexString: s.color)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.paused ? "PAUSED" : s.resting ? "BREAK" : "FOCUSING").font(.ui(11, .bold)).foregroundStyle(c)
                    Text(s.title).font(.ui(17, .semibold)).foregroundStyle(.white).lineLimit(1)
                }
                Spacer()
                Clock(s: s).font(.num(34)).foregroundStyle(.white).frame(maxWidth: 140, alignment: .trailing)
            }
            Bar(s: s, c: c)
            if !s.round.isEmpty { Text(s.round).font(.ui(12)).foregroundStyle(.white.opacity(0.7)) }
        }
    }
}
