import SwiftUI
#if os(iOS)
import FamilyControls
#endif
import Charts
import UniformTypeIdentifiers

// MARK: - Shared bits

extension View {
    /// The app's raised surface: white card, hairline, soft shadow, optional color bar on the left.
    func surface(_ radius: CGFloat = 14, accent: Color? = nil) -> some View {
        background {
            ZStack(alignment: .leading) {
                Color.surface
                if let accent { accent.frame(width: 4) }
            }.clipShape(.rect(cornerRadius: radius))
        }
        .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.primary.opacity(0.06)))
        .shadow(color: .black.opacity(0.03), radius: 12, y: 3)
    }
}
struct PillButton: ButtonStyle {
    var color: Color? = nil
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size
    func makeBody(configuration c: Configuration) -> some View {
        let big = size == .large
        c.label.font(big ? .body.weight(.semibold) : .callout.weight(.semibold))
            .foregroundStyle(color == nil ? Color.onBrand : .white)
            .padding(.horizontal, big ? 22 : 14).padding(.vertical, big ? 11 : 6)
            .background(color ?? .brand, in: .capsule).contentShape(.capsule)
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(c.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.1), value: c.isPressed)
    }
}
struct GoalBar: View {
    let value: Double, color: Color
    var body: some View {
        Capsule().fill(color.wash).overlay(alignment: .leading) {
            GeometryReader { g in
                if value > 0 { Capsule().fill(color).frame(width: max(g.size.height, g.size.width * min(1, value))) }
            }
        }.frame(height: 6)
    }
}
struct GoalTag: View {
    let goal: Goal
    var body: some View {
        let c = goalColor(goal.color)
        HStack(spacing: 4) { Circle().fill(c).frame(width: 6, height: 6); Text(goal.title).lineLimit(1) }
            .font(.app(.caption).weight(.medium)).foregroundStyle(c.ink)
            .padding(.horizontal, 7).padding(.vertical, 2).background(c.wash, in: .capsule)
    }
}
struct PlanRow<T: View>: View {
    let title: String, time: String, color: Color
    @ViewBuilder var trailing: T
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.app(.callout).weight(.medium)).lineLimit(1)
                Text(time).font(.app(.caption)).opacity(0.8)
            }.foregroundStyle(color.ink)
            Spacer()
            trailing
        }
        .padding(.horizontal, 10).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
        .background(color.wash, in: .rect(cornerRadius: 8))
    }
}
struct Card<C: View>: View {
    var title: String? = nil
    var accent: Color? = nil
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title { Text(L(title)).font(.subheading) }
            content
        }
        .padding(24).frame(maxWidth: .infinity, alignment: .leading)
        .surface(20, accent: accent)
    }
}
struct Pill: View {
    let status: GoalStatus
    var body: some View {
        Text(L(status.label)).font(.app(.caption).weight(.medium)).padding(.horizontal, 8).padding(.vertical, 2)
            .foregroundStyle(status.color).background(status.color.opacity(0.14), in: .capsule)
    }
}
struct Scroll<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 24) { content }.padding(.horizontal, 40).padding(.vertical, 32).frame(maxWidth: 1000, alignment: .leading).frame(maxWidth: .infinity) }
    }
}
struct ErrorText: View {
    let text: String?
    var body: some View { if let text, !text.isEmpty { Label(text, systemImage: "exclamationmark.triangle").font(.app(.callout)).foregroundStyle(.red).textSelection(.enabled) } }
}
struct GoalPicker: View {
    var label = "Goal"
    @Binding var goal: UUID?
    var body: some View {
        Dropdown(label, selection: $goal, options: [Opt("No goal", UUID?.none)] + Store.shared.goals.map { Opt($0.title, UUID?.some($0.id), goalColor($0.color)) })
    }
}
struct GoalStrip: View {
    @State private var store = Store.shared
    var body: some View {
        let goals = store.goals.filter { $0.tier != .support }
        if store.goals.isEmpty {
            Card {
                Text("Start with what matters.").font(.subheading)
                Text("Bearing works best with one to three goals for this season.").foregroundStyle(.secondary)
                HStack {
                    Button("Set Up Your Season") { Nav.shared.seasonSetup = true }.buttonStyle(PillButton())
                    Button("Talk It Through with the Coach") { Coach.startInterview() }
                }
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                ForEach(goals) { g in
                    Button { Nav.shared.page = .goals } label: {
                        let c = goalColor(g.color)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(g.title).font(.app(.headline)).lineLimit(1)
                                if g.tier != .core { Text(L(g.tier.rawValue)).font(.app(.caption2).weight(.semibold)).foregroundStyle(.secondary) }
                                Spacer(minLength: 4)
                                Pill(status: g.status)
                            }
                            GoalBar(value: g.weeklyHours > 0 ? store.plannedHours(goal: g.id) / g.weeklyHours : 0, color: c)
                            Text("\(String(format: "%.1f", store.plannedHours(goal: g.id))) of \(String(format: "%g", g.weeklyHours))h planned · \(hm(store.focused(goal: g.id, since: Date().startOfWeek))) focused")
                                .font(.app(.caption)).foregroundStyle(.secondary)
                            Text("Plan strength \(store.planStrength(g))").font(.app(.caption)).foregroundStyle(.secondary)
                        }
                        .padding(14).padding(.leading, 2).frame(maxWidth: .infinity, alignment: .leading)
                        .surface(12, accent: c)
                        .contentShape(.rect)
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}
/// Streams one coach reply into a card, with an error state and a way to carry on in chat.
struct CoachBrief: View {
    let title: String, button: String, prompt: String
    @State private var text = ""
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        Card(title: title) {
            if !text.isEmpty { Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            ErrorText(text: error)
            HStack {
                Button(L(busy ? "Thinking…" : (text.isEmpty ? button : "Ask Again"))) { run() }.disabled(busy)
                if !text.isEmpty {
                    Button("Chat with Coach") {
                        Store.shared.data.chat.append(ChatMsg(role: "assistant", text: text)); Nav.shared.page = .coach
                    }
                }
            }
        }
    }
    private func run() {
        busy = true; error = nil; text = ""
        Task {
            do { try await AI.stream(system: Coach.system, messages: [ChatMsg(role: "user", text: prompt)]) { text += $0 } }
            catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

// MARK: - Today

struct GoalsPage: View {
    @State private var store = Store.shared
    @State private var editing: Goal?
    @State private var reviewing = false
    @State private var error: String?
    var body: some View {
        @Bindable var s = store
        Scroll {
            Card(title: "Compass") {
                Text("What matters most to you, whatever this season brings.").font(.app(.caption)).foregroundStyle(.secondary)
                TextField("For example: do work I'm proud of and stay close to my family", text: $s.data.compass, axis: .vertical).field().lineLimit(2...4)
            }
            Card(title: "Season") {
                HStack(spacing: 16) {
                    TextField("Name", text: $s.data.seasonName).field().frame(maxWidth: 220)
                    DatePicker("Starts", selection: $s.data.seasonStart, displayedComponents: .date)
                    Step("\(s.data.seasonWeeks) weeks", value: $s.data.seasonWeeks, in: 4...26)
                }
                HStack {
                    Text("Day \(store.seasonDay) of \(s.data.seasonWeeks * 7), ending \(store.seasonEnd.formatted(date: .abbreviated, time: .omitted)).").font(.app(.caption)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Plan a New Season") { Nav.shared.seasonSetup = true }
                }
            }
            HStack {
                Text("Goals").font(.heading)
                Spacer()
                Button("Set Goals with the Coach") { Coach.startInterview() }
                Button(reviewing ? "Reviewing…" : "Review with Coach") {
                    reviewing = true; error = nil
                    Task { do { try await Coach.reviewGoals() } catch { self.error = error.localizedDescription }; reviewing = false }
                }.disabled(reviewing || store.goals.isEmpty)
                Button("Add Goal") { editing = Goal(color: store.data.goals.count) }.buttonStyle(PillButton())
            }
            ErrorText(text: error)
            if store.goals.count > 3 {
                Label("You have \(store.goals.count) goals. Three or fewer tend to get done. Which could wait until next season?", systemImage: "exclamationmark.bubble").foregroundStyle(.orange)
            }
            ForEach(store.goals) { g in
                Card(accent: goalColor(g.color)) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(g.title).font(.subheading)
                        Pill(status: g.status)
                        Spacer()
                        Text("Plan strength \(store.planStrength(g))").font(.app(.caption)).foregroundStyle(.secondary)
                        Button("Edit") { editing = g }
                    }
                    if !g.metric.isEmpty { Text("Done when: \(g.metric)").foregroundStyle(.secondary) }
                    if !g.coachNote.isEmpty { Text(g.coachNote).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(g.status.color.opacity(0.1), in: .rect(cornerRadius: 8)) }
                    Trajectory(goal: g).frame(height: 120)
                }
            }
        }
        .sheet(item: $editing) { g in GoalEditor(goal: g) }
    }
}
/// Weekly focus hours across the season against the weekly target.
struct Trajectory: View {
    let goal: Goal
    @State private var store = Store.shared
    var body: some View {
        let start = store.data.seasonStart, weeks = store.data.seasonWeeks
        let hours = (0..<weeks).map { i -> (Int, Double) in
            let a = start.adding(days: i * 7), b = a.adding(days: 7)
            return (i + 1, store.data.sessions.filter { $0.goalID == goal.id && $0.start >= a && $0.start < b }.reduce(0) { $0 + $1.seconds } / 3600)
        }
        let target = goal.weeklyHours, top = max(target * 1.4, (hours.map(\.1).max() ?? 0) * 1.1)
        Chart {
            RectangleMark(yStart: .value("From", target), yEnd: .value("To", top)).foregroundStyle(GoalStatus.onTrack.color.opacity(0.1))
            RectangleMark(yStart: .value("From", target / 2), yEnd: .value("To", target)).foregroundStyle(GoalStatus.adjust.color.opacity(0.1))
            RectangleMark(yStart: .value("From", 0), yEnd: .value("To", target / 2)).foregroundStyle(GoalStatus.offTrack.color.opacity(0.08))
            ForEach(hours, id: \.0) { BarMark(x: .value("Week", $0.0), y: .value("Hours", $0.1), width: .fixed(14)).foregroundStyle(goalColor(goal.color)).cornerRadius(3) }
            RuleMark(y: .value("Target", goal.weeklyHours)).foregroundStyle(.secondary).lineStyle(.init(lineWidth: 1, dash: [4, 3]))
                .annotation(position: .top, alignment: .trailing, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) { Text("Target \(String(format: "%g", goal.weeklyHours))h").font(.app(.caption2)).foregroundStyle(.secondary) }
        }
        .chartXScale(domain: 0...(weeks + 1)).chartYScale(domain: 0...top)
        .chartXAxis { AxisMarks(values: .stride(by: 2)) }
        .accessibilityLabel("Weekly focus hours for \(goal.title)")
    }
}
struct GoalEditor: View {
    @State var goal: Goal
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            TextField("Goal", text: $goal.title)
            TextField("Why it matters", text: $goal.why, axis: .vertical)
            TextField("Done when", text: $goal.metric)
            Step("\(String(format: "%g", goal.weeklyHours)) hours a week", value: $goal.weeklyHours, in: 0.5...60, step: 0.5)
            LabeledContent("Color") {
                HStack(spacing: 8) {
                    ForEach(0..<8, id: \.self) { i in
                        Button { goal.color = i } label: {
                            Circle().fill(goalColor(i)).frame(width: 20, height: 20).overlay {
                                if abs(goal.color) % 8 == i { Image(systemName: "checkmark").font(.app(.caption2).bold()).foregroundStyle(.white) }
                            }
                        }.buttonStyle(.plain).accessibilityLabel(goalColorNames[i]).accessibilityAddTraits(abs(goal.color) % 8 == i ? .isSelected : [])
                    }
                }
            }
            TextField("Notes and next actions", text: $goal.notes, axis: .vertical).lineLimit(3...8)
        }
        .formStyle(.grouped).environment(\.fillRow, true).frame(width: 460)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    let s = Store.shared
                    if let i = s.data.goals.firstIndex(where: { $0.id == goal.id }) { s.data.goals[i] = goal } else { s.data.goals.append(goal) }
                    dismiss()
                }.disabled(goal.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if Store.shared.data.goals.contains(where: { $0.id == goal.id }) {
                ToolbarItem(placement: .destructiveAction) {
                    Button("Archive") { if let i = Store.shared.data.goals.firstIndex(where: { $0.id == goal.id }) { Store.shared.data.goals[i].archived = true }; dismiss() }
                }
            }
        }
    }
}
extension Coach {
    static func startInterview() {
        let s = Store.shared
        s.data.chat.append(ChatMsg(role: "assistant", text: "Let's find what deserves this season. If this season went really well, what would be different when it ends? Answer however you like. I'll ask a few follow-ups, then you can turn this chat into goals."))
        Nav.shared.page = .coach
    }
}

// MARK: - Tasks

struct TaskBlockMenu: View {
    let task: TaskItem
    var body: some View {
        Menu {
            let s = Store.shared
            ForEach([30, 60, 90, 120], id: \.self) { m in
                let slot = s.nextFreeSlot(minutes: m)
                Button("\(m) min, \(slot.formatted(.dateTime.weekday().hour().minute()))") { s.block(task: task, at: slot, minutes: m) }
            }
            Divider()
            Button("Choose on the Week…") { Nav.shared.page = .week }
        } label: { Label("Time Block", systemImage: "calendar.badge.plus") }
        .fixedSize()
        #if os(iOS)
        .labelStyle(.iconOnly).buttonStyle(.borderless)
        #endif
    }
}
// MARK: - Week (time blocking)

func hhmm(_ d: Date, in z: TimeZone = .current) -> String { let c = Calendar.current.dateComponents(in: z, from: d); return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0) }

/// The calendar: one day beside what actually happened, or the whole week.
struct WeekPage: View {
    var dayMode = false
    @State private var store = Store.shared
    @State private var start = Date().startOfDay
    @State private var editing: Block?
    @State private var draft: DraftBox?
    @State private var planning = false
    @State private var error: String?
    static let hourH: CGFloat = 52, firstHour = 0, lastHour = 24, gutter: CGFloat = 52
    private var first: Date { dayMode ? start : start.startOfWeek }
    private var days: [Date] { (0..<(dayMode ? 1 : 7)).map { first.adding(days: $0) } }
    private var isCurrent: Bool { dayMode ? Calendar.current.isDateInToday(start) : first == Date().startOfWeek }
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 6) {
                    round("chevron.left", dayMode ? "Previous day" : "Previous week") { start = start.adding(days: dayMode ? -1 : -7) }
                    round("chevron.right", dayMode ? "Next day" : "Next week") { start = start.adding(days: dayMode ? 1 : 7) }
                    Button(dayMode ? "Today" : "This week") { start = Date().startOfDay }.buttonStyle(QuietButton()).disabled(isCurrent)
                    if !store.undos.isEmpty { round("arrow.uturn.backward", "Undo schedule change") { store.undoSchedule() }.keyboardShortcut("z", modifiers: [.command, .option]) }
                    Spacer()
                    #if os(macOS)
                    IconButton(icon: store.data.prefs.blockDuringFocus ? "shield.fill" : "shield", label: "Block distractions while focusing", on: store.data.prefs.blockDuringFocus, does: "Block distractions", important: true) { store.data.prefs.blockDuringFocus.toggle() }
                    let planLabel = "Plan with Coach"
                    #else
                    let planLabel = "Plan"
                    #endif
                    Button(L(planning ? "Planning…" : planLabel)) {
                        planning = true; error = nil
                        Task { do { draft = DraftBox(draft: try await Coach.draftWeek()) } catch { self.error = error.localizedDescription }; planning = false }
                    }.buttonStyle(PillButton()).disabled(planning).hint(planLabel, does: "Draft today's plan", important: true)
                }
                title
            }.padding(.horizontal, 14).frame(height: 54)
            ErrorText(text: error).padding(.horizontal, 14)
            if !dayMode { dayHeader }
            else {
                HStack(spacing: 0) {
                    Color.clear.frame(width: Self.gutter, height: 1)
                    Text("Planned").frame(maxWidth: .infinity)
                    Text("Actual").frame(maxWidth: .infinity)
                }.font(.app(.caption).weight(.medium)).foregroundStyle(.secondary).padding(.bottom, 6)
            }
            Divider()
            ScrollViewReader { proxy in
                ScrollView { grid }
                    .onAppear { DispatchQueue.main.async { proxy.scrollTo(max(0, Calendar.current.component(.hour, from: Date()) - 2), anchor: .top) } }   // async: on iPad the first layout isnt done yet
            }
        }
        .sheet(item: $editing) { BlockEditor(block: $0) }
        .sheet(item: $draft) { PlanSheet(draft: $0.draft) }
        .onAppear { if dayMode, let d = Nav.shared.jump { start = d; Nav.shared.jump = nil } }
    }
    private func round(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12))).contentShape(.circle)
        }.buttonStyle(.plain).hint(label, important: true).accessibilityLabel(L(label))
    }
    @ViewBuilder private var title: some View {
        if dayMode {
            HStack(spacing: 6) {
                Text(start.formatted(.dateTime.weekday(.abbreviated))).font(.app(size: 15, weight: .semibold))
                Text(start.formatted(.dateTime.day())).font(.app(size: 13, weight: .bold)).foregroundStyle(isCurrent ? .white : .primary)
                    .frame(minWidth: 24, minHeight: 24).background(isCurrent ? Color.now : .clear, in: .circle)
            }
        } else {
            Text("\(first.formatted(.dateTime.month(.abbreviated).day())) – \(first.adding(days: 6).formatted(.dateTime.month(.abbreviated).day()))").font(.app(size: 15, weight: .semibold))
        }
    }
    private var dayHeader: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.gutter, height: 1)
            ForEach(days, id: \.self) { d in
                let isToday = Calendar.current.isDateInToday(d)
                HStack(spacing: 4) {
                    Text(d.formatted(.dateTime.weekday(.abbreviated))).font(.app(.caption)).foregroundStyle(.secondary)
                    Text(d.formatted(.dateTime.day())).font(.app(.caption).weight(.semibold)).foregroundStyle(isToday ? .white : .primary)
                        .frame(minWidth: 20, minHeight: 20).background(isToday ? Color.now : .clear, in: .circle)
                }.frame(maxWidth: .infinity).padding(.bottom, 6)
            }
        }
    }
    private var grid: some View {
        GeometryReader { geo in
            let colW = (geo.size.width - Self.gutter) / CGFloat(dayMode ? 2 : 7)
            HStack(spacing: 0) {
                TimelineView(.periodic(from: .now, by: 60)) { t in
                    let nowY = days.contains(where: Calendar.current.isDateInToday) ? DayColumn.y(t.date) : -100
                    VStack(spacing: 0) {
                        ForEach(Self.firstHour..<Self.lastHour, id: \.self) { h in
                            Text(h == 0 ? "" : String(format: "%02d:00", h)).font(.app(.caption2)).monospacedDigit().foregroundStyle(.secondary)
                                .opacity(abs(nowY - CGFloat(h - Self.firstHour) * Self.hourH) < 12 ? 0 : 1)   // the now badge sits here
                                .frame(width: Self.gutter - 8, height: Self.hourH, alignment: .topTrailing).offset(y: -6).id(h)
                                .overlay(alignment: .topTrailing) {   // the same hour in the second time zone
                                    if h > 0, let z = Store.shared.data.prefs.zone.flatMap(TimeZone.init(identifier:)), let d = days.first {
                                        Text(hhmm(d.startOfDay.addingTimeInterval(Double(h) * 3600), in: z)).font(.app(size: 9)).monospacedDigit().foregroundStyle(.tertiary).offset(y: 8)
                                    }
                                }
                        }
                    }
                }.padding(.trailing, 8)
                ForEach(days, id: \.self) { d in DayColumn(day: d, colW: colW, editing: $editing).frame(width: colW) }
                if dayMode { ActualGrid(day: start, colW: colW).frame(width: colW) }
            }
            .overlay(alignment: .topLeading) {
                if days.contains(where: Calendar.current.isDateInToday) {
                    TimelineView(.periodic(from: .now, by: 60)) { t in
                        Text(hhmm(t.date)).font(.app(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 4).padding(.vertical, 1).background(Color.now, in: .rect(cornerRadius: 4))
                            .frame(width: Self.gutter - 4, alignment: .trailing).offset(y: DayColumn.y(t.date) - 8).allowsHitTesting(false)
                    }
                }
            }
        }
        .frame(height: CGFloat(Self.lastHour - Self.firstHour) * Self.hourH)
    }
}

