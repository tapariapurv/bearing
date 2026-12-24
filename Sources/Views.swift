import SwiftUI
import UserNotifications
import UniformTypeIdentifiers
import CoreLocation

/// Boards, matrix, timeline, weeks, year, habits and countdowns. The web app has the same page in web/app/more.js.
struct ViewsPage: View {
    enum Tab: String, CaseIterable { case board = "Board", matrix = "Matrix", timeline = "Timeline", weeks = "Weeks", year = "Year", habits = "Habits", countdowns = "Countdowns", plugins = "Plugins" }
    @AppStorage("viewsTab") private var tab = Tab.board
    @State private var editing: TaskItem?
    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Tab.allCases, id: \.self) { t in
                        Button(L(t.rawValue)) { tab = t }.buttonStyle(.plain).font(.app(.callout).weight(.medium)).padding(.horizontal, 12).padding(.vertical, 6)
                            .foregroundStyle(t == tab ? Color.brand : .secondary).background(t == tab ? Color.brandSoft : .clear, in: .capsule).contentShape(.capsule)
                            .accessibilityAddTraits(t == tab ? .isSelected : [])
                    }
                }.padding(.horizontal, 18)
            }.frame(height: 54)
            Divider()
            Group {
                switch tab {
                case .board: BoardView(edit: $editing)
                case .matrix: MatrixView(edit: $editing)
                case .timeline: TimelinePlan(edit: $editing)
                case .weeks: WeeksView()
                case .year: YearView()
                case .habits: HabitsView()
                case .countdowns: CountdownsView()
                case .plugins: PluginsView()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }.sheet(item: $editing) { TaskEditor(task: $0) }
    }
}

private struct PlanCard: View {
    var t: TaskItem
    @Binding var edit: TaskItem?
    var body: some View {
        Button { edit = t } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(t.title).font(.app(.callout).weight(.medium)).strikethrough(t.done).multilineTextAlignment(.leading)
                let s = t.subtasks ?? [], bits = [t.due.map { $0.formatted(.dateTime.month(.abbreviated).day()) }, t.estimate.map { "\($0)m" }, s.isEmpty ? nil : "\(s.filter(\.done).count)/\(s.count)"].compactMap { $0 } + (t.tags ?? []).map { "#" + $0 }
                if !bits.isEmpty { Text(bits.joined(separator: " · ")).font(.app(.caption)).foregroundStyle(.secondary) }
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) { Capsule().fill(Store.shared.tint(goal: t.goalID, task: t.id)).frame(width: 3).padding(.vertical, 8) }
            .background(Color.surface, in: .rect(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.07))).contentShape(.rect)
        }.buttonStyle(.plain).draggable(t.id.uuidString)
    }
}
/// A titled column that takes dropped tasks.
private struct Column: View {
    var name: String, note = "", tasks: [TaskItem]
    @Binding var edit: TaskItem?
    var move: (TaskItem) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(L(name)).font(.app(.callout).weight(.semibold)); Spacer(); Text(note.isEmpty ? "\(tasks.count)" : note).font(.app(.caption)).foregroundStyle(.secondary) }
            ScrollView { LazyVStack(spacing: 8) { ForEach(tasks) { PlanCard(t: $0, edit: $edit) } } }
        }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 16)).contentShape(.rect)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first.flatMap(UUID.init(uuidString:)), let t = Store.shared.task(id) else { return false }
            move(t); return true
        }
    }
}

