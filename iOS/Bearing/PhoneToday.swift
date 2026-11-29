import SwiftUI

/// The phone's home: what matters today in one scroll, with the full timeline a tap away.
struct PhoneToday: View {
    @State private var store = Store.shared
    @State private var focus = Focus.shared
    @State private var quick = ""
    @FocusState private var typing: Bool

    private var tomorrow: Date { Date().startOfDay.adding(days: 1) }
    private var dueTasks: [TaskItem] {
        store.data.tasks.filter { !$0.done && ($0.due ?? .distantFuture) < tomorrow }
            .sorted { ($0.priority, $1.due ?? .distantFuture) > ($1.priority, $0.due ?? .distantFuture) }
    }
    private var nextBlock: Block? { store.data.blocks.filter { $0.end > Date() }.min { $0.start < $1.start } }
    private var firstName: String { store.data.prefs.profile?.name.split(separator: " ").first.map(String.init) ?? "" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                        .font(.overline).tracking(0.8).foregroundStyle(.secondary)
                    Text("Good \(Date().greetingPart)\(firstName.isEmpty ? "" : ", \(firstName)")").font(.display)
                }
                score
                if focus.active { FocusNow() } else if let b = nextBlock { upNext(b) }
                tasks
                DailyLoop()
                NavigationLink { PageView(page: .today).navigationTitle("Timeline").toolbarTitleDisplayMode(.inline) } label: {
                    row("Today's timeline", "calendar.day.timeline.left", { let n = store.blocks(on: Date()).count; return n == 1 ? "1 block" : "\(n) blocks" }())
                }.buttonStyle(.plain)
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
        }
        .background(Color.chrome)
        .scrollDismissesKeyboard(.interactively)
    }

    private var score: some View {
        let sessions = store.data.sessions.filter { Calendar.current.isDateInToday($0.start) }
        let planned = store.blocks(on: Date()).reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(store.dayScore)%").font(.stat).contentTransition(.numericText())
                Text("of today done").font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
            GoalBar(value: Double(store.dayScore) / 100, color: .good)
            HStack(spacing: 0) {
                stat(hm(sessions.reduce(0) { $0 + $1.seconds }), "focused")
                stat(hm(planned), "planned")
                stat("\(dueTasks.count)", "due today")
            }
        }
        .padding(20).surface(20)
    }

    private func stat(_ v: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.headline).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func upNext(_ b: Block) -> some View {
        let c = store.goal(b.goalID).map { goalColor($0.color) } ?? .brand
        return VStack(alignment: .leading, spacing: 12) {
            Text(b.start <= Date() ? "NOW" : "UP NEXT · \(b.start.clock)").font(.overline).tracking(0.8).foregroundStyle(c)
            Text(b.title).font(.subheading).lineLimit(2)
            Text("\(b.start.clock) – \(b.end.clock)").font(.callout).foregroundStyle(.secondary).monospacedDigit()
            Button { focus.begin(title: b.title, goal: b.goalID, task: b.taskID) } label: {
                Label("Start Focus", systemImage: "play.fill").font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .foregroundStyle(Color.onBrand).background(Color.brand, in: .capsule)
            }.buttonStyle(.plain).sensoryFeedback(.impact, trigger: focus.active)
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).surface(20, accent: c)
    }

    private var tasks: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Due today").font(.heading)
            VStack(spacing: 0) {
                ForEach(dueTasks) { t in
                    HStack(spacing: 12) {
                        CheckButton(done: false, tint: t.priority >= 4 ? .red : t.priority == 3 ? .orange : .secondary, size: 22) { store.toggleDone(t) }
                            .accessibilityLabel("Complete \(t.title)")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.title).font(.body).lineLimit(2)
                            if let g = store.goal(t.goalID) { Text(g.title).font(.caption).foregroundStyle(goalColor(g.color).ink) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12).padding(.horizontal, 16)
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .move(edge: .leading))))
                    Divider().padding(.leading, 50)
                }
                HStack(spacing: 12) {
                    Image(systemName: "plus").font(.body.weight(.semibold)).foregroundStyle(Color.brand).frame(width: 22)
                    TextField("Add a task for today", text: $quick).focused($typing).submitLabel(.done)
                        .onSubmit {
                            let t = quick.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }
                            withAnimation(.snappy) { store.addTask(t, due: Date()) }; quick = ""
                        }
                }.padding(.vertical, 12).padding(.horizontal, 16)
            }
            .surface(20).animation(.snappy, value: dueTasks.map(\.id))
            if dueTasks.isEmpty { Text("Nothing due. Pick something from Tasks, or enjoy the space.").font(.callout).foregroundStyle(.secondary) }
        }
    }

    private func row(_ title: String, _ icon: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.body.weight(.medium)).foregroundStyle(Color.brand).frame(width: 22)
            Text(title).font(.body.weight(.medium))
            Spacer()
            Text(detail).font(.callout).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }.padding(16).surface(20).contentShape(.rect)
    }
}

/// A running session, front and center on Today.
private struct FocusNow: View {
    @State private var focus = Focus.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(focus.phase == .rest ? "BREAK" : "FOCUSING").font(.overline).tracking(0.8).foregroundStyle(Color.brand)
            Text(focus.title.isEmpty ? "Focus" : focus.title).font(.subheading).lineLimit(2)
            Text(focus.display).font(.stat).contentTransition(.numericText())
            NavigationLink { PageView(page: .focus).navigationTitle("Focus") } label: {
                Text("Open timer").font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12).background(Color.brandSoft, in: .capsule)
            }.buttonStyle(.plain)
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).surface(20, accent: .brand)
    }
}