/// Focus sessions and check-ins laid on the same time grid as the plan.
struct ActualGrid: View {
    let day: Date, colW: CGFloat
    @State private var store = Store.shared
    var body: some View {
        let sessions = store.data.sessions.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
        let checkIns = (store.data.checkIns ?? []).filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
        // Short entries are drawn taller than they lasted, so neighbours that would overlap sit side by side.
        let least = 22 / WeekPage.hourH * 3600
        let lanes = DayColumn.lanes(sessions.map { ($0.id.uuidString, $0.start, $0.start.addingTimeInterval(max(least, $0.seconds))) }
            + checkIns.map { ($0.id.uuidString, $0.start, $0.start.addingTimeInterval(max(least, $0.seconds))) })
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(WeekPage.firstHour..<WeekPage.lastHour, id: \.self) { _ in Color.clear.frame(height: WeekPage.hourH).overlay(alignment: .top) { Divider() } }
            }.overlay(alignment: .leading) { Divider() }
            if sessions.isEmpty && checkIns.isEmpty {
                Text("As you make progress, what you actually did will appear here.").font(.app(.callout)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(width: colW - 40).offset(x: 20, y: DayColumn.y(Date()) + 16)
            }
            ForEach(sessions) { s in
                let c = store.tint(goal: s.goalID, task: s.taskID)
                let top = DayColumn.y(s.start), h = max(22, DayColumn.y(s.start.addingTimeInterval(s.seconds)) - top)
                let (lane, n) = lanes[s.id.uuidString] ?? (0, 1), w = (colW - 8) / CGFloat(n)
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.title).font(.app(.caption).weight(.semibold)).lineLimit(1)
                        if h > 34 { Text("\(hhmm(s.start)) - \(hhmm(s.start.addingTimeInterval(s.seconds)))").font(.app(.caption2)).opacity(0.8) }
                    }
                    Spacer(minLength: 0)
                    if let a = s.activity { Text("\(Tracker.breakdown(a, intention: s.title).score)%").font(.app(.caption2).weight(.bold)).padding(.horizontal, 5).padding(.vertical, 1).background(.white.opacity(0.7), in: .capsule) }
                }
                .foregroundStyle(c.ink).padding(6).frame(width: w - (n > 1 ? 2 : 0), height: h, alignment: .topLeading)
                .background(c.wash, in: .rect(cornerRadius: 8)).offset(x: 4 + CGFloat(lane) * w, y: top)
            }
            ForEach(checkIns) { s in
                let c = s.goalID == nil ? Color.gray : store.tint(goal: s.goalID, task: nil)
                let top = DayColumn.y(s.start), h = max(22, DayColumn.y(s.end) - top)
                let (lane, n) = lanes[s.id.uuidString] ?? (0, 1), w = (colW - 8) / CGFloat(n)
                Button { Nav.shared.checkIn = s } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.title).font(.app(.caption).weight(.semibold)).lineLimit(1)
                        if h > 34 { Text("\(hhmm(s.start)) - \(hhmm(s.end))").font(.app(.caption2)).opacity(0.8) }
                    }
                    .foregroundStyle(c.ink).padding(.horizontal, 6).padding(.vertical, 4).frame(width: w - (n > 1 ? 2 : 0), height: h, alignment: .topLeading)
                    .background(c.wash, in: .rect(cornerRadius: 8)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel("\(s.title), \(hhmm(s.start)) to \(hhmm(s.end)), counts to \(store.goal(s.goalID)?.title ?? "nothing important")")
                .offset(x: 4 + CGFloat(lane) * w, y: top)
            }
        }
    }
}
struct DraftBox: Identifiable { let id = UUID(); let draft: PlanDraft }