private struct BoardView: View {
    @Binding var edit: TaskItem?
    @State private var store = Store.shared
    @State private var id: UUID?
    @State private var making = false
    @State private var name = ""
    @State private var cols = "To do, Doing, Review, Done"
    @State private var filter = ""
    @State private var deleting = false
    private var board: TaskBoard { store.data.boards?.first { $0.id == id } ?? TaskBoard(name: "My board", columns: ["To do", "Doing", "Done"]) }
    private var parsed: [String] { cols.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
    var body: some View {
        let b = board, last = b.columns.last ?? "", since = Date().adding(days: -14)
        let list = store.data.tasks.filter { (!$0.done || ($0.doneAt ?? .distantPast) > since) && $0.matches(b.filter ?? "") }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Dropdown("Board", selection: $id, options: [Opt("My board", UUID?.none)] + (store.data.boards ?? []).map { Opt($0.name, UUID?.some($0.id)) }).fixedSize()
                Button("New board") { making = true }.buttonStyle(QuietButton())
                if id != nil { Button("Delete board", role: .destructive) { deleting = true }.buttonStyle(QuietButton()) }
                Spacer()
            }
            GeometryReader { g in
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(b.columns, id: \.self) { c in
                            Column(name: c, tasks: list.filter { place($0, b) == c }, edit: $edit) { t in
                                if (c == last) != t.done { store.toggleDone(t) }
                                if c != last, var n = store.task(t.id) { n.column = c; store.updateTask(n) }
                            }.frame(width: max(230, (g.size.width - 12 * CGFloat(b.columns.count - 1)) / CGFloat(max(1, b.columns.count))))
                        }
                    }.frame(height: g.size.height)
                }
            }
        }.padding(18)
        .alert("New board", isPresented: $making) {
            TextField("Name", text: $name); TextField("Columns", text: $cols); TextField("Filter, like #work p1 (optional)", text: $filter)
            Button("Create") {
                let n = TaskBoard(name: name.trimmingCharacters(in: .whitespaces), columns: parsed, filter: filter.trimmingCharacters(in: .whitespaces).isEmpty ? nil : filter)
                store.data.boards = (store.data.boards ?? []) + [n]; id = n.id; name = ""; filter = ""
            }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || parsed.count < 2)
            Button("Cancel", role: .cancel) {}
        } message: { Text("Separate columns with commas. The last one marks tasks done.") }
        .confirmationDialog("Delete “\(b.name)”? Its tasks stay.", isPresented: $deleting) { Button("Delete board", role: .destructive) { store.data.boards?.removeAll { $0.id == b.id }; id = nil } }
    }
    private func place(_ t: TaskItem, _ b: TaskBoard) -> String { t.done ? b.columns.last ?? "" : b.columns.dropLast().first { $0 == t.column } ?? b.columns.first ?? "" }
}

private struct MatrixView: View {
    @Binding var edit: TaskItem?
    @State private var store = Store.shared
    private static let squares = [("Do first", L("Important, urgent")), ("Schedule", L("Important")), ("Delegate", L("Urgent")), ("Drop", L("Neither"))]
    var body: some View {
        let open = store.data.tasks.filter { !$0.done }
        VStack(alignment: .leading, spacing: 12) {
            Text("Important means P1 or P2. Urgent means due by tomorrow. Dragging a task changes both to fit.").font(.app(.caption)).foregroundStyle(.secondary)
            ForEach([0, 2], id: \.self) { r in HStack(spacing: 12) { ForEach([r, r + 1], id: \.self) { q in
                Column(name: Self.squares[q].0, note: Self.squares[q].1, tasks: open.filter { $0.quadrant == q }, edit: $edit) { t in
                    var t = t
                    if (t.priority >= 3) != (q < 2) { t.priority = q < 2 ? 3 : 1 }
                    if t.urgent != (q % 2 == 0) { t.due = Date().startOfDay.adding(days: t.urgent ? 7 : 0) }
                    store.updateTask(t)
                }
            } } }
        }.padding(18)
    }
}