struct DayColumn: View {
    let day: Date, colW: CGFloat
    @Binding var editing: Block?
    @State private var store = Store.shared
    @State private var cal = CalendarService.shared
    @State private var slot: Int?
    private func y(_ d: Date) -> CGFloat { Self.y(d) }
    static func y(_ d: Date) -> CGFloat {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (CGFloat(c.hour ?? 0) + CGFloat(c.minute ?? 0) / 60 - CGFloat(WeekPage.firstHour)) * WeekPage.hourH
    }
    /// Side-by-side lanes for overlapping items: id -> (lane, lanes in its overlap group).
    static func lanes(_ items: [(String, Date, Date)]) -> [String: (Int, Int)] {
        var out: [String: (Int, Int)] = [:], group: [(String, Int)] = [], ends: [Date] = [], groupEnd = Date.distantPast
        func flush() { for (id, l) in group { out[id] = (l, ends.count) }; group = []; ends = [] }
        for (id, s, e) in items.sorted(by: { $0.1 < $1.1 }) {
            if s >= groupEnd { flush() }
            if let l = ends.firstIndex(where: { $0 <= s }) { ends[l] = e; group.append((id, l)) } else { ends.append(e); group.append((id, ends.count - 1)) }
            groupEnd = max(groupEnd, e)
        }
        flush(); return out
    }
    private func date(atY v: CGFloat) -> Date {
        day.addingTimeInterval(Double(WeekPage.firstHour + max(0, Int(v / WeekPage.hourH))) * 3600)   // whole-hour slots
    }
    var body: some View {
        let _ = cal.revision
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(WeekPage.firstHour..<WeekPage.lastHour, id: \.self) { _ in
                    Rectangle().fill(.clear).frame(height: WeekPage.hourH).overlay(alignment: .top) { Divider() }
                }
            }
            .overlay(alignment: .leading) { Divider() }
            .contentShape(.rect)
            .gesture(SpatialTapGesture(count: 2).onEnded { v in
                let s = date(atY: v.location.y)
                editing = store.addBlock(Block(title: "New block", start: s, end: s.addingTimeInterval(3600)))
            })
            .onDrop(of: [.text], delegate: HourDrop(slot: $slot) { id, y in
                if let t = store.task(id) { withAnimation(.spring(duration: 0.25, bounce: 0)) { store.block(task: t, at: date(atY: y)) } }
            })
            if let slot {
                RoundedRectangle(cornerRadius: 8).fill(Color.action.opacity(0.1))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.action.opacity(0.5), style: .init(lineWidth: 1, dash: [4, 3])) }
                    .overlay(alignment: .topLeading) { Text(hhmm(date(atY: CGFloat(slot) * WeekPage.hourH))).font(.app(.caption2).weight(.semibold)).foregroundStyle(Color.action).padding(5) }
                    .frame(width: colW - 6, height: WeekPage.hourH - 2).offset(x: 3, y: CGFloat(slot) * WeekPage.hourH + 1)
                    .allowsHitTesting(false).transition(.opacity)
            }
            let events = cal.events(from: day, to: day.adding(days: 1)).filter { !$0.allDay }
            let blocks = store.blocks(on: day)
            let lane = Self.lanes(events.map { ($0.id, $0.start, $0.end) } + blocks.map { ($0.id.uuidString, $0.start, $0.end) })
            ForEach(events) { e in
                let c = store.linkTint(store.eventGoal(e)) ?? e.color
                let l = lane[e.id] ?? (0, 1), w = colW / CGFloat(l.1)
                EventChip(event: e, color: c, short: y(e.end) - y(e.start) <= 34)
                    .frame(width: w - 6, height: max(18, y(e.end) - y(e.start) - 2), alignment: .topLeading)
                    .offset(x: 3 + CGFloat(l.0) * w, y: y(e.start) + 1)
            }
            ForEach(blocks) { b in BlockView(block: b, colW: colW, top: y(b.start), height: y(b.end) - y(b.start), lane: lane[b.id.uuidString] ?? (0, 1), editing: $editing) }
            if Calendar.current.isDateInToday(day) {
                TimelineView(.periodic(from: .now, by: 60)) { t in
                    Rectangle().fill(Color.now).frame(width: colW, height: 1.5)
                        .overlay(alignment: .leading) { Circle().fill(Color.now).frame(width: 7, height: 7).offset(x: -3) }
                        .offset(y: y(t.date)).allowsHitTesting(false)
                }
            }
        }
    }
}
/// Drop target that reports the hour under the pointer so the slot can light up.
struct HourDrop: DropDelegate {
    @Binding var slot: Int?
    let drop: (UUID, CGFloat) -> Void
    private func hour(_ i: DropInfo) -> Int { max(0, min(WeekPage.lastHour - WeekPage.firstHour - 1, Int(i.location.y / WeekPage.hourH))) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        let h = hour(info); if slot != h { withAnimation(.snappy(duration: 0.12)) { slot = h } }
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { withAnimation(.easeOut(duration: 0.12)) { slot = nil } }
    func performDrop(info: DropInfo) -> Bool {
        let y = CGFloat(hour(info)) * WeekPage.hourH; slot = nil
        guard let p = info.itemProviders(for: [.text]).first else { return false }
        _ = p.loadObject(ofClass: NSString.self) { s, _ in
            if let s = s as? String, let id = UUID(uuidString: s) { DispatchQueue.main.async { drop(id, y) } }
        }
        return true
    }
}

/// Details that appear after resting the pointer on an item, and leave with it.
struct HoverPeek<P: View>: ViewModifier {
    var active = true
    @ViewBuilder let peek: () -> P
    @State private var shown = false
    @State private var wait: Task<Void, Never>?
    func body(content: Content) -> some View {
        content
            .onHover { inside in
                wait?.cancel()
                if inside { wait = Task { try? await Task.sleep(for: .milliseconds(450)); if !Task.isCancelled { shown = true } } } else { shown = false }
            }
            .popover(isPresented: Binding(get: { shown && active }, set: { shown = $0 }), arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 6) { peek() }.padding(12).frame(width: 240, alignment: .leading)
            }
    }
}
struct PeekRow: View {
    let icon: String, text: String
    var body: some View { Label(text, systemImage: icon).font(.app(.callout)).foregroundStyle(.secondary).lineLimit(2) }
}
func span(_ a: Date, _ b: Date) -> String { "\(hhmm(a)) – \(hhmm(b)) · \(hm(b.timeIntervalSince(a)))" }