/// Title with earlier, today and later.
private struct Stepper3: View {
    var label: String, back: () -> Void, now: () -> Void, next: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            Text(L(label)).font(.app(size: 15, weight: .semibold)); Spacer()
            Button(action: back) { Image(systemName: "chevron.left") }.accessibilityLabel("Earlier")
            Button("Today", action: now)
            Button(action: next) { Image(systemName: "chevron.right") }.accessibilityLabel("Later")
        }.buttonStyle(QuietButton())
    }
}
private func short(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
private func gap(_ a: Date, _ b: Date) -> Int { Calendar.current.dateComponents([.day], from: a.startOfDay, to: b.startOfDay).day ?? 0 }
@MainActor private func openDay(_ d: Date) { Nav.shared.jump = d; Nav.shared.page = .today }

private struct TimelinePlan: View {
    @Binding var edit: TaskItem?
    @State private var store = Store.shared
    @State private var s = Date().startOfWeek
    var body: some View {
        let n = 35, end = s.adding(days: n), now = gap(s, Date())
        let rows = store.data.tasks.compactMap { t -> (t: TaskItem, a: Date, z: Date)? in
            guard !t.done, let z = t.due?.startOfDay else { return nil }
            let a = min(t.starts?.startOfDay ?? z, z); return z >= s && a < end ? (t, a, z) : nil
        }.sorted { ($0.a, $0.z) < ($1.a, $1.z) }
        VStack(spacing: 12) {
            Stepper3(label: "\(short(s)) – \(short(end.adding(days: -1)))", back: { s = s.adding(days: -14) }, now: { s = Date().startOfWeek }, next: { s = s.adding(days: 14) })
            if rows.isEmpty { Text("No dated tasks here. Give a task a start and due date to see its bar.").foregroundStyle(.secondary).padding(.top, 40) }
            GeometryReader { g in
                let w = g.size.width / CGFloat(n)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 0) { ForEach(0..<5, id: \.self) { i in Text(short(s.adding(days: i * 7))).frame(width: w * 7, alignment: .leading) } }.font(.app(.caption)).foregroundStyle(.secondary)
                        ForEach(rows, id: \.t.id) { r in
                            let x = max(0, gap(s, r.a)), len = min(n, gap(s, r.z) + 1) - x, c = store.tint(goal: r.t.goalID, task: r.t.id)
                            Button { edit = r.t } label: {
                                Text(r.t.title).font(.app(.caption).weight(.medium)).lineLimit(1).fixedSize().padding(.horizontal, 8).foregroundStyle(c.ink)
                                    .frame(width: max(8, w * CGFloat(len)), height: 28, alignment: .leading).background(c.wash, in: .rect(cornerRadius: 8)).contentShape(.rect)
                            }.buttonStyle(.plain).padding(.leading, w * CGFloat(x)).accessibilityLabel("\(r.t.title), due \(short(r.z))")
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.overlay(alignment: .leading) { if (0..<n).contains(now) { Rectangle().fill(Color.brand.opacity(0.6)).frame(width: 2).offset(x: (CGFloat(now) + 0.5) * w).allowsHitTesting(false) } }
            }
        }.padding(18)
    }
}

private struct WeeksView: View {
    @State private var store = Store.shared
    @State private var s = Date().startOfWeek
    @AppStorage("viewsWeeks") private var n = 3
    var body: some View {
        VStack(spacing: 12) {
            Stepper3(label: "\(short(s)) – \(short(s.adding(days: n * 7 - 1)))", back: { s = s.adding(days: -7) }, now: { s = Date().startOfWeek }, next: { s = s.adding(days: 7) })
            Dropdown("Show", selection: $n, options: [2, 3, 4, 6].map { Opt("\($0) weeks", $0) }).fixedSize().frame(maxWidth: .infinity, alignment: .leading)
            GeometryReader { g in
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                    ForEach(0..<(n * 7), id: \.self) { i in cell(s.adding(days: i), i).frame(height: max(40, (g.size.height - CGFloat(n - 1) * 6) / CGFloat(n))) }
                }
            }
        }.padding(18)
    }
    private func cell(_ d: Date, _ i: Int) -> some View {
        let cal = Calendar.current, today = cal.isDateInToday(d)
        let all = store.blocks(on: d).sorted { $0.start < $1.start }.map { ($0.title, store.tint(goal: $0.goalID, task: $0.taskID)) }
            + store.data.tasks.filter { t in !t.done && t.due.map { cal.isDate($0, inSameDayAs: d) } == true }.map { ("○ " + $0.title, store.tint(goal: $0.goalID, task: $0.id)) }
        return Button { openDay(d) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(i == 0 || cal.component(.day, from: d) == 1 ? short(d) : d.formatted(.dateTime.day())).font(.app(.caption).weight(today ? .bold : .medium)).foregroundStyle(today ? Color.brand : .primary)
                ForEach(Array(all.prefix(5).enumerated()), id: \.offset) { _, x in
                    Text(x.0).font(.app(size: 11, weight: .medium)).lineLimit(1).padding(.horizontal, 5).padding(.vertical, 1).frame(maxWidth: .infinity, alignment: .leading).background(x.1.wash, in: .rect(cornerRadius: 5)).foregroundStyle(x.1.ink)
                }
                if all.count > 5 { Text("+\(all.count - 5) more").font(.app(size: 10)).foregroundStyle(.secondary) }
            }.padding(6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(today ? Color.brandSoft : Color.primary.opacity(0.035), in: .rect(cornerRadius: 10)).clipped().contentShape(.rect)
        }.buttonStyle(.plain)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first.flatMap(UUID.init(uuidString:)), var t = store.task(id) else { return false }
            t.due = d.startOfDay; store.updateTask(t); return true
        }
    }
}