struct BlockView: View {
    let block: Block, colW: CGFloat, top: CGFloat, height: CGFloat
    var lane = (0, 1)
    @Binding var editing: Block?
    private var w: CGFloat { colW / CGFloat(lane.1) }
    private var x: CGFloat { 3 + CGFloat(lane.0) * w }
    @State private var store = Store.shared
    @State private var drag = CGSize.zero      // follows the pointer 1:1
    @State private var moving = false
    @State private var grow: CGFloat = 0
    @State private var detail = false
    private static let step = WeekPage.hourH   // one-hour slots
    private func snap(_ v: CGFloat) -> CGFloat { (v / Self.step).rounded() * Self.step }
    private var target: CGSize { CGSize(width: (drag.width / colW).rounded() * colW, height: snap(drag.height)) }
    var body: some View {
        let c = store.tint(goal: block.goalID, task: block.taskID)
        let h = max(18, height + grow - 2)
        ZStack(alignment: .topLeading) {
            if moving {   // where it will land
                RoundedRectangle(cornerRadius: 8).strokeBorder(c.opacity(0.7), style: .init(lineWidth: 1.5, dash: [4, 3]))
                    .background(c.opacity(0.08), in: .rect(cornerRadius: 8))
                    .frame(width: w - 6, height: h).offset(x: x + target.width, y: top + 1 + target.height)
                    .allowsHitTesting(false)
            }
            card(c, h)
                .scaleEffect(moving ? 1.03 : 1)
                .shadow(color: .black.opacity(moving ? 0.18 : 0), radius: moving ? 10 : 0, y: moving ? 6 : 0)
                .animation(.snappy(duration: 0.15), value: moving)
                .offset(x: x + drag.width, y: top + 1 + drag.height)
        }
        .zIndex(moving ? 1 : 0)
    }
    private func card(_ c: Color, _ h: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                if let e = block.energy { Image(systemName: e == .energizing ? "bolt.fill" : "battery.25percent").font(.system(size: 8)).accessibilityLabel(e.rawValue) }
                Text(block.title).font(.app(.caption).weight(.semibold)).lineLimit(2)
            }
            if height > 34 { Text("\(hhmm(block.start)) - \(hhmm(block.end))").font(.app(.caption2)).opacity(0.8) }
            Spacer(minLength: 0)
        }
        .foregroundStyle(c.ink)
        .padding(6)
        .frame(width: w - 6, height: h, alignment: .topLeading)
        .background(Color.surface, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).fill(c.opacity(0.22)).allowsHitTesting(false) }
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 3).padding(.vertical, 4).padding(.leading, 2).allowsHitTesting(false) }
        .popover(isPresented: $detail, arrowEdge: .trailing) { BlockDetail(block: block, editing: $editing, shown: $detail) }
        .overlay(alignment: .bottom) {
            Color.clear.frame(height: 8).contentShape(.rect)
                #if os(macOS)
                .onHover { $0 ? NSCursor.resizeUpDown.push() : NSCursor.pop() }
                #endif
                .gesture(DragGesture(coordinateSpace: .global)
                    .onChanged { v in withAnimation(.snappy(duration: 0.12)) { grow = max(Self.step - height, snap(v.translation.height)) } }
                    .onEnded { _ in
                        var b = block; b.end = b.end.addingTimeInterval(Double(grow / Self.step) * 3600); grow = 0
                        store.updateBlock(b)
                    })
        }
        .contentShape(.rect)
        .onTapGesture(count: 2) { editing = block }
        .onTapGesture { detail = true }
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { drag = $0.translation; if !moving { moving = true; NSCursor.closedHand.push() } }
            .onEnded { _ in
                NSCursor.pop()
                let t = target, days = Int((t.width / colW).rounded()), secs = Double(t.height / Self.step) * 3600
                var b = block
                b.start = b.start.adding(days: days).addingTimeInterval(secs); b.end = b.end.adding(days: days).addingTimeInterval(secs)
                withAnimation(.spring(duration: 0.25, bounce: 0)) { moving = false; drag = .zero; if t != .zero { store.updateBlock(b) } }
            })
        .contextMenu {
            Button("Start Focus") { Focus.shared.begin(title: block.title, goal: block.goalID, task: block.taskID); Nav.shared.page = .focus }
            Button("Edit…") { editing = block }
            Divider()
            ForEach([Energy.energizing, .draining], id: \.self) { e in
                Toggle(L(e.rawValue.capitalized), isOn: Binding(get: { block.energy == e }, set: { var b = block; b.energy = $0 ? e : nil; store.updateBlock(b) }))
                    .keyboardShortcut(KeyEquivalent(e == .energizing ? "e" : "d"), modifiers: [])
                    .toggleStyle(.automatic)   // menus can't draw the app-wide SwitchToggle
            }
            Divider()
            Button("Delete", role: .destructive) { store.deleteBlock(block) }
        }
    }
}
struct BlockEditor: View {
    @State var block: Block
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            TextField("Title", text: $block.title)
            GoalPicker(goal: $block.goalID)
            DatePicker("Starts", selection: $block.start)
            DatePicker("Ends", selection: $block.end, in: block.start...)
        }
        .formStyle(.grouped).environment(\.fillRow, true).frame(width: 400)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .destructiveAction) { Button("Delete") { Store.shared.deleteBlock(block); dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { Store.shared.updateBlock(block); dismiss() } }
        }
    }
}
struct PlanSheet: View {
    @State var draft: PlanDraft
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Suggested Week").font(.heading)
            if let s = draft.summary { Text(s).foregroundStyle(.secondary) }
            List($draft.changes) { $c in
                Toggle(isOn: $c.keep) {
                    VStack(alignment: .leading) {
                        Text("\(c.action.capitalized): \(c.title)").font(.app(.headline))
                        Text([c.day, c.start, c.minutes.map { "\($0) min" }].compactMap { $0 }.joined(separator: " · ")).font(.app(.caption))
                        if let r = c.reason { Text(r).font(.app(.caption)).foregroundStyle(.secondary) }
                    }
                }
            }.toggleStyle(CheckToggle()).frame(minHeight: 280)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply Selected") { Coach.apply(draft.changes); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 540, height: 500)
    }
}

// MARK: - Focus

struct TimerButtons: View {
    @State private var focus = Focus.shared
    var body: some View {
        HStack {
            if let e = focus.exitAt {
                TimelineView(.periodic(from: .now, by: 1)) { t in Text("Ending in \(max(0, Int(e.timeIntervalSince(t.date))))s").monospacedDigit() }
                Button("Stay Focused") { focus.cancelExit() }.buttonStyle(PillButton())
            } else {
                if focus.phase == .rest { Button("Skip Break") { focus.skipBreak() } }
                else { Button(focus.paused ? "Resume" : "Pause") { focus.togglePause() } }
                Button("End Session") { focus.requestStop() }
            }
        }
    }
}
struct FocusPage: View {
    @State private var more = false
    @State private var suggesting = false
    @State private var focus = Focus.shared
    @State private var store = Store.shared
    var body: some View {
        @Bindable var s = store
        @Bindable var f = focus
        let tint = store.goal(focus.goalID).map { goalColor($0.color) } ?? Color.brand
        let ring = focus.phase == .rest && focus.active ? goalPalette[4] : tint
        Scroll {
            VStack(spacing: 22) {
                VStack(spacing: 18) {
                    if focus.active {
                        Text(focus.phase == .rest ? "Break" : (focus.title.isEmpty ? "Focus" : focus.title)).font(.subheading)
                    } else {
                        Segments(selection: Binding(get: { s.data.prefs.timerMode }, set: { s.data.prefs.timerMode = $0 }), options: TimerMode.allCases.map { Opt($0.rawValue, $0) }).frame(maxWidth: 340)
                        HStack {
                            TextField("What are you focusing on?", text: $f.title).field()
                            Button(suggesting ? "Thinking…" : "Suggest") {
                                Task { suggesting = true; defer { suggesting = false }
                                    if let t = try? await Coach.suggestFocus() { f.title = t.title; f.goalID = store.goals.first { $0.title == t.goal }?.id ?? f.goalID }
                                }
                            }.disabled(suggesting).hint("Suggest", does: "Pick next focus", important: true)
                            GoalPicker(goal: $f.goalID).labelsHidden().frame(width: 170)
                        }.frame(maxWidth: 520)
                    }
                    ZStack {
                        Circle().stroke(ring.wash, lineWidth: 10)
                        if focus.active && focus.mode != .stopwatch {
                            Circle().trim(from: 0, to: focus.progress).stroke(ring, style: .init(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                        }
                        Text(focus.active ? focus.display : idleDisplay).font(.app(size: 64, weight: .bold)).monospacedDigit().foregroundStyle(focus.active ? ring.ink : Color.primary)
                    }.frame(width: 260, height: 260).animation(.easeOut(duration: 0.3), value: focus.progress)
                    if focus.active {
                        if focus.mode == .pomodoro { Text("Round \(focus.cycle) of \(store.data.prefs.cycles)").foregroundStyle(.secondary) }
                        TimerButtons()
                    } else {
                        Button("Start Focus") { focus.begin() }.buttonStyle(PillButton()).controlSize(.large)
                        settings
                    }
                }.frame(maxWidth: .infinity)
            }.padding(.top, 12)
            if let r = focus.finished, !focus.active { FocusSummary(session: r) }
            DisclosureGroup(isExpanded: $more) {
                HStack(alignment: .top, spacing: 16) { MusicCard(); BlockCard().frame(maxWidth: 340) }.padding(.top, 12)
            } label: { Text("Sound and blocking").font(.app(size: 13, weight: .medium)).foregroundStyle(.secondary) }
        }
    }
    private var idleDisplay: String {
        let p = store.data.prefs
        switch p.timerMode { case .stopwatch: return "00:00"; case .countdown: return String(format: "%02d:00", p.countdownMinutes); case .pomodoro: return String(format: "%02d:00", p.workMinutes) }
    }
    @ViewBuilder private var settings: some View {
        @Bindable var s = store
        switch s.data.prefs.timerMode {
        case .stopwatch: Text("Counts up until you stop.").font(.app(.caption)).foregroundStyle(.secondary)
        case .countdown: slider("Length", "\(s.data.prefs.countdownMinutes) min", $s.data.prefs.countdownMinutes, 5...240, 5).frame(maxWidth: 360)
        case .pomodoro:
            Grid(horizontalSpacing: 14, verticalSpacing: 10) {
                slider("Focus", "\(s.data.prefs.workMinutes) min", $s.data.prefs.workMinutes, 5...120, 5)
                slider("Break", "\(s.data.prefs.breakMinutes) min", $s.data.prefs.breakMinutes, 1...30, 1)
                slider("Rounds", "\(s.data.prefs.cycles)", $s.data.prefs.cycles, 1...8, 1)
            }.frame(maxWidth: 360)
        }
    }
    /// A Liquid Glass slider over whole numbers.
    private func slider(_ t: String, _ v: String, _ x: Binding<Int>, _ r: ClosedRange<Int>, _ step: Int) -> some View {
        GridRow {
            Text(L(t)).font(.app(size: 13, weight: .medium)).foregroundStyle(.secondary).gridColumnAlignment(.leading)
            Slider(value: Binding(get: { Double(x.wrappedValue) }, set: { x.wrappedValue = Int($0) }), in: Double(r.lowerBound)...Double(r.upperBound), step: Double(step)).tint(.brand)
            Text(v).font(.app(size: 13, weight: .semibold)).monospacedDigit().frame(width: 56, alignment: .trailing)
        }
    }
}
struct MusicCard: View {
    @State private var music = Music.shared
    @State private var store = Store.shared
    var body: some View {
        @Bindable var s = store
        Card(title: "Sound") {
            Segments(selection: Binding(get: { s.data.prefs.musicSource }, set: { s.data.prefs.musicSource = $0; music.reload() }), options: MusicSource.allCases.map { Opt($0.rawValue, $0) })
            switch s.data.prefs.musicSource {
            case .library:
                Dropdown("Style", selection: Binding(get: { s.data.prefs.musicCategory }, set: { s.data.prefs.musicCategory = $0; music.reload() }), options: music.categories.map { Opt($0, $0) }).labelsHidden()
            case .folder:
                HStack {
                    Text(s.data.prefs.musicFolder ?? L("No folder chosen")).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
#if os(macOS)
                    Button("Choose…") {
                        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false
                        if p.runModal() == .OK { s.data.prefs.musicFolder = p.url?.path; music.reload() }
                    }
#endif
                }
            case .spotify: TextField("Optional Spotify link, like spotify:playlist:…", text: $s.data.prefs.externalURI).field()
            case .appleMusic: TextField("Optional playlist name", text: $s.data.prefs.externalURI).field()
            case .none: EmptyView()
            }
            HStack {
                Button { music.toggle() } label: { Image(systemName: music.playing ? "pause.fill" : "play.fill") }.hint(music.playing ? "Pause" : "Play", does: music.playing ? "Pause music" : "Play music").accessibilityLabel(music.playing ? "Pause" : "Play")
                Button { music.next() } label: { Image(systemName: "forward.fill") }.hint("Next track", does: "Skip song").accessibilityLabel("Next track")
                Text(music.nowPlaying).font(.app(.caption)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Bar(value: Binding(get: { s.data.prefs.musicVolume }, set: { music.setVolume($0) })).frame(width: 100).accessibilityLabel("Music volume")
            }
            ErrorText(text: music.status)
            Toggle("Play when a session starts", isOn: $s.data.prefs.playOnFocus)
            Divider()
            Text("Soundscapes").font(.app(.subheadline).weight(.semibold))
            Text("Mix these on their own or under your music.").font(.app(.caption)).foregroundStyle(.secondary)
            Grid(alignment: .leading, verticalSpacing: 4) {
                ForEach(NoiseSynth.names, id: \.self) { n in
                    GridRow {
                        Text(L(n)).font(.app(.callout))
                        Bar(value: Binding(get: { music.level(n) }, set: { music.setLevel(n, $0) })).accessibilityLabel(L(n))
                    }
                }
            }
        }
    }
}
struct BlockCard: View {
    @State private var store = Store.shared
    @State private var blocker = Blocker.shared
    @State private var newSite = ""
    var body: some View {
        @Bindable var s = store
        Card(title: "Blocking") {
            Toggle("Block distractions during focus", isOn: $s.data.prefs.blockDuringFocus)
            Text("Ending a session early takes \(s.data.prefs.exitDelay) seconds.").font(.app(.caption)).foregroundStyle(.secondary)
            if !blocker.helperInstalled {
                #if os(iOS)
                Text("Bearing blocks apps and sites with Screen Time. Allow it once.").font(.app(.caption)).foregroundStyle(.secondary)
                Button("Allow Screen Time…") { blocker.installHelper() }
                #else
                Text("Apps can be blocked now. Website blocking needs one admin password prompt.").font(.app(.caption)).foregroundStyle(.secondary)
                Button("Set Up Website Blocking…") { blocker.installHelper() }
                #endif
            }
            if !blocker.message.isEmpty { Text(blocker.message).font(.app(.caption)).foregroundStyle(.secondary) }
            Text("\(s.data.prefs.blockSites.count) sites, \(appCount) apps blocked. Change these in Settings.").font(.app(.caption)).foregroundStyle(.secondary)
            SettingsLink { Text("Edit List…") }
        }
    }
    private var appCount: Int {
        #if os(iOS)
        blocker.picks.applicationTokens.count + blocker.picks.categoryTokens.count
        #else
        store.data.prefs.blockApps.count
        #endif
    }
}

// MARK: - Coach

struct CoachPage: View {
    @State private var store = Store.shared
    @State private var nav = Nav.shared
    @State private var busy = false
    @State private var error: String?
    @State private var voice = Voice.shared
    @State private var transcribing = false
    @State private var showMemory = false
    @State private var extracted: Extracted?
    private let starters = ["Plan my afternoon", "Reschedule what I didn't finish", "Which goal should I drop?", "Write a one-page plan for my top goal"]
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text("Coach").font(.app(size: 15, weight: .semibold))
                Spacer()
                IconButton(icon: "target", label: "Turn into goals", does: "Create goals") { adopt() }.disabled(store.data.chat.isEmpty || busy)
                IconButton(icon: "brain", label: "Memory", does: "Show coach memory") { showMemory.toggle() }
                    .popover(isPresented: $showMemory) { MemoryList().frame(width: 360, height: 420) }
                IconButton(icon: "square.and.pencil", label: "New chat", does: "Clear the chat", important: true) { store.data.chat = [] }.disabled(store.data.chat.isEmpty)
                if nav.side { IconButton(icon: "xmark", label: "Close coach", does: "Hide coach") { nav.side = false } }
            }.padding(.horizontal, 14).frame(height: 50)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if store.data.chat.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Ask your coach anything about your goals, week or habits.").foregroundStyle(.secondary)
                                ForEach(starters, id: \.self) { p in
                                    Button { nav.coachDraft = p; send() } label: {
                                        Text(L(p)).font(.app(.callout)).multilineTextAlignment(.leading).padding(.horizontal, 12).padding(.vertical, 7)
                                            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12))).contentShape(.capsule)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                        ForEach(store.data.chat) { m in
                            HStack {
                                if m.role == "user" { Spacer(minLength: 80) }
                                if m.role == "user" {
                                    Text(m.text).textSelection(.enabled).foregroundStyle(Color.onBrand).padding(.horizontal, 14).padding(.vertical, 9)
                                        .background(Color.brand, in: .rect(cornerRadius: 18))
                                } else {
                                    reply(m)
                                }
                                if m.role != "user" { Spacer(minLength: 80) }
                            }.id(m.id)
                        }
                    }.padding(20).frame(maxWidth: 780, alignment: .leading).frame(maxWidth: .infinity)
                }
                .onChange(of: store.data.chat.last?.text) { if let id = store.data.chat.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
            }
            ErrorText(text: error).padding(.horizontal, 20)
            HStack(alignment: .bottom, spacing: 8) {
                TextField(transcribing ? "Transcribing…" : "Ask anything, or tell it what to change…", text: $nav.coachDraft, axis: .vertical).textFieldStyle(.plain).lineLimit(1...5)
                    .onSubmit { send() }.padding(.vertical, 6)
                Button { toggleVoice() } label: { Image(systemName: voice.recording ? "stop.circle.fill" : "mic").foregroundStyle(voice.recording ? .red : .secondary).frame(width: 28, height: 28) }
                    .buttonStyle(.plain).hint(voice.recording ? "Stop" : "Dictate", does: voice.recording ? "Stop recording" : "Speak your message").accessibilityLabel(voice.recording ? "Stop recording" : "Record a message").disabled(transcribing)
                Button { send() } label: { Image(systemName: "arrow.up").font(.app(.callout).weight(.bold)).foregroundStyle(Color.onBrand).frame(width: 28, height: 28).background(Color.brand, in: .circle) }
                    .buttonStyle(.plain).hint("Send", does: "Send message").accessibilityLabel("Send").disabled(busy || nav.coachDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 6).surface(22)
            .padding(14).frame(maxWidth: 780)
        }
    }
    private func send() {
        let t = nav.coachDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !busy else { return }
        nav.coachDraft = ""; error = nil; busy = true
        store.data.chat.append(ChatMsg(role: "user", text: t))
        let history = Array(store.data.chat.suffix(12))   // recent turns only; the context carries the rest
        let reply = ChatMsg(role: "assistant", text: "")
        store.data.chat.append(reply)
        Task {
            await MeetingLink.refresh()
            do {
                try await AI.stream(system: Coach.system + "\n\n" + Coach.actionGuide + "\n" + Coach.memoryGuide, messages: history) { tok in
                    if let i = store.data.chat.firstIndex(where: { $0.id == reply.id }) { store.data.chat[i].text += tok }
                }
                Coach.learn(from: store.data.chat.first { $0.id == reply.id }?.text ?? "")
            } catch {
                self.error = error.localizedDescription
                store.data.chat.removeAll { $0.id == reply.id && $0.text.isEmpty }
            }
            busy = false
        }
    }
    private func reply(_ m: ChatMsg) -> some View {
        let (text, actions) = Coach.split(m.text)
        return VStack(alignment: .leading, spacing: 10) {
            Text(text.isEmpty ? "…" : (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text))
                .textSelection(.enabled).lineSpacing(3)
            if let actions, !actions.lines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(actions.lines, id: \.self) { Label($0, systemImage: "calendar.badge.plus").font(.app(.callout)) }
                    if m.applied == true { Label("Applied", systemImage: "checkmark.circle.fill").foregroundStyle(Color.good).font(.app(.callout).weight(.medium)) }
                    else {
                        Button("Apply") {
                            Coach.perform(actions)
                            if let i = store.data.chat.firstIndex(where: { $0.id == m.id }) { store.data.chat[i].applied = true }
                        }.buttonStyle(PillButton())
                    }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 14))
            }
        }
    }
    private func adopt() {
        let text = store.data.chat.suffix(30).map { "\($0.role): \($0.text)" }.joined(separator: "\n")
        busy = true; error = nil
        Task {
            do { Coach.adopt(try await Coach.extract(from: text)); Nav.shared.page = .goals } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
    private func toggleVoice() {
        if voice.recording {
            guard let u = voice.stop() else { return }
            transcribing = true
            Task {
                do { nav.coachDraft += try await Voice.transcribe(u) } catch { self.error = error.localizedDescription }
                try? FileManager.default.removeItem(at: u)
                transcribing = false
            }
        } else { Task { error = await voice.start() } }
    }
}

// MARK: - Journal

enum Prompts {
    static let all = [
        "What gave you energy yesterday, and what drained it?",
        "What would make today feel worthwhile, even if nothing else got done?",
        "What are you avoiding right now? What's the smallest step toward it?",
        "If this season ended tomorrow, what would you wish you'd spent more time on?",
        "What's one thing you've said yes to that you'd like to say no to?",
        "Who do you want to show up for this week, and how?",
        "What went better than you expected recently? Why?",
        "Which of your goals still excites you? Which feels like an obligation?",
        "What are you learning about how you work best?",
        "What would you do today if it had to be easy?",
        "What's worrying you? What part of it is in your control?",
        "What are you grateful for that you usually overlook?",
        "What would the person you want to be in five years do today?",
        "Where did your time go this week, and does that match what you value?",
    ]
    static func today(_ d: Date) -> String { all[(Calendar.current.ordinality(of: .day, in: .era, for: d) ?? 0) % all.count] }
}
struct JournalPage: View {
    @State private var store = Store.shared
    @State private var day = Date()
    private var binding: Binding<String> {
        Binding(get: { store.data.journal.first { $0.id == day.dayKey }?.text ?? "" }, set: { v in
            if let i = store.data.journal.firstIndex(where: { $0.id == day.dayKey }) { store.data.journal[i].text = v }
            else { store.data.journal.append(JournalEntry(id: day.dayKey, prompt: Prompts.today(day), text: v)) }
        })
    }
    var body: some View {
        @Bindable var s = store
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { day = day.adding(days: -1) } label: { Image(systemName: "chevron.left") }.hint("Previous day").accessibilityLabel("Previous day")
                Text(day.formatted(date: .long, time: .omitted)).font(.app(.headline))
                Button { day = day.adding(days: 1) } label: { Image(systemName: "chevron.right") }.hint("Next day").accessibilityLabel("Next day").disabled(Calendar.current.isDateInToday(day))
                Spacer()
                Toggle("Coach can read my journal", isOn: $s.data.prefs.coachReadsJournal).toggleStyle(CheckToggle())
            }
            Text(L(store.data.journal.first { $0.id == day.dayKey }?.prompt ?? Prompts.today(day))).font(.system(.title2, design: .serif)).lineLimit(3)
            TextEditor(text: binding).font(.app(.body)).scrollContentBackground(.hidden).padding(8)
                .frame(minHeight: 200, idealHeight: 400, maxHeight: .infinity)
                .surface(10)
        }.padding(20).frame(maxWidth: 780).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Capture (long voice brain dumps and pasted notes)

struct CapturePage: View {
    @State private var store = Store.shared
    @State private var voice = Voice.shared
    @State private var selected: UUID?
    @State private var busy = ""
    @State private var error: String?
    @State private var pasting = false
    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    Button { toggle() } label: {
                        Label(voice.recording ? "Stop · \(Int(voice.elapsed) / 60):\(String(format: "%02d", Int(voice.elapsed) % 60))" : "Record Brain Dump", systemImage: voice.recording ? "stop.fill" : "mic.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(PillButton(color: voice.recording ? goalPalette[1] : nil)).controlSize(.large)
                    if voice.recording { ProgressView(value: voice.level).accessibilityLabel("Input level") }
                    else { Text("Talk for up to 90 minutes. It's transcribed on this Mac.").font(.app(.caption)).foregroundStyle(.secondary) }
                    Button("Add Notes (Wispr Flow, Others)…") { pasting = true }.frame(maxWidth: .infinity)
                }.padding(12)
                List(store.data.captures.sorted { $0.date > $1.date }, selection: $selected) { c in
                    VStack(alignment: .leading) {
                        Text(c.title).lineLimit(1)
                        Text("\(c.source) · \(c.date.formatted(date: .abbreviated, time: .shortened))").font(.app(.caption)).foregroundStyle(.secondary)
                    }.tag(c.id).contextMenu { Button("Delete", role: .destructive) { delete(c) } }
                }.scrollContentBackground(.hidden)
            }.frame(minWidth: 240, idealWidth: 270, maxWidth: 340)
            detail.frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $pasting) { NotesSheet { selected = $0 } }
    }
    @ViewBuilder private var detail: some View {
        if let i = store.data.captures.firstIndex(where: { $0.id == selected }) {
            @Bindable var s = store
            let c = s.data.captures[i]
            VStack(alignment: .leading, spacing: 10) {
                TextField("Title", text: $s.data.captures[i].title).textFieldStyle(.plain).font(.subheading)
                ErrorText(text: error)
                HStack {
                    if let a = c.audioFile, c.text.isEmpty { Button("Transcribe") { transcribe(c.id, Store.dir.appendingPathComponent("audio/\(a)")) }.disabled(!busy.isEmpty) }
                    Button("Ask Follow-ups") { followUps(i) }.disabled(!busy.isEmpty || c.text.isEmpty)
                    Button("Extract Goals and Tasks") { extract(c.text) }.disabled(!busy.isEmpty || c.text.isEmpty)
                    if !busy.isEmpty { ProgressView().controlSize(.small); Text(busy).font(.app(.caption)).foregroundStyle(.secondary) }
                }
                if !c.followUps.isEmpty { Text(c.followUps).textSelection(.enabled).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.brand.opacity(0.08), in: .rect(cornerRadius: 8)) }
                TextEditor(text: $s.data.captures[i].text).scrollContentBackground(.hidden).padding(6).surface(8)
            }.padding(16)
        } else {
            ContentUnavailableView("Get it out of your head", systemImage: "waveform", description: Text("Record a brain dump, then let the coach ask follow-ups and pull out goals and tasks."))
        }
    }
    private func toggle() {
        error = nil
        if voice.recording {
            guard let u = voice.stop() else { return }
            let c = Capture(title: "Brain dump, \(Date().formatted(date: .abbreviated, time: .shortened))", audioFile: u.lastPathComponent)
            store.data.captures.append(c); selected = c.id
            transcribe(c.id, u)
        } else { Task { error = await voice.start() } }
    }
    private func transcribe(_ id: UUID, _ u: URL) {
        busy = "Transcribing…"
        Task {
            do {
                let t = try await Voice.transcribe(u)
                if let i = store.data.captures.firstIndex(where: { $0.id == id }) { store.data.captures[i].text = t }
            } catch { self.error = "Transcription failed, but the recording is safe. \(error.localizedDescription)" }
            busy = ""
        }
    }
    private func followUps(_ i: Int) {
        let id = store.data.captures[i].id, text = store.data.captures[i].text
        busy = L("Coach is reading…"); error = nil
        Task {
            do {
                let r = try await AI.complete(system: Coach.persona, prompt: "Here's my brain dump. Ask me the 3 questions that would help me most, then name the one thing you'd act on first.\n\n\(text)")
                if let i = store.data.captures.firstIndex(where: { $0.id == id }) { store.data.captures[i].followUps = r }
            } catch { self.error = error.localizedDescription }
            busy = ""
        }
    }
    private func extract(_ text: String) {
        busy = L("Pulling out goals and tasks…"); error = nil
        Task {
            do { Coach.adopt(try await Coach.extract(from: text)); Nav.shared.page = .goals } catch { self.error = error.localizedDescription }
            busy = ""
        }
    }
    private func delete(_ c: Capture) {
        if let a = c.audioFile { try? FileManager.default.removeItem(at: Store.dir.appendingPathComponent("audio/\(a)")) }
        store.data.captures.removeAll { $0.id == c.id }
    }
}
struct NotesSheet: View {
    var onAdd: (UUID) -> Void
    @State private var text = ""
    @State private var title = ""
    @State private var importing = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add Notes").font(.subheading)
            Text("Paste from Wispr Flow or anywhere else, or import a text file. The coach reads your latest notes.").font(.app(.callout)).foregroundStyle(.secondary)
            TextField("Title", text: $title).field()
            TextEditor(text: $text).scrollContentBackground(.hidden).padding(6).surface(8)
            HStack {
                Button("Import File…") { importing = true }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    let c = Capture(title: title.isEmpty ? "Notes" : title, source: "Notes", text: text)
                    Store.shared.data.captures.append(c); onAdd(c.id); dismiss()
                }.keyboardShortcut(.defaultAction).disabled(text.isEmpty)
            }
        }
        .padding(20).frame(width: 520, height: 420)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .text]) { r in
            if case .success(let u) = r {
                let open = u.startAccessingSecurityScopedResource(); defer { if open { u.stopAccessingSecurityScopedResource() } }
                text = (try? String(contentsOf: u, encoding: .utf8)) ?? text
                if title.isEmpty { title = u.deletingPathExtension().lastPathComponent }
            }
        }
    }
}