private struct YearView: View {
    @State private var store = Store.shared
    @State private var y = Calendar.current.component(.year, from: Date())
    var body: some View {
        let hrs = store.data.sessions.reduce(into: [String: Double]()) { $0[$1.start.dayKey, default: 0] += $1.seconds / 3600 }
        let due = Set(store.data.tasks.filter { !$0.done }.compactMap { $0.due?.dayKey })
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Stepper3(label: String(y), back: { y -= 1 }, now: { y = Calendar.current.component(.year, from: Date()) }, next: { y += 1 })
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12, alignment: .top)], spacing: 12) { ForEach(1...12, id: \.self) { month($0, hrs, due) } }
                Text("Darker days had more focus time. A dot means something is due.").font(.app(.caption)).foregroundStyle(.secondary)
            }.padding(18)
        }
    }
    private func month(_ m: Int, _ hrs: [String: Double], _ due: Set<String>) -> some View {
        let first = Calendar.current.date(from: DateComponents(year: y, month: m, day: 1))!, lead = gap(first.startOfWeek, first), len = Calendar.current.range(of: .day, in: .month, for: first)!.count
        return VStack(alignment: .leading, spacing: 8) {
            Text(first.formatted(.dateTime.month(.wide))).font(.app(.callout).weight(.semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 3) {
                ForEach(0..<(lead + len), id: \.self) { i in
                    if i < lead { Color.clear.frame(height: 24) } else {
                        let d = first.adding(days: i - lead), k = d.dayKey, h = hrs[k] ?? 0
                        Button { openDay(d) } label: {
                            Text("\(i - lead + 1)").font(.app(size: 11, weight: Calendar.current.isDateInToday(d) ? .bold : .regular)).frame(maxWidth: .infinity).frame(height: 24)
                                .background(Color.brand.opacity(min(0.8, h * 0.2)), in: .rect(cornerRadius: 6))
                                .overlay(alignment: .bottom) { if due.contains(k) { Circle().fill(Color.brand).frame(width: 4, height: 4) } }
                                .overlay { if Calendar.current.isDateInToday(d) { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.brand) } }.contentShape(.rect)
                        }.buttonStyle(.plain).accessibilityLabel("\(short(d)), \(String(format: "%.1f", h)) hours focused\(due.contains(k) ? ", something due" : "")")
                    }
                }
            }
        }.padding(14).background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 16))
    }
}

extension Store {
    func tick(_ h: Habit, _ d: Date = Date()) {
        guard let i = data.habits?.firstIndex(where: { $0.id == h.id }) else { return }
        let k = d.dayKey
        if data.habits![i].days.contains(k) { data.habits![i].days.removeAll { $0 == k } } else { data.habits![i].days = (data.habits![i].days + [k]).sorted() }
    }
}
private struct HabitsView: View {
    @State private var store = Store.shared
    @State private var name = ""
    @State private var deleting: Habit?
    var body: some View {
        let since = Date().adding(days: -29).dayKey, today = Date().dayKey
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(store.data.habits ?? []) { h in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(h.name).font(.app(.body).weight(.semibold))
                                Text("\(h.streak()) day streak · \(Int((Double(h.days.filter { $0 >= since && $0 <= today }.count) / 30 * 100).rounded()))% of the last 30 days · \(h.days.count) in all").font(.app(.caption)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { deleting = h } label: { Image(systemName: "trash") }.buttonStyle(QuietButton()).accessibilityLabel("Delete \(h.name)")
                        }
                        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 5) { ForEach(-13...0, id: \.self) { i in
                            let d = Date().adding(days: i), on = h.days.contains(d.dayKey)
                            Button { store.tick(h, d) } label: {
                                Text(d.formatted(.dateTime.day())).font(.app(.caption).weight(.medium)).frame(width: 30, height: 30).foregroundStyle(on ? Color.onBrand : .secondary)
                                    .background(on ? Color.brand : Color.primary.opacity(0.06), in: .circle).contentShape(.circle)
                            }.buttonStyle(.plain).accessibilityLabel("\(h.name), \(short(d))").accessibilityAddTraits(on ? .isSelected : [])
                        } } }.defaultScrollAnchor(.trailing)
                    }.padding(14).background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 16))
                }
                TextField("Add a habit, like Read 10 pages", text: $name).field().onSubmit {
                    let n = name.trimmingCharacters(in: .whitespaces); if !n.isEmpty { store.data.habits = (store.data.habits ?? []) + [Habit(name: n)] }; name = ""
                }
            }.padding(18).frame(maxWidth: 760)
        }.confirmationDialog("Delete “\(deleting?.name ?? "")” and its history?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete habit", role: .destructive) { [deleting] in store.data.habits?.removeAll { $0.id == deleting?.id } }
        }
    }
}