// MARK: - Insights

struct InsightsPage: View {
    enum Span: String, CaseIterable { case week = "Week", month = "Month", season = "Season" }
    @State private var store = Store.shared
    @State private var span = Span.week
    var body: some View {
        let from = span == .week ? Date().startOfWeek : span == .month ? Calendar.current.dateInterval(of: .month, for: Date())!.start : store.data.seasonStart
        let days = max(1, Calendar.current.dateComponents([.day], from: from.startOfDay, to: Date()).day! + 1)
        let ss = store.data.sessions.filter { $0.start >= from }
        let done = store.data.tasks.filter { $0.done && ($0.doneAt ?? .distantPast) >= from }
        let open = store.data.tasks.filter { !$0.done }
        let overdue = open.filter { ($0.due ?? .distantFuture) < Date().startOfDay }.count
        let focusDays = Set(ss.map { $0.start.dayKey }).count
        let total = ss.reduce(0) { $0 + $1.seconds }
        let areas = (store.data.areas ?? []).filter(\.active)
        let taskArea = Dictionary(store.data.tasks.map { ($0.id, $0.areaID) }, uniquingKeysWith: { a, _ in a })
        Scroll {
            HStack {
                Text("Stats").font(.app(size: 26, weight: .bold))
                Spacer()
                Segments(selection: $span, options: Span.allCases.map { Opt($0.rawValue, $0) }).frame(width: 240)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                stat("Focused", hm(total), String(localized: "\(hm(total / Double(days))) a day"))
                stat("Tasks done", "\(done.count)", String(localized: "\(open.count) open"))
                stat("Overdue", "\(overdue)", overdue == 0 ? "All caught up" : "Need a date or a decision")
                stat("Focus days", String(localized: "\(focusDays) of \(days)"), String(localized: "\(ss.count) sessions"))
            }
            Card(title: "Each Day") {
                let keys = (0..<min(days, 31)).map { from.adding(days: $0) }
                Chart {
                    ForEach(ss) { s in
                        BarMark(x: .value("Day", s.start.startOfDay, unit: .day), y: .value("Hours", s.seconds / 3600))
                            .foregroundStyle(store.goal(s.goalID).map { goalColor($0.color) } ?? Color.brand.opacity(0.5)).cornerRadius(3)
                    }
                    ForEach(keys, id: \.self) { d in
                        let n = done.filter { Calendar.current.isDate($0.doneAt!, inSameDayAs: d) }.count
                        if n > 0 { PointMark(x: .value("Day", d, unit: .day), y: .value("Tasks", Double(n) / 2)).symbol(.circle).foregroundStyle(Color.primary.opacity(0.7)) }
                    }
                }.frame(height: 200).chartYAxisLabel("Hours focused")
                Text("Bars: hours focused, colored by goal. Dots: tasks done (half-hour per task).").font(.app(.caption)).foregroundStyle(.secondary)
            }
            Card(title: store.data.prefs.system == .classes ? "Classes and Projects" : "Projects") {
                if areas.isEmpty { Text("Add a class or project to see this.").foregroundStyle(.secondary) }
                ForEach(areas) { a in
                    let ts = store.data.tasks.filter { $0.areaID == a.id }
                    let d = ts.filter { $0.done && ($0.doneAt ?? .distantPast) >= from }.count, o = ts.filter { !$0.done }.count
                    let sec = ss.filter { $0.taskID.flatMap { taskArea[$0] ?? nil } == a.id }.reduce(0) { $0 + $1.seconds }
                    HStack(spacing: 12) {
                        AreaIcon(area: a, size: 26)
                        Text(a.name).lineLimit(1).frame(width: 170, alignment: .leading)
                        GoalBar(value: d + o > 0 ? Double(d) / Double(d + o) : 0, color: a.tint)
                        Text("\(d) done · \(o) open · \(hm(sec))").font(.app(.caption)).foregroundStyle(.secondary).monospacedDigit().frame(width: 170, alignment: .trailing)
                    }
                }
            }
            Card(title: "Goals") {
                if store.goals.isEmpty { Text("Add a goal to see this.").foregroundStyle(.secondary) }
                ForEach(store.goals) { g in
                    let w = store.focused(goal: g.id, since: from) / 3600, target = g.weeklyHours * Double(days) / 7
                    HStack(spacing: 12) {
                        GoalIcon(goal: g, size: 26)
                        Text(g.title).lineLimit(1).frame(width: 170, alignment: .leading)
                        GoalBar(value: target > 0 ? w / target : 0, color: goalColor(g.color))
                        Text("\(String(format: "%.1f", w)) of \(String(format: "%.0f", target))h").font(.app(.caption)).foregroundStyle(.secondary).monospacedDigit().frame(width: 170, alignment: .trailing)
                    }
                }
            }
            AccountabilityCard()
            CoachBrief(title: "Weekly Coaching", button: "Get This Week's Review", prompt: "Give me an honest review of my season so far. Be blunt: say plainly which goals, classes and projects I'm neglecting and where my time is going against my priorities, using the accountability numbers, my tasks, reflections and energy tags. Then give one specific fix per problem, and say what to drop if I'm overcommitted. No flattery. Under 180 words.")
        }
    }
    private func stat(_ t: String, _ v: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L(t)).font(.app(size: 12, weight: .medium)).foregroundStyle(.secondary)
            Text(v).font(.app(size: 28, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(L(sub)).font(.app(.caption)).foregroundStyle(.secondary).lineLimit(1)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).surface(16)
    }
}