private struct CountdownsView: View {
    @State private var store = Store.shared
    @State private var title = ""
    @State private var date = Date().startOfDay.adding(days: 7)
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                    ForEach((store.data.countdowns ?? []).sorted { ($0.date < Date().startOfDay ? 1 : 0, $0.date) < ($1.date < Date().startOfDay ? 1 : 0, $1.date) }) { c in
                        let n = gap(Date(), c.date)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack { Text(c.title).font(.app(.callout).weight(.medium)).lineLimit(1); Spacer()
                                Button { store.data.countdowns?.removeAll { $0.id == c.id } } label: { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Delete \(c.title)") }
                            Text("\(abs(n))").font(.app(size: 40, weight: .bold)).monospacedDigit().foregroundStyle(Color.brand)
                            Text(L(n == 0 ? "Today" : "day\(abs(n) == 1 ? "" : "s") \(n < 0 ? "ago" : "to go")") + " · " + c.date.formatted(date: .abbreviated, time: .omitted)).font(.app(.caption)).foregroundStyle(.secondary)
                        }.padding(14).background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 16))
                    }
                }
                HStack {
                    TextField("Finals, launch day, a trip", text: $title).field()
                    DatePicker("Date", selection: $date, displayedComponents: .date).labelsHidden()
                    Button("Add") { store.data.countdowns = (store.data.countdowns ?? []) + [Countdown(title: title.trimmingCharacters(in: .whitespaces), date: date.startOfDay)]; title = "" }
                        .buttonStyle(PillButton()).disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }.padding(18).frame(maxWidth: 900)
        }
    }
}

// MARK: - Pieces used on other screens

/// Day panel: too much planned, today's habits, the next countdown.
struct DayExtras: View {
    @State private var store = Store.shared
    var body: some View {
        let w = store.workload(), next = (store.data.countdowns ?? []).filter { $0.date >= Date().startOfDay }.min { $0.date < $1.date }
        if w.planned > w.limit {
            Label("\(hm(Double(w.planned) * 60)) planned, \(hm(Double(w.planned - w.limit) * 60)) over your day", systemImage: "exclamationmark.triangle").lineLimit(2).fixedSize(horizontal: false, vertical: true).font(.app(.caption).weight(.medium)).foregroundStyle(.orange)
        }
        ForEach(store.data.habits ?? []) { h in
            let on = h.days.contains(Date().dayKey)
            Button { store.tick(h) } label: { HStack { Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.brand : .secondary); Text(h.name); Spacer(); Text("\(h.streak())").foregroundStyle(.secondary).monospacedDigit() }.font(.app(.callout)).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel("\(h.name), \(h.streak()) day streak").accessibilityAddTraits(on ? .isSelected : [])
        }
        if let c = next { let n = gap(Date(), c.date); Text(n == 0 ? "\(c.title) is today" : n == 1 ? "1 day to \(c.title)" : "\(n) days to \(c.title)").font(.app(.caption)).foregroundStyle(.secondary) }
    }
}

/// Task editor: planned time, sub-tasks, tags, reminders, work log.
struct PlanFields: View {
    @Binding var task: TaskItem
    @State private var sub = ""
    @State private var tags = ""
    @State private var note: String?
    @State private var place = ""
    @State private var logging = false
    private var store: Store { Store.shared }
    var body: some View {
        Section("Plan") {
            LabeledContent("Planned minutes") { TextField("None", value: Binding(get: { task.estimate }, set: { task.estimate = $0.flatMap { $0 > 0 ? min($0, 6000) : nil } }), format: .number).multilineTextAlignment(.trailing).labelsHidden() }
            if task.estimate == nil, let m = store.suggestMinutes(task.title, area: task.areaID) { Button("Similar tasks took \(m)m. Use that") { task.estimate = m } }
            if (task.estimate ?? 0) > 0 {
                Button("Split into free time") { store.updateTask(task); let n = store.split(task); note = n == 0 ? L("It's already fully booked, or there's no free time in the next two weeks.") : n == 1 ? L("Booked 1 block.") : String(localized: "Booked \(n) blocks.") }
            }
            Toggle("Start date", isOn: Binding(get: { task.starts != nil }, set: { task.starts = $0 ? Date().startOfDay : nil }))
            if task.starts != nil { DatePicker("Starts", selection: Binding(get: { task.starts ?? Date() }, set: { task.starts = $0.startOfDay }), displayedComponents: .date) }
            TextField("Tags, separated by spaces", text: $tags).onAppear { tags = (task.tags ?? []).joined(separator: " ") }
                .onChange(of: tags) { let t = tags.split { $0 == " " || $0 == "," || $0 == "#" }.map(String.init).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }; task.tags = t.isEmpty ? nil : t }
            if let note { Text(note).font(.app(.caption)).foregroundStyle(.secondary) }
        }
        Section("Sub-tasks") {
            ForEach(task.subtasks ?? []) { s in
                HStack {
                    Button { if let i = task.subtasks?.firstIndex(where: { $0.id == s.id }) { task.subtasks![i].done.toggle() } } label: { Image(systemName: s.done ? "checkmark.circle.fill" : "circle").foregroundStyle(s.done ? Color.brand : .secondary) }.buttonStyle(.plain).accessibilityLabel(s.done ? "Done" : "Not done")
                    Text(s.title).strikethrough(s.done); Spacer()
                    Button { task.subtasks?.removeAll { $0.id == s.id }; if task.subtasks?.isEmpty == true { task.subtasks = nil } } label: { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Remove \(s.title)")
                }
            }
            TextField("Add a sub-task", text: $sub).onSubmit { let t = sub.trimmingCharacters(in: .whitespaces); if !t.isEmpty { task.subtasks = (task.subtasks ?? []) + [Subtask(title: t)] }; sub = "" }
        }
        Section("Reminders") {
            ForEach((task.reminders ?? []).indices, id: \.self) { i in
                HStack {
                    DatePicker("Remind me", selection: Binding(get: { task.reminders.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? Date() }, set: { if task.reminders?.indices.contains(i) == true { task.reminders![i] = $0 } }))
                    Button { task.reminders?.remove(at: i); if task.reminders?.isEmpty == true { task.reminders = nil } } label: { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Remove reminder")
                }
            }
            Button("Add a reminder") {
                let base = task.due.flatMap { Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: $0) } ?? Date()
                task.reminders = (task.reminders ?? []) + [base > Date() ? base : Calendar.current.dateInterval(of: .hour, for: Date())!.end]
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
            if task.reminders != nil { Toggle("Keep ringing until I open it", isOn: Binding(get: { task.nag ?? false }, set: { task.nag = $0 ? true : nil })) }
            if let p = task.place { HStack { Label(p.name, systemImage: "mappin.and.ellipse"); Spacer(); Button("Remove") { task.place = nil } } }
            else {
                TextField("Remind me at an address", text: $place).onSubmit {
                    let q = place.trimmingCharacters(in: .whitespaces); guard !q.isEmpty else { return }
                    Places.manager.requestWhenInUseAuthorization()
                    Task {
                        if let c = try? await CLGeocoder().geocodeAddressString(q).first?.location?.coordinate { task.place = TaskPlace(name: q, lat: c.latitude, lon: c.longitude); place = "" } else { note = L("That address wasn't found.") }
                    }
                }
            }
        }
        if let x = Apps.shared.target(task) {
            let secs = store.unlogged(task)
            Section { Button(logging ? "Sending…" : "Log \(hm(Double(secs))) to \(x.kind)") {
                logging = true
                Task {
                    do {
                        try await Apps.shared.log(task, x, seconds: secs); task.logged = (task.logged ?? 0) + secs / 60 * 60
                        if let i = store.data.tasks.firstIndex(where: { $0.id == task.id }) { store.data.tasks[i].logged = task.logged }   // kept even if the editor is cancelled
                        note = String(localized: "Logged to \(x.kind).")
                    } catch { note = error.localizedDescription }
                    logging = false
                }
            }.disabled(logging) }
        }
    }
    #if os(iOS)
    #endif
}

struct CSVFile: FileDocument {
    static let readableContentTypes = [UTType.commaSeparatedText]
    var text = ""
    init(_ s: String) { text = s }
    init(configuration c: ReadConfiguration) throws { text = String(decoding: c.file.regularFileContents ?? Data(), as: UTF8.self) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}

struct PlanSettings: View {
    @State private var store = Store.shared
    @State private var exporting = false
    private static let accents: [(String, String?)] = [("Green", nil), ("Blue", "#3B82F6"), ("Purple", "#8B5CF6"), ("Pink", "#EC4899"), ("Orange", "#F97316"), ("Red", "#EF4444"), ("Teal", "#14B8A6")]
    var body: some View {
        @Bindable var s = store
        Section("Look") {
            Dropdown("Language", selection: $s.data.prefs.lang, options: [Opt("Match the system", String?.none)] + Lang.all.map { l in Opt(verbatim: l.0, String?.some(l.1)) })
            if let l = store.data.prefs.lang, l != Lang.shown { Text("Close and open Bearing to finish switching the language.").font(.app(.caption)).foregroundStyle(.secondary) }
            Dropdown("Appearance", selection: $s.data.prefs.appearance, options: [Opt("System", String?.none), Opt("Light", "light"), Opt("Dark", "dark")])
            Dropdown("Accent", selection: $s.data.prefs.accent, options: Self.accents.map { Opt(L($0.0), $0.1, $0.1.flatMap(Color.init(hex:))) } + (custom.map { [Opt("Custom", String?.some($0))] } ?? []))
            ThemeRows()
            Dropdown("Second time zone", selection: $s.data.prefs.zone, options: [Opt("None", String?.none)] + TimeZone.knownTimeZoneIdentifiers.map { Opt($0.replacingOccurrences(of: "_", with: " "), String?.some($0)) })
        }
        Section {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { d in HoursRow(name: Calendar.current.weekdaySymbols[d], hours: Binding(
                get: { s.data.prefs.hours?[String(d)] }, set: { var h = s.data.prefs.hours ?? [:]; h[String(d)] = $0; s.data.prefs.hours = h.isEmpty ? nil : h })) }
        } header: { Text("Working hours") } footer: { Text("Used when Bearing looks for free time. “Usual” follows your normal day.").font(.app(.caption)).foregroundStyle(.secondary) }
        if let areas = s.data.areas?.filter({ $0.archived != true && $0.done != true }), !areas.isEmpty {
            Section("Hours for one class or project") {
                ForEach(areas) { a in HoursRow(name: a.name, hours: Binding(get: { s.data.areas?.first { $0.id == a.id }?.hours }, set: { h in if let i = s.data.areas?.firstIndex(where: { $0.id == a.id }) { s.data.areas![i].hours = h } })) }
            }
        }
        Section {
            Dropdown("Gap between blocks", selection: $s.data.prefs.buffer, options: [Opt("None", Int?.none)] + [5, 10, 15, 30].map { Opt("\($0) min", Int?.some($0)) })
            Dropdown("Warn when a day goes over", selection: $s.data.prefs.capacity, options: [Opt("Working hours", Int?.none)] + (2...12).map { Opt("\($0) hours", Int?.some($0 * 60)) })
            Dropdown("Remind me to take a break", selection: $s.data.prefs.breakEvery, options: [Opt("Off", Int?.none)] + [25, 45, 60, 90].map { Opt("Every \($0) min of focus", Int?.some($0)) })
            Toggle("Move blocks when they clash or I finish early", isOn: Binding(get: { s.data.prefs.autoMove ?? false }, set: { s.data.prefs.autoMove = $0 ? true : nil }))
        } header: { Text("Scheduling") } footer: { Text("Only today's later blocks that belong to a task move. Undo is above the calendar.").font(.app(.caption)).foregroundStyle(.secondary) }
        Section { Button("Export timesheet (CSV)") { exporting = true } }
            .fileExporter(isPresented: $exporting, document: CSVFile(exporting ? store.timesheet : ""), contentType: .commaSeparatedText, defaultFilename: "Bearing timesheet") { _ in }
    }
    private var custom: String? { store.data.prefs.accent.flatMap { a in Self.accents.contains { $0.1 == a } ? nil : a } }
}
private struct HoursRow: View {
    var name: String
    @Binding var hours: [Int]?
    var body: some View {
        let h = hours ?? [], off = h.count == 2 && h[0] == h[1]
        HStack {
            Dropdown(name, selection: Binding(get: { hours == nil ? 0 : off ? 1 : 2 }, set: { hours = $0 == 0 ? nil : $0 == 1 ? [0, 0] : [9, 17] }), options: [Opt("Usual", 0), Opt("Day off", 1), Opt("Set hours", 2)])
            if hours != nil, !off, h.count == 2 {
                Dropdown("From", selection: Binding(get: { h[0] }, set: { hours = [$0, max($0 + 1, h[1])] }), options: (0..<24).map { Opt("\($0):00", $0) }).labelsHidden()
                Dropdown("To", selection: Binding(get: { h[1] }, set: { hours = [min(h[0], $0 - 1), $0] }), options: (1...24).map { Opt("\($0):00", $0) }).labelsHidden()
            }
        }
    }
}

/// Picks a color theme, or makes one: page, card and text, apart for light and dark.
private struct ThemeRows: View {
    @State private var store = Store.shared
    @Environment(\.colorScheme) private var scheme
    @State private var dark: Bool?
    private static let stock = Theme(name: "Custom", light: .init(bg: "#F3F6F4", card: "#FFFFFF", ink: "#18181B"), dark: .init(bg: "#0C0F0E", card: "#18181D", ink: "#F4F4F5"))
    var body: some View {
        let th = store.data.prefs.theme, side: WritableKeyPath<Theme, Theme.Side> = dark ?? (scheme == .dark) ? \.dark : \.light, now = (th ?? Self.stock)[keyPath: side]
        Dropdown("Color theme", selection: Binding(get: { th?.name ?? "" }, set: { n in
            guard n != "Custom" || th == nil else { return }
            var t = Theme.presets.first { $0.name == n } ?? (n == "Custom" ? Self.stock : nil)
            if let a = t?.accent { store.data.prefs.accent = a }; t?.accent = nil; store.data.prefs.theme = t
        }), options: [Opt("Bearing", "")] + Theme.presets.map { t in Opt(L(t.name), t.name, Color(hex: t[keyPath: side].bg)) } + [Opt("Custom", "Custom")])
        if th != nil {
            DisclosureGroup("Make your own") {
                Picker("Colors for", selection: Binding(get: { dark ?? (scheme == .dark) }, set: { dark = $0 })) { Text("Light").tag(false); Text("Dark").tag(true) }.pickerStyle(.segmented)
                pick("Page", side.appending(path: \.bg)); pick("Card", side.appending(path: \.card)); pick("Text", side.appending(path: \.ink))
                if min(Self.contrast(now.ink, now.bg), Self.contrast(now.ink, now.card)) < 4.5 { Label("This text is hard to read on these colors", systemImage: "exclamationmark.triangle").font(.app(.caption)).foregroundStyle(.secondary) }
            }
        }
    }
    private func pick(_ name: LocalizedStringKey, _ k: WritableKeyPath<Theme, String>) -> some View {
        ColorPicker(name, selection: Binding(get: { Color(hex: (store.data.prefs.theme ?? Self.stock)[keyPath: k]) ?? .gray }, set: { c in
            var t = store.data.prefs.theme ?? Self.stock; t[keyPath: k] = c.hexString; t.name = "Custom"; store.data.prefs.theme = t
        }), supportsOpacity: false)
    }
    static func contrast(_ a: String, _ b: String) -> Double {
        func lum(_ h: String) -> Double {
            guard let r = Color(hex: h)?.resolve(in: EnvironmentValues()) else { return 0 }
            return 0.2126 * Double(r.linearRed) + 0.7152 * Double(r.linearGreen) + 0.0722 * Double(r.linearBlue)
        }
        let x = lum(a), y = lum(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}