// MARK: - Settings

struct SettingsView: View {
    var body: some View {
        #if os(iOS)
        List {
            NavigationLink { ConnectSettings().navigationTitle("Accounts") } label: { Label("Accounts", systemImage: "person.crop.circle") }
            SystemSettings()
            NavigationLink { Form { PlanSettings() }.navigationTitle("Planning") } label: { Label("Planning and look", systemImage: "calendar.badge.clock") }
            NavigationLink { Form { AppsSettings() }.navigationTitle("Other apps") } label: { Label("Other apps", systemImage: "square.and.arrow.down") }
            NavigationLink { AISettings().navigationTitle("AI") } label: { Label("AI", systemImage: "sparkles") }
            NavigationLink { Form { AgentSettings() }.navigationTitle("Agents") } label: { Label("Agents", systemImage: "point.3.connected.trianglepath.dotted") }
            NavigationLink { BlockSettings().navigationTitle("Blocking") } label: { Label("Blocking", systemImage: "hand.raised") }
            NavigationLink { CreditsView().navigationTitle("Music Credits") } label: { Label("Music Credits", systemImage: "music.note") }
        }.navigationTitle("Settings")
        #else
        TabView {
            ConnectSettings().tabItem { Label("Accounts", systemImage: "person.crop.circle") }
            Form { SystemSettings(); UpdateSettings() }.formStyle(.grouped).tabItem { Label("System", systemImage: "square.grid.2x2") }
            Form { PlanSettings() }.formStyle(.grouped).tabItem { Label("Planning", systemImage: "calendar.badge.clock") }
            Form { AppsSettings() }.formStyle(.grouped).tabItem { Label("Other apps", systemImage: "square.and.arrow.down") }
            AISettings().tabItem { Label("AI", systemImage: "sparkles") }
            Form { AgentSettings() }.formStyle(.grouped).tabItem { Label("Agents", systemImage: "point.3.connected.trianglepath.dotted") }
            BlockSettings().tabItem { Label("Blocking", systemImage: "hand.raised") }
            CreditsView().tabItem { Label("Music Credits", systemImage: "music.note") }
        }.frame(width: 560, height: 460)
        #endif
    }
}
struct AISettings: View {
    @State private var store = Store.shared
    @State private var key = ""
    @State private var models: [String] = []
    @State private var result = ""
    @State private var testing = false
    @State private var reset = false
    var body: some View {
        @Bindable var s = store
        let p = s.data.prefs.provider
        Form {
            Section {
                TextEditor(text: Binding(get: { s.data.prefs.coachNotes ?? "" }, set: { s.data.prefs.coachNotes = $0.isEmpty ? nil : $0 })).font(.app(.callout)).frame(minHeight: 80)
            } header: { Text("Instructions for the coach") } footer: { Text("How it should talk to you and what it should always keep in mind. Sent with every request.").font(.app(.caption)).foregroundStyle(.secondary) }
            Section {
                Button("Go Through Onboarding Again") { s.data.prefs.onboarded = false }
                Button("Start Fresh", role: .destructive) { reset = true }
                    .confirmationDialog("Start onboarding fresh?", isPresented: $reset) {
                        Button("Forget and Start Over", role: .destructive) { s.data.about = nil; s.data.aboutSummary = nil; s.data.prefs.coachNotes = nil; s.data.prefs.onboarded = false }
                    } message: { Text("The coach forgets what it learned about you and your instructions. Your goals, tasks and history stay.") }
            } header: { Text("Onboarding") } footer: { Text("Again keeps what your coach knows and picks up from there.").font(.app(.caption)).foregroundStyle(.secondary) }
            Dropdown("Provider", selection: $s.data.prefs.provider, options: AIProvider.allCases.map { Opt($0.name, $0) })
            if p == .custom { TextField("Server address", text: $s.data.prefs.customURL) }
            if p == .bearing {
                Dropdown("Model", selection: Binding(get: { AI.model }, set: { s.data.prefs.models[p.rawValue] = $0 }), options: [
                    Opt("Claude Sonnet 5.5 (balanced)", "anthropic/claude-sonnet-5.5"), Opt("Claude Haiku 5.5 (fastest)", "anthropic/claude-haiku-5.5"), Opt("Claude Opus 5.5 (deepest)", "anthropic/claude-opus-5.5")])
                Text("Runs through Bearing's server with your Google sign-in. No API key needed.").font(.app(.caption)).foregroundStyle(.secondary)
            }
            if p != .bearing && (!p.isLocal || p == .custom) {
                SecureField("API key", text: $key).onChange(of: key) { Keychain.set("ai." + p.rawValue, key) }
                if !p.isLocal { Text("Kept in your Mac's Keychain and sent only to \(p.name). Usage is billed by them. A Claude or ChatGPT app subscription doesn't include an API key.").font(.app(.caption)).foregroundStyle(.secondary) }
            }
            if p == .ollama { Text("Free and private. Install Ollama from ollama.com, then run a model such as llama3.2.").font(.app(.caption)).foregroundStyle(.secondary) }
            if p != .bearing { TextField("Model", text: Binding(get: { s.data.prefs.models[p.rawValue] ?? (p == .ollama ? "llama3.2" : "") }, set: { s.data.prefs.models[p.rawValue] = $0 })) }
            if p != .bearing, !models.isEmpty {
                Dropdown("Available", selection: Binding(get: { s.data.prefs.models[p.rawValue] ?? "" }, set: { s.data.prefs.models[p.rawValue] = $0 }), options: [Opt("Choose…", "")] + models.map { Opt($0, $0) })
            }
            HStack {
                Button(testing ? "Testing…" : "Test Connection") {
                    testing = true; result = ""
                    Task {
                        do { let r = try await AI.complete(system: "Reply with one word.", prompt: "Say ready."); result = "Connected: \(r.prefix(40))" }
                        catch { result = error.localizedDescription }
                        testing = false
                    }
                }.disabled(testing)
                Text(result).font(.app(.caption)).foregroundStyle(.secondary).lineLimit(3)
            }
        }
        .formStyle(.grouped).environment(\.fillRow, true)
        .task(id: p) { key = Keychain.get("ai." + p.rawValue); result = ""; models = await AI.listModels(p) }
    }
}
struct ConnectSettings: View {
    @State private var store = Store.shared
    @State private var todoist = Todoist.shared
    @State private var cal = CalendarService.shared
    @State private var google = GoogleCalendar.shared
    @State private var token = ""
    var body: some View {
        @Bindable var s = store
        Form {
            if let p = s.data.prefs.profile {
                Section("Bearing account") {
                    AvatarEditor()
                    LabeledContent("Signed in as", value: p.email.isEmpty ? p.name : p.email)
                    Text(google.connected ? "Goals, plans and tasks sync to your other devices through your Google account." : "Sign in with Google below to sync with your iPhone.")
                        .font(.app(.caption)).foregroundStyle(.secondary)
                }
                if !p.email.isEmpty {
                    Section {
                        Toggle("Tasks left undone", isOn: Binding(get: { s.data.prefs.emailTasks ?? false }, set: { s.data.prefs.emailTasks = $0; Task { await Sync.push() } }))
                        Toggle("Weekly goal progress", isOn: Binding(get: { s.data.prefs.emailGoals ?? false }, set: { s.data.prefs.emailGoals = $0; Task { await Sync.push() } }))
                        Toggle("Tips and check-ins", isOn: Binding(get: { s.data.prefs.emailNews ?? true }, set: { s.data.prefs.emailNews = $0; Task { await Sync.push() } }))
                    } header: { Text("Email") } footer: { Text("Sent to \(p.email). Every email has an unsubscribe link.").font(.app(.caption)).foregroundStyle(.secondary) }
                }
            }
            Section("Todoist") {
                if s.data.todoistToken {
                    LabeledContent("Status", value: L(todoist.status))
                    Button("Disconnect") { todoist.disconnect() }
                } else {
                    SecureField("API token", text: $token, prompt: Text("Todoist API token")).field()
                    Text("Find it in Todoist under Settings → Integrations → Developer. Free Todoist accounts work.").font(.app(.caption)).foregroundStyle(.secondary)
                    Button("Connect") { Task { await todoist.connect(token); token = "" } }.disabled(token.isEmpty)
                }
            }
            Section("Google Calendar") {
                if google.connected {
                    LabeledContent("Status", value: google.status.isEmpty ? L("Connecting…") : google.status)
                    HStack { Button("Sync Now") { Task { await google.sync() } }; Button("Disconnect") { google.disconnect() } }
                } else {
                    Button("Sign in with Google") { Task { await google.connect() } }
                        .buttonStyle(PillButton()).disabled(GoogleClient.id.isEmpty)
                    if GoogleClient.id.isEmpty { Text("This build has no Google client. See the README.").font(.app(.caption)).foregroundStyle(.secondary) }
                    if !google.status.isEmpty { Text(google.status).font(.app(.caption)).foregroundStyle(.secondary) }
                }
            }
            ForEach(MeetingLink.all) { l in
                Section("\(l.name) meeting notes") {
                    if l.connected {
                        LabeledContent("Status", value: l.status.isEmpty ? L("Connected") : l.status)
                        HStack { Button("Sync Now") { Task { await l.fetch() } }; Button("Disconnect") { l.disconnect() } }
                    } else {
                        Button("Sign in with \(l.name)") { Task { await l.connect() } }.buttonStyle(PillButton())
                        Text(l.status.isEmpty ? String(localized: "Coach reads your recent meetings through \(l.name)'s official connector.") : l.status).font(.app(.caption)).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Apple Calendar") {
                if cal.granted { LabeledContent("Status", value: "Connected") }
                else { Button("Connect Apple Calendar") { Task { await cal.request() } } }
            }
            if cal.granted || google.connected {
                Section("Time blocks") {
                    Dropdown("Save time blocks to", selection: $s.data.prefs.calendarID, options: [Opt("Default calendar", String?.none)]
                        + cal.calendars.map { Opt("Apple · \($0.title)", String?.some($0.calendarIdentifier), Color(cgColor: $0.cgColor)) }
                        + google.calendars.filter(\.writable).map { Opt("Google · \($0.title)", String?.some("google:\($0.id)"), $0.color) })
                }
            }
        }.formStyle(.grouped).environment(\.fillRow, true)
    }
}
struct BlockSettings: View {
    @State private var store = Store.shared
    @State private var blocker = Blocker.shared
    @State private var site = ""
    @State private var picking = false
    var body: some View {
        @Bindable var s = store
        Form {
            Toggle("Block during focus sessions", isOn: $s.data.prefs.blockDuringFocus)
            Step("Wait \(s.data.prefs.exitDelay) seconds to end early", value: $s.data.prefs.exitDelay, in: 0...600, step: 15)
            Section("Websites") {
                #if os(iOS)
                if blocker.helperInstalled { Button("Turn Off Screen Time Blocking") { blocker.uninstallHelper() } }
                else { Button("Allow Screen Time…") { blocker.installHelper() } }
                #else
                if blocker.helperInstalled { Button("Remove Website Blocking…") { blocker.uninstallHelper() } }
                else { Button("Set Up Website Blocking…") { blocker.installHelper() } }
                #endif
                if !blocker.message.isEmpty { Text(blocker.message).font(.app(.caption)).foregroundStyle(.secondary) }
                HStack {
                    TextField("example.com", text: $site).onSubmit(add)
                    Button("Add", action: add).disabled(clean == nil)
                }
                ForEach(s.data.prefs.blockSites, id: \.self) { d in
                    HStack { Text(d); Spacer(); Button("Remove") { s.data.prefs.blockSites.removeAll { $0 == d } } }
                }
            }
            Section("Apps") {
#if os(iOS)
                Button("Choose Apps and Sites…") { picking = true }.disabled(!blocker.helperInstalled)
                    .familyActivityPicker(isPresented: $picking, selection: Binding(get: { blocker.picks }, set: { blocker.picks = $0 }))
                Text("\(blocker.picks.applicationTokens.count) apps, \(blocker.picks.categoryTokens.count) categories, \(blocker.picks.webDomainTokens.count) sites").foregroundStyle(.secondary)
#else
                Button("Add App…") {
                    let p = NSOpenPanel(); p.allowedContentTypes = [.application]; p.directoryURL = URL(fileURLWithPath: "/Applications")
                    if p.runModal() == .OK, let id = p.url.flatMap({ Bundle(url: $0)?.bundleIdentifier }), !s.data.prefs.blockApps.contains(id) { s.data.prefs.blockApps.append(id) }
                }
                ForEach(s.data.prefs.blockApps, id: \.self) { a in
                    HStack { Text(a); Spacer(); Button("Remove") { s.data.prefs.blockApps.removeAll { $0 == a } } }
                }
#endif
            }
        }.formStyle(.grouped).environment(\.fillRow, true)
    }
    /// Same rule the root helper enforces, so a bad entry can't break every block.
    private var clean: String? {
        var d = site.lowercased().trimmingCharacters(in: .whitespaces)
        for p in ["https://", "http://", "www."] where d.hasPrefix(p) { d.removeFirst(p.count) }
        d = d.split(separator: "/").first.map(String.init) ?? ""
        guard d.contains("."), !d.hasPrefix("."), !d.hasSuffix("."), !d.hasPrefix("-"), !d.contains(".."), d.allSatisfy({ ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "." || $0 == "-" }) else { return nil }
        return d
    }
    private func add() {
        guard let d = clean else { return }
        if !store.data.prefs.blockSites.contains(d) { store.data.prefs.blockSites.append(d) }
        site = ""
    }
}
struct CreditsView: View {
    var body: some View {
        List(Music.shared.tracks) { t in
            VStack(alignment: .leading) {
                Text("\(t.title) by \(t.artist)")
                HStack {
                    Text(t.license).font(.app(.caption)).foregroundStyle(.secondary)
                    if let u = URL(string: t.source) { Link("Source", destination: u).font(.app(.caption)) }
                }
            }
        }
    }
}

/// What the coach has learned about you. Each fact goes into every AI request; delete any that are wrong.
struct MemoryList: View {
    @State private var store = Store.shared
    var body: some View {
        let m = store.data.memory ?? []
        VStack(alignment: .leading, spacing: 10) {
            Text("What the coach remembers").font(.app(size: 14, weight: .semibold))
            Text("It learns these from your chats and uses them in every plan and reply.").font(.app(size: 12)).foregroundStyle(.secondary)
            if m.isEmpty { Text("Nothing yet. Tell it about your routines, deadlines and what works for you.").font(.app(size: 12)).foregroundStyle(.tertiary) }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(m.reversed(), id: \.self) { f in
                        HStack(alignment: .top) {
                            Text(f).font(.app(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
                            Button { store.data.memory?.removeAll { $0 == f } } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(.secondary).hint("Forget", does: "Remove this memory")
                        }
                    }
                }
            }
        }.padding(16)
    }
}

/// A calendar event in the grid. Click for its details, links and what it counts toward.
struct EventChip: View {
    let event: CalEvent, color: Color, short: Bool
    @State private var shown = false
    var body: some View {
        Button { shown = true } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.app(.caption).weight(.semibold)).lineLimit(2)
                if !short { Text("\(hhmm(event.start)) - \(hhmm(event.end))").font(.app(.caption2)).opacity(0.8) }
            }.padding(6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(color.wash, in: .rect(cornerRadius: 8)).foregroundStyle(color.ink).contentShape(.rect)
        }.buttonStyle(.plain)
        .popover(isPresented: $shown, arrowEdge: .trailing) { EventDetail(event: event) }
    }
}
struct EventDetail: View {
    let event: CalEvent
    @State private var store = Store.shared
    @State private var pending: UUID??   // a pick on a repeating event, waiting for its scope
    @Environment(\.openURL) private var open
    var body: some View {
        let i = event.info
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Circle().fill(event.color).frame(width: 9, height: 9).padding(.top, 6)
                Text(event.title).font(.app(size: 16, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            }
            PeekRow(icon: "clock", text: span(event.start, event.end))
            if let j = i?.join, let u = URL(string: j) {
                Button { open(u) } label: { Label("Join meeting", systemImage: "video.fill").frame(maxWidth: .infinity) }.buttonStyle(PillButton())
            }
            if let l = i?.location, !l.isEmpty {
                Button { if let u = URL(string: l), u.scheme?.hasPrefix("http") == true { open(u) } else if let u = URL(string: "https://maps.apple.com/?q=" + (l.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")) { open(u) } } label: {
                    Label(l, systemImage: "mappin.and.ellipse").font(.app(.callout)).lineLimit(2).multilineTextAlignment(.leading)
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            if let p = i?.people, p > 1 { PeekRow(icon: "person.2", text: String(localized: "\(p) people")) }
            ForEach(i?.files ?? [], id: \.self) { f in
                if let u = URL(string: f.url) { Button { open(u) } label: { Label(f.title, systemImage: "paperclip").font(.app(.callout)).lineLimit(1) }.buttonStyle(.plain).foregroundStyle(Color.brand) }
            }
            if let n = event.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
                ScrollView { Text(LocalizedStringKey(n.replacingOccurrences(of: "<br>", with: "\n").replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)))
                    .font(.app(.callout)).foregroundStyle(.secondary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 160)
            }
            Divider()
            Dropdown("Counts toward", selection: Binding(get: { store.eventGoal(event) }, set: { v in
                        if event.series == nil { store.setEventGoal(event, v, scope: .all) } else if v != store.eventGoal(event) { pending = .some(v) } }),
                     options: [Opt("Nothing", UUID?.none)] + store.goals.map { Opt($0.title, UUID?.some($0.id), goalColor($0.color)) }
                        + (store.data.areas ?? []).filter(\.active).map { Opt($0.name, UUID?.some($0.id), $0.tint) })
            if let l = i?.link, let u = URL(string: l) { Button("Open in Google Calendar") { open(u) }.buttonStyle(QuietButton()) }
        }.padding(16).frame(width: 300, alignment: .leading)
        .confirmationDialog("“\(event.title)” repeats", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            ForEach([("This event", Store.SeriesScope.this), ("This and following events", .following), ("All events", .all)], id: \.0) { name, scope in
                Button(L(name)) { if let v = pending { store.setEventGoal(event, v, scope: scope) }; pending = nil }
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: { Text("Change what it counts toward for:") }
    }
}
