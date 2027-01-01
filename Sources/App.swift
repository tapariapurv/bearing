import SwiftUI
import AVFoundation
import UserNotifications
#if os(macOS)
import AppKit
#endif

enum Page: String, CaseIterable, Identifiable {
    case today = "Today", goals = "Goals", week = "Week", tasks = "Tasks", focus = "Focus", coach = "Coach", journal = "Journal", capture = "Capture", insights = "Insights", projects = "Projects", month = "Month", views = "Views"
    var id: String { rawValue }
    var icon: String { switch self {
        case .today: "sun.max"; case .goals: "scope"; case .week: "calendar"; case .tasks: "checklist"; case .focus: "timer"
        case .coach: "bubble.left.and.text.bubble.right"; case .journal: "book"; case .capture: "waveform"; case .insights: "chart.bar"; case .projects: "folder"; case .month: "calendar.badge.clock"; case .views: "square.grid.2x2" } }
    var tint: Color { switch self {
        case .today: goalPalette[6]; case .goals: goalPalette[1]; case .week: goalPalette[0]; case .tasks: goalPalette[2]; case .focus: goalPalette[3]
        case .coach: goalPalette[7]; case .journal: goalPalette[4]; case .capture: goalPalette[5]; case .insights: goalPalette[0]; case .projects: goalPalette[5]; case .month: goalPalette[0]; case .views: goalPalette[4] } }
}
@Observable @MainActor final class Nav {
    static let shared = Nav()
    var page = Page.today
    var coachDraft = ""        // text waiting in the coach composer
    var seasonSetup = false
    var taskView = TaskView.all(Store.shared.data.prefs.system == .classes)
    var dailySync = false
    var weekReview = false
    var lifeCheck = false
    var reflect = false
    var checkIn: CheckIn?      // the check-in being answered or edited
    var showTasks = true       // left tasks panel
    var side = false           // coach in the right panel
    var jump: Date?            // a day the Day view should open on
}

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        MainActor.assumeIsolated {
            let args = CommandLine.arguments
            if args.contains("--selftest") { selfTest(); return }
            if let i = args.firstIndex(of: "--transcribe"), i + 1 < args.count {
                let u = URL(fileURLWithPath: args[i + 1])
                Task { do { print(try await Voice.transcribe(u)); exit(0) } catch { print("ERROR", error); exit(1) } }
                return
            }
            if args.contains("--coachtest") { // live check against a running local model, on demo data
                Snapshot.demo()
                Task {
                    do {
                        let r = try await AI.complete(system: Coach.system, prompt: "In one sentence, what should I do first today?")
                        print("REPLY:", r)
                        let d = try await Coach.draftWeek()
                        print("PLAN:", d.changes.count, "changes;", d.summary ?? "")
                        try await Coach.reviewGoals()
                        for g in Store.shared.data.goals { print("GOAL:", g.title, g.status, g.coachNote) }
                        exit(0)
                    } catch { print("ERROR", error.localizedDescription); exit(1) }
                }
                return
            }
            if let i = args.firstIndex(of: "--snapshot"), i + 2 < args.count { Snapshot.run(dir: args[i + 1], dark: args[i + 2] == "dark"); return }
            Blocker.shared.clearStale()
            Todoist.shared.start(); Agents.shared.start(); FocusBeacon.shared.start(); CheckIns.shared.start(); Apps.shared.start(); Reminders.sync(); WidgetBridge.publish()
            Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in Task { CheckIns.shared.tick(); await Sync.pull() } }   // brings in web and remote-agent changes
            if GoogleCalendar.shared.connected { GoogleCalendar.shared.start(); Task { await Sync.pull() } }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            if CalendarService.shared.granted { Task { await CalendarService.shared.request() } }
            Updater.shared.start()
        }
    }
    func applicationWillTerminate(_ n: Notification) {
        MainActor.assumeIsolated {
            if Focus.shared.active { Focus.shared.finish() }
            Store.shared.saveNow()
        }
    }
    func applicationDidBecomeActive(_ n: Notification) { MainActor.assumeIsolated { if !Store.isTesting { Todoist.shared.nudge(); Task { await Sync.pull() } } } }
    func application(_ a: NSApplication, open urls: [URL]) { MainActor.assumeIsolated {
        for u in urls {
            if u.host == "connect" { Task { await Agents.shared.connect(u) } } // Raycast sign-in
            else if let p = Page.allCases.first(where: { $0.rawValue.lowercased() == u.host?.lowercased() }) { Nav.shared.page = p } // bearing://today from emails
        }
    } }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false } // the menu bar stays
}

@main struct BearingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @State private var focus = Focus.shared
    var body: some Scene {
        Window("Bearing", id: "main") {
            RootView().frame(minWidth: 960, minHeight: 620)
        }
        .defaultSize(width: 1240, height: 800)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(after: .appInfo) { Button("Check for Updates…") { Task { await Updater.shared.check(manual: true) } } }
            CommandMenu("Go") {
                ForEach(Array(Page.allCases.enumerated()), id: \.element) { i, p in
                    Button(p.rawValue) { Nav.shared.page = p }.keyboardShortcut(i < 10 ? KeyboardShortcut(KeyEquivalent(Character("\((i + 1) % 10)"))) : nil)
                }
            }
            CommandMenu("Session") {
                Button(focus.active ? "End Session" : "Start Focus") { focus.active ? focus.requestStop() : focus.begin() }.keyboardShortcut("f", modifiers: [.command, .shift])
                Button(focus.paused ? "Resume" : "Pause") { focus.togglePause() }.keyboardShortcut("p", modifiers: [.command, .shift]).disabled(!focus.active)
            }
        }
        Settings { SettingsView().bearingStyle() }
        MenuBarExtra {
            MenuBarView().bearingStyle()
        } label: {
            if focus.active { Label(focus.display, systemImage: focus.phase == .rest ? "cup.and.saucer" : "timer").monospacedDigit().labelStyle(.titleAndIcon) } else { Image(systemName: "safari") }
        }
        .menuBarExtraStyle(.window)
    }
}
#endif

struct PageView: View {
    let page: Page
    var body: some View {
        switch page {
        case .today: WeekPage(dayMode: true); case .goals: GoalsPage(); case .week: WeekPage(); case .tasks: TasksPage(); case .focus: FocusPage()
        case .coach: CoachPage(); case .journal: JournalPage(); case .capture: CapturePage(); case .insights: InsightsPage(); case .projects: ProjectsPage(); case .month: MonthPage(); case .views: ViewsPage()
        }
    }
}

// MARK: - Menu bar

enum QuickKind: String, CaseIterable {
    case task = "Task", note = "Note", journal = "Journal"
    var icon: String { switch self { case .task: "checkmark.circle"; case .note: "note.text"; case .journal: "book.closed" } }
    var prompt: String { switch self { case .task: "Add a task"; case .note: "Jot a note"; case .journal: "Add to today's journal" } }
}
extension Store {
    func quickAdd(_ raw: String, as kind: QuickKind) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }
        switch kind {
        case .task: addTyped(t)
        case .note: data.captures.append(Capture(title: t, source: "Notes", text: t))
        case .journal:
            let key = Date().dayKey
            if let i = data.journal.firstIndex(where: { $0.id == key }) { data.journal[i].text += (data.journal[i].text.isEmpty ? "" : "\n") + t }
            else { data.journal.append(JournalEntry(id: key, prompt: Prompts.today(Date()), text: t)) }
        }
    }
}

#if os(macOS)
struct MenuBarView: View {
    enum Tab: String, CaseIterable { case today = "Today", tasks = "Tasks", goals = "Goals" }
    @State private var focus = Focus.shared
    @State private var music = Music.shared
    @State private var store = Store.shared
    @State private var calendar = CalendarService.shared
    @State private var tab: Tab
    init(tab: Tab = .today) { _tab = State(initialValue: tab) }
    @State private var kind = QuickKind.task
    @State private var quick = ""
    @Environment(\.openWindow) private var openWindow

    private var nextBlock: Block? { store.data.blocks.filter { $0.end > Date() }.min { $0.start < $1.start } }
    private var openTasks: [TaskItem] {
        store.data.tasks.filter { !$0.done }.sorted { a, b in
            switch (a.due, b.due) {
            case let (x?, y?) where x != y: x < y
            case (_?, nil): true
            case (nil, _?): false
            default: a.priority > b.priority
            }
        }
    }
    private func open(_ p: Page) { Nav.shared.page = p; openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }

    var body: some View {
        @Bindable var s = store
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) { hero(s) }.padding(10).card()
            TextField("Add a task", text: $quick).field().onSubmit { store.quickAdd(quick, as: .task); quick = "" }
            ParseHint(text: quick)
            Divider()
            ScrollView {
                let later = openTasks.filter { ($0.due ?? .distantFuture) >= Date().startOfDay.adding(days: 1) }.prefix(8)
                VStack(alignment: .leading, spacing: 6) {
                    header("Today"); agenda
                    if !later.isEmpty { header("Later").padding(.top, 4); ForEach(later) { taskRow($0) } }
                }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 200).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack(spacing: 2) {
                icon(music.playing ? "pause.fill" : "play.fill", music.playing ? "Pause music" : "Play music") { music.toggle() }
                icon("forward.fill", "Next track") { music.next() }
                icon("hand.raised", "Block distractions during focus", on: store.data.prefs.blockDuringFocus) { s.data.prefs.blockDuringFocus.toggle() }
                Spacer(minLength: 4)
                Button("Open Bearing") { open(Nav.shared.page) }.buttonStyle(.plain).font(.app(.callout)).foregroundStyle(.secondary)
                SettingsLink { Image(systemName: "gearshape").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 24, height: 24).contentShape(.rect) }
                    .buttonStyle(.plain).hint("Settings", does: "Open settings", important: true).accessibilityLabel("Settings")
                icon("power", "Quit Bearing") { NSApp.terminate(nil) }
            }
        }
        .padding(12).frame(width: 300)
    }

    @ViewBuilder private func hero(_ s: Store) -> some View {
        @Bindable var s = s
        if focus.active {
            HStack(alignment: .firstTextBaseline) {
                Text(focus.phase == .rest ? "Break" : (focus.title.isEmpty ? "Focus" : focus.title)).font(.app(.headline)).lineLimit(1)
                Spacer()
                Text(focus.display).font(.app(size: 28, weight: .semibold)).monospacedDigit().foregroundStyle(store.goal(focus.goalID).map { goalColor($0.color) } ?? Color.primary)
            }
            if focus.mode != .stopwatch {
                let total = max(1, focus.phase == .rest ? focus.restLength : focus.workLength)
                ProgressView(value: 1 - min(1, focus.phaseLeft / total)).tint(store.goal(focus.goalID).map { goalColor($0.color) } ?? Color.brand)
            }
            TimerButtons()
        } else {
            HStack(spacing: 10) {
                ZStack {
                    Circle().stroke(Color.brand.opacity(0.18), lineWidth: 4)
                    Circle().trim(from: 0, to: Double(store.dayScore) / 100).stroke(Color.brand, style: .init(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                    Text("\(store.dayScore)").font(.app(size: 12, weight: .semibold)).monospacedDigit()
                }.frame(width: 36, height: 36).accessibilityLabel("Day score \(store.dayScore)")
                VStack(alignment: .leading, spacing: 2) {
                    Text(nextBlock.map { "Next: \($0.title)" } ?? "Nothing planned").font(.app(.headline)).lineLimit(1)
                    Text(nextBlock.map { "\($0.start.formatted(.dateTime.weekday().hour().minute())) to \($0.end.clock)" } ?? "\(hm(focusedToday)) focused today").font(.app(.caption)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Button("Start") {
                    if let b = nextBlock, Calendar.current.isDateInToday(b.start) { focus.begin(title: b.title, goal: b.goalID, task: b.taskID) } else { focus.begin() }
                }.buttonStyle(PillButton())
            }
        }
    }
    private var focusedToday: Double { store.data.sessions.filter { $0.start >= Date().startOfDay }.reduce(0) { $0 + $1.seconds } }

    @ViewBuilder private var agenda: some View {
        let now = Date(), blocks = store.blocks(on: now).filter { $0.end > now }
        let events = calendar.events(from: now, to: now.startOfDay.adding(days: 1)).filter { !$0.allDay && $0.end > now }
        let rows: [(id: String, title: String, start: Date, end: Date, color: Color, block: Block?)] =
            (blocks.map { ($0.id.uuidString, $0.title, $0.start, $0.end, store.goal($0.goalID).map { goalColor($0.color) } ?? Color.brand, $0) }
             + events.map { ($0.id, $0.title, $0.start, $0.end, $0.color, nil) }).sorted { $0.start < $1.start }
        let cutoff = now.startOfDay.adding(days: 1), due = openTasks.filter { ($0.due ?? .distantFuture) < cutoff }
        if rows.isEmpty && due.isEmpty { empty("Nothing else today") }
        ForEach(rows, id: \.id) { r in
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(r.color).frame(width: 3, height: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text(r.title).font(.app(.callout)).lineLimit(1)
                    Text("\(r.start.clock) to \(r.end.clock)").font(.app(.caption2)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if let b = r.block { icon("play.fill", "Focus on \(b.title)") { focus.begin(title: b.title, goal: b.goalID, task: b.taskID) } }
            }
        }
        ForEach(due) { taskRow($0) }
    }

    @ViewBuilder private var tasks: some View {
        if openTasks.isEmpty { empty("No open tasks") }
        ForEach(openTasks.prefix(20)) { taskRow($0) }
    }
    private func taskRow(_ t: TaskItem) -> some View {
        let blocked = store.data.blocks.contains { $0.taskID == t.id && $0.end > Date() }
        return HStack(spacing: 6) {
            icon("circle", "Complete \(t.title)") { store.toggleDone(t) }
            if let g = store.goal(t.goalID) { Circle().fill(goalColor(g.color)).frame(width: 7, height: 7) }
            Text(t.title).font(.app(.callout)).lineLimit(1)
            Spacer(minLength: 4)
            icon(blocked ? "calendar.badge.checkmark" : "calendar.badge.plus", blocked ? "Already time blocked" : "Time block the next free hour") {
                store.block(task: t, at: store.nextFreeSlot())
            }.disabled(blocked)
            icon("play.fill", "Focus on \(t.title)") { focus.begin(title: t.title, goal: t.goalID, task: t.id) }
        }
    }

    @ViewBuilder private var goals: some View {
        if store.goals.isEmpty { empty("No goals yet") }
        ForEach(store.goals) { g in
            let done = store.focused(goal: g.id, since: Date().startOfWeek) / 3600
            Button { open(.goals) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(g.title).font(.app(.callout)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(String(format: "%.1f of %gh", done, g.weeklyHours)).font(.app(.caption2)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    GeometryReader { p in
                        ZStack(alignment: .leading) {
                            Capsule().fill(goalColor(g.color).wash)
                            Capsule().fill(goalColor(g.color)).frame(width: p.size.width * min(1, g.weeklyHours > 0 ? done / g.weeklyHours : 0))
                        }
                    }.frame(height: 5)
                }.contentShape(.rect)
            }.buttonStyle(.plain)
        }
    }

    private func header(_ t: String) -> some View { Text(t.uppercased()).font(.app(size: 10, weight: .semibold)).foregroundStyle(.secondary).kerning(0.6) }
    private func empty(_ t: String) -> some View { Text(t).font(.app(.callout)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60) }
    private func icon(_ name: String, _ label: String, on: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: name).font(.system(size: 11, weight: .medium)).foregroundStyle(on ? Color.onBrand : .secondary)
                .frame(width: 24, height: 24).background(on ? Color.brand : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
        }
        .buttonStyle(.plain).hint(label, important: true).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}
#endif

// MARK: - Screenshots and self-test

@MainActor enum Snapshot {
    static func demo() {
        let s = Store.shared, now = Date(), week = now.startOfWeek
        s.data.prefs.profile = Profile(name: "Alex Rivera", email: "alex@example.com")
        s.data.compass = "Do work I'm proud of, stay healthy, and be present with the people I love."
        s.data.seasonName = "Autumn season"; s.data.seasonStart = now.adding(days: -51)
        let g = [Goal(title: "Ship the book draft", why: "It's the thing I'll regret not finishing", metric: "60,000 words by January", color: 0, weeklyHours: 10, notes: "Finish chapter 7 outline", status: .onTrack, coachNote: "You're ahead of pace. Keep mornings protected."),
                 Goal(title: "Run a half marathon", why: "Energy for everything else", metric: "Finish in under 2 hours", color: 2, weeklyHours: 4, status: .adjust, coachNote: "Only one run is planned. Add a long run on Saturday."),
                 Goal(title: "Launch the newsletter", why: "Build an audience I own", metric: "1,000 subscribers", color: 1, weeklyHours: 3, status: .offTrack, coachNote: "Nothing is scheduled. Pick a first issue date, or drop this for the season.")]
        s.data.goals = g + [Goal(title: "Home admin", color: 4, weeklyHours: 1, level: .support)]
        s.data.goals[2].level = .secondary
        s.data.plannedDay = now.dayKey
        s.data.oneThing = OneThing(day: now.dayKey, title: "Outline chapter 7")
        s.data.weekReviews = [WeekReview(id: now.adding(days: -2).dayKey, wins: ["Finished chapter 6", "Two good runs"], improve: ["Plan the newsletter earlier"], top: ["Outline chapter 7", "Lab report", "Issue one"])]
        s.data.reflections = [Reflection(id: now.adding(days: -1).dayKey, ratings: [GoalRating(goal: g[0].id, rating: "Solid progress")])]
        s.data.tasks = [TaskItem(todoistID: "1", title: "Outline chapter 7", project: "Book", goalID: g[0].id, due: now, priority: 4),
                        TaskItem(title: "Book physio appointment", goalID: g[1].id, due: now.adding(days: 1)),
                        TaskItem(todoistID: "2", title: "Draft first newsletter issue", project: "Newsletter", goalID: g[2].id, priority: 3),
                        TaskItem(title: "Renew passport", due: now.adding(days: 6))]
        let bio = Area(name: "Bio 101", goal: g[0].id), web = Area(name: "Portfolio site", isClass: false, goal: g[2].id)
        s.data.areas = [bio, Area(name: "Econ 210", goal: g[1].id), web]; s.data.prefs.system = .classes; Nav.shared.taskView = .all(true)
        s.data.tasks += [TaskItem(title: "Write lab report", due: now.adding(days: 2), priority: 3, areaID: bio.id, sub: "Lab 4", resources: ["https://drive.google.com/drive/folders/demo"]),
                         TaskItem(title: "Read chapter 5", due: now, areaID: bio.id),
                         TaskItem(title: "Design home page", due: now.adding(days: 9), areaID: web.id)]
        for (i, t) in ["Draft chapter 6", "Lab 3 write-up", "Pick newsletter name", "Problem set 4", "Tempo run", "Sketch site layout", "Edit chapter 5"].enumerated() {
            s.data.tasks.append(TaskItem(title: t, goalID: g[i % 3].id, done: true, areaID: s.data.areas?[i % 3].id, doneAt: now.adding(days: -(i % 6))))
        }
        s.data.views = [TaskView(name: "Due soon", icon: "calendar", group: .due), TaskView(name: "By class", icon: "graduationcap", group: .area, sort: .priority)]
        func at(_ d: Int, _ h: Int, _ m: Int) -> (Date, Date) { let a = week.adding(days: d).addingTimeInterval(Double(h) * 3600); return (a, a.addingTimeInterval(Double(m) * 60)) }
        for (d, h, m, t, i) in [(1, 9, 120, "Write: chapter 6", 0), (2, 9, 120, "Write: chapter 7", 0), (3, 7, 45, "Easy run", 1), (3, 9, 150, "Write: revisions", 0), (4, 9, 120, "Write: chapter 8", 0), (5, 8, 90, "Long run", 1),
                                     (0, 14, 90, "Research: chapter 8", 0), (1, 15, 60, "Newsletter ideas", 2), (2, 17, 45, "Intervals", 1), (4, 14, 60, "Newsletter: outline", 2), (6, 10, 120, "Write: catch-up", 0)] {
            let (a, b) = at(d, h, m)
            if Calendar.current.isDate(a, inSameDayAs: now) { continue }   // today has its own blocks below
            s.data.blocks.append(Block(title: t, start: a, end: b, goalID: g[i].id))
        }
        // Today's blocks sit around the current hour, so the Day view is full whenever screenshots are taken.
        let hour = Calendar.current.date(bySetting: .minute, value: 0, of: now) ?? now
        for (h, m, t, i) in [(-2.0, 60, "Write: chapter 6 edits", 0), (-0.75, 45, "Easy run", 1), (1.0, 90, "Outline chapter 7", 0), (3.0, 60, "Newsletter: first draft", 2), (4.5, 30, "Pay bills", 3), (6.0, 60, "Stretch and foam roll", 1)] {
            let a = hour.addingTimeInterval(h * 3600); s.data.blocks.append(Block(title: t, start: a, end: a.addingTimeInterval(Double(m) * 60), goalID: s.data.goals[i].id))
        }
        for d in 0..<35 where d % 7 != 3 {
            s.data.sessions.append(Session(title: "Writing", goalID: g[d % 4 == 0 ? 0 : 1].id, start: now.adding(days: -d), seconds: Double(40 + d * 2) * 60, pausedSeconds: 120, distractions: d % 3,
                activity: [AppTime(id: "com.apple.iWork.Pages", name: "Pages", seconds: 1900), AppTime(id: "com.apple.Safari|youtube", name: "Safari · youtube", seconds: 260, site: "youtube"), AppTime(id: "idle", name: "Away", seconds: 240)]))
        }
        Focus.shared.finished = s.data.sessions.first
        for (m, t, i) in [(-150.0, "Answered email", nil), (-135, "Read chapter notes", 0), (-120, "Scrolled the news", nil)] as [(Double, String, Int?)] {
            s.data.checkIns = (s.data.checkIns ?? []) + [CheckIn(title: t, goalID: i.map { g[$0].id }, start: hour.addingTimeInterval(m * 60), seconds: 900)]
        }
        s.data.chat = [ChatMsg(role: "user", text: "What should I change this week?"),
                       ChatMsg(role: "assistant", text: "Your newsletter has no time on the calendar, and you've missed it three weeks running. Either give it Thursday 2 to 4pm, or drop it until next season. Which would you like?"),
                       ChatMsg(role: "user", text: "Give it Thursday. And the book?"),
                       ChatMsg(role: "assistant", text: "Done: Newsletter, Thursday 2 to 4pm. The book is your strongest goal: 9 of 10 hours this week, and your best focus is before 11am. Keep those mornings free of meetings and you'll hit 60,000 words by mid-January.", applied: true),
                       ChatMsg(role: "user", text: "What about running?"),
                       ChatMsg(role: "assistant", text: "One run is planned against a 4-hour target. I'd add a 90-minute long run on Saturday morning and an easy 45 on Wednesday. Want me to block them?"),
                       ChatMsg(role: "user", text: "Show my week in charts"),
                       ChatMsg(role: "assistant", text: """
                       ## Writing is on track, running isn't
                       <visual>{"type":"bars","title":"Focused against planned","unit":"h","items":[{"label":"Ship the book draft","value":9,"target":10},{"label":"Run a half marathon","value":0.8,"target":4},{"label":"Launch the newsletter","value":1,"target":3}]}</visual>
                       <visual>{"type":"line","title":"Focus by week","unit":"h","items":[{"label":"Week 1","value":6},{"label":"Week 2","value":8.5},{"label":"Week 3","value":7},{"label":"Week 4","value":10.8}]}</visual>
                       - **Move first:** put the long run on Saturday, before anything else can take the slot.
                       """)]
        s.data.brief = MorningBrief(id: now.dayKey, text: """
        Good morning, Alex. **Chapter 7 is the one thing today**, and you have a clear run at it.
        <visual>{"type":"timeline","title":"Today","items":[{"start":"09:00","end":"10:30","label":"Outline chapter 7","note":"Your best hours"},{"start":"13:00","end":"14:00","label":"Newsletter: first draft"}]}</visual>
        The newsletter has slipped three weeks. Send a rough draft today, even a short one.
        """)
        s.data.journal = [JournalEntry(id: now.dayKey, prompt: Prompts.today(now), text: "Good morning of writing. The chapter finally has a shape.")]
        s.data.captures = [Capture(title: "Morning walk brain dump", text: "I keep coming back to the idea that the book needs a stronger opening…")]
        s.data.prefs.soundLevels = ["Rain": 0.5, "Brown noise": 0.3]
    }
}
#if os(macOS)
extension Snapshot {
    static func run(dir: String, dark: Bool) {
        demo()
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        Task {
            Store.shared.data.prefs.onboarded = true // demo data: show the app, not onboarding
            try? await Task.sleep(for: .milliseconds(300))
            for p in Page.allCases {
                let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
                Nav.shared.page = p
                w.contentView = NSHostingView(rootView: RootView()); w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
                w.isReleasedWhenClosed = false
                w.orderFrontRegardless()
                try? await Task.sleep(for: .milliseconds(900))
                // A real window capture includes the sidebar and toolbar materials; cacheDisplay can't draw those.
                let out = "\(dir)/\(p.rawValue)-\(dark ? "dark" : "light").png"
                let shot = Process(); shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                shot.arguments = ["-x", "-o", "-l\(w.windowNumber)", out]
                try? shot.run(); shot.waitUntilExit()
                if !FileManager.default.fileExists(atPath: out), let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                }
                w.close()
            }
            let p = Store.shared.data.prefs.profile, ob = Store.shared.data.prefs.onboarded; Store.shared.data.prefs.profile = nil
            let ww = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1440, height: 900), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            ww.isReleasedWhenClosed = false; ww.titlebarAppearsTransparent = true; ww.contentView = NSHostingView(rootView: RootView()); ww.orderFrontRegardless()
            try? await Task.sleep(for: .milliseconds(700))
            let ws = Process(); ws.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            ws.arguments = ["-x", "-o", "-l\(ww.windowNumber)", "\(dir)/Welcome-\(dark ? "dark" : "light").png"]; try? ws.run(); ws.waitUntilExit(); ww.close()
            Store.shared.data.prefs.profile = p; Store.shared.data.prefs.onboarded = ob
            for tab in MenuBarView.Tab.allCases {
                let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 460), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false; w.contentView = NSHostingView(rootView: MenuBarView(tab: tab).bearingStyle().background(Color.surface))
                w.orderFrontRegardless()
                try? await Task.sleep(for: .milliseconds(500))
                let shot = Process(); shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                shot.arguments = ["-x", "-o", "-l\(w.windowNumber)", "\(dir)/Menu\(tab.rawValue)-\(dark ? "dark" : "light").png"]
                try? shot.run(); shot.waitUntilExit(); w.close()
            }
            Store.shared.data.lifeChecks = [LifeCheck(id: Date().adding(days: -40).dayKey, scores: ["Work": 6, "Money": 5, "Learning": 6, "Body": 4, "Mind": 5, "Rest": 4, "Partner": 7, "Family": 6, "Friends": 5, "Joy": 6]), LifeCheck(id: Date().adding(days: -1).dayKey, scores: ["Work": 8, "Money": 6, "Learning": 8, "Body": 7, "Mind": 7, "Rest": 5, "Partner": 8, "Family": 7, "Friends": 4, "Joy": 8])]
            for (name, v) in [("Review", AnyView(WeekReviewView())), ("Life", AnyView(LifeCheckView())), ("CheckIn", AnyView(CheckInForm(item: CheckIn(start: Date().addingTimeInterval(-900), seconds: 900)))),
                              ("CheckInSettings", AnyView(Form { CheckInSettings() }.formStyle(.grouped).frame(width: 560, height: 260)))] {
                let w = NSWindow(contentViewController: NSHostingController(rootView: v.bearingStyle().background(Color.surface)))
                w.isReleasedWhenClosed = false; w.orderFrontRegardless()
                try? await Task.sleep(for: .milliseconds(500))
                let shot = Process(); shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                shot.arguments = ["-x", "-o", "-l\(w.windowNumber)", "\(dir)/\(name)-\(dark ? "dark" : "light").png"]
                try? shot.run(); shot.waitUntilExit(); w.close()
            }
            exit(0)
        }
    }
}
#endif

@MainActor func selfTest() {
    func check(_ ok: Bool, _ name: String) { print(ok ? "ok   " : "FAIL ", name); if !ok { failed += 1 } }
    var failed = 0
    #if os(macOS)
    check(Updater.newer("2.10.0", than: "2.9.1") && Updater.newer("2.5.0", than: "2.4.0") && !Updater.newer("2.5.0", than: "2.5.0") && !Updater.newer("2.4.9", than: "2.5.0"), "update version compare")
    #endif
    // AI actions split out of a reply; reflection misses
    let (aiShown, acts) = Coach.split("Done.\n<actions>{\"tasks\":[{\"title\":\"Call Sam\"}],\"changes\":[{\"action\":\"add\",\"title\":\"Write\",\"day\":\"2026-01-05\",\"start\":\"09:00\"}]}</actions>")
    check(aiShown == "Done." && acts?.tasks?.first?.title == "Call Sam" && acts?.changes?.count == 1 && Coach.split("Hi").1 == nil, "AI actions parse")
    check(Coach.split("Sure.\n<remember>Has class at 9am</remember>").0 == "Sure.", "memory tags hidden")
    // The shared coach code runs here: patterns from this data, and a reply with a visual in it
    let rp: [ReplyPart] = Script.now("coachParts", "Hi.\n<visual>{\"type\":\"bars\",\"title\":\"Focus\",\"unit\":\"h\",\"items\":[{\"label\":\"Thesis\",\"value\":3.5,\"target\":8}]}</visual>\n- One") ?? []
    check(!Coach.history.isEmpty && Coach.persona.contains("Know the person") && rp.map(\.k) == ["p", "v", "li"] && rp[1].v?.items.first?.number == 3.5, "shared coach code")
    check(Coach.split("See.\n<visual>{\"type\":\"stats\",\"items\":[]}</visual>").1 == nil, "a visual is not an action")
    var nb = Block(title: "Gym"); nb.done = false
    check(ReflectView.missed([nb, Block(title: "Read")]) == ["Gym"], "reflection collects not-done blocks")
    // Todoist merge
    var d = AppData()
    var local = TaskItem(todoistID: "temp1", title: "Made here")
    let pendingID = "7"
    d.tasks = [local, TaskItem(todoistID: "9", title: "Old title"), TaskItem(todoistID: pendingID, title: "Edited here"), TaskItem(todoistID: "gone", title: "Delete me")]
    let block = Block(title: "Old title", taskID: d.tasks[1].id); d.blocks = [block]
    d.outbox = [TodoistCommand(uuid: "a", type: "item_add", tempID: "temp1", args: [:]), TodoistCommand(uuid: "b", type: "item_update", args: ["id": .string(pendingID)]), TodoistCommand(uuid: "c", type: "item_close", args: ["id": .string("bad")])]
    let json = #"""
    {"sync_token":"T2","temp_id_mapping":{"temp1":"100"},"sync_status":{"a":"ok","c":{"error":"nope","http_code":400}},
     "projects":[{"id":"p","name":"Work"}],
     "items":[{"id":"9","content":"New title","project_id":"p","priority":4,"checked":false,"due":{"date":"2026-12-01"}},
              {"id":"7","content":"Server title"},{"id":"gone","content":"x","is_deleted":true},{"id":"55","content":"Made in Todoist","checked":true}]}
    """#
    let r = try! JSONDecoder().decode(TDResponse.self, from: Data(json.utf8))
    let fail = applyTodoist(r, to: &d)
    local = d.tasks.first { $0.id == local.id }!
    check(local.todoistID == "100", "temp id becomes the real id")
    check(d.outbox.map(\.uuid) == ["b"], "acknowledged and rejected commands leave the queue; unanswered stay")
    check(fail == "nope", "rejected change is reported")
    check(d.tasks.first { $0.todoistID == "9" }?.title == "New title" && d.tasks.first { $0.todoistID == "9" }?.project == "Work", "remote edit applies")
    check(d.tasks.first { $0.todoistID == "9" }?.due?.dayKey == "2026-12-01", "due date parses")
    check(d.blocks[0].title == "New title", "title follows onto time block")
    check(d.tasks.first { $0.todoistID == pendingID }?.title == "Edited here", "pending local edit isn't overwritten")
    check(!d.tasks.contains { $0.todoistID == "gone" }, "remote delete applies")
    check(d.tasks.first { $0.todoistID == "55" }?.done == true, "remote task arrives")
    check(d.syncToken == "T2", "sync token advances")
    let cmd = Todoist.commandsJSON([TodoistCommand(uuid: "u", type: "item_add", tempID: "t", args: ["content": .string("Hi")])])
    check(cmd.contains("\"temp_id\":\"t\"") && cmd.contains("\"content\":\"Hi\""), "commands encode")
    check(Todoist.enc("a b&c") == "a%20b%26c", "form encoding")
    // Stored data survives a round trip
    var a = AppData(); a.goals = [Goal(title: "G")]; a.outbox = [TodoistCommand(type: "item_add", args: ["due": .object(["date": "x"]), "n": .null, "p": .int(4)])]
    let back = try? Store.decoder.decode(AppData.self, from: Store.encoder.encode(a))
    check(back?.goals.first?.title == "G" && back?.outbox == a.outbox, "data round trip")
    // Timer
    let f = Focus.shared
    Store.shared.data.prefs.workMinutes = 25; Store.shared.data.prefs.breakMinutes = 5; Store.shared.data.prefs.longBreakMinutes = 15; Store.shared.data.prefs.cycles = 2
    f.begin(title: "T", mode: .pomodoro)
    check(f.display == "25:00", "pomodoro starts full")
    f.tick(1500); check(f.phase == .rest && f.phaseLeft == 300, "work leads to break")
    f.tick(300); check(f.phase == .work && f.cycle == 2, "break leads to round 2")
    f.tick(1500); check(f.phase == .rest && f.phaseLeft == 900, "last round gets the long break")
    f.tick(900); check(f.phase == .idle && f.finished?.seconds == 3000, "cycle ends and saves 50 minutes")
    f.begin(title: "C", mode: .stopwatch); f.tick(120); f.togglePause(); f.tick(40); f.togglePause(); f.noteDistraction(); f.tick(40)
    check(f.worked == 160 && f.pausedFor == 40, "paused time isn't focus time")
    check(f.quality == 75, "quality: 80% focus minus 5 for one distraction")
    let t0 = Date(timeIntervalSince1970: 0), hr = { t0.addingTimeInterval($0 * 3600) }
    let ln = DayColumn.lanes([("a", hr(0), hr(2)), ("b", hr(1), hr(3)), ("c", hr(2), hr(4)), ("d", hr(5), hr(6))])
    check(ln["a"]! == (0, 2) && ln["b"]! == (1, 2) && ln["c"]! == (0, 2) && ln["d"]! == (0, 1), "overlapping events split into lanes")
    check(Idea.of(hr(0)) == Idea.of(hr(5)) && Idea.of(hr(0)) != Idea.of(hr(24)), "daily idea is stable per day and rotates")
    check(MeetingLink.reply("event: message\ndata: {\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"ok\":1}}\n")["ok"] as? Int == 1
          && MeetingLink.reply("{\"id\":1,\"result\":{\"ok\":2}}")["ok"] as? Int == 2, "MCP replies parse from JSON and SSE")
    f.finish()
    f.begin(mode: .countdown); f.tick(30); f.finish()
    check(Store.shared.data.sessions.count == 2, "sessions under a minute aren't kept")
    // Check-ins
    let sl = CheckIns.slots(after: hr(0).startOfDay.addingTimeInterval(18 * 3600 + 60), every: 30, from: 9, to: 19, limit: 4)
    check(sl.map { Calendar.current.component(.hour, from: $0) * 60 + Calendar.current.component(.minute, from: $0) } == [1110, 1140, 570, 600], "pings align to the clock and stop overnight")
    let cg = UUID(), cs = Date().adding(days: -400)
    Store.shared.log(CheckIn(title: "Email", start: cs, seconds: 900)); Store.shared.log(CheckIn(title: " Email ", start: cs.addingTimeInterval(900), seconds: 900))
    check(Store.shared.data.checkIns?.count == 1 && Store.shared.data.checkIns?[0].seconds == 1800, "the same answer twice joins into one")
    Store.shared.log(CheckIn(title: "Read", goalID: cg, start: cs.addingTimeInterval(1500), seconds: 900))
    check(Store.shared.data.checkIns?.last?.seconds == 600 && Store.shared.focused(goal: cg, since: cs) == 600, "a check-in skips time already logged and counts to its goal")
    Store.shared.log(CheckIn(title: "  ", start: cs, seconds: 900))
    check(Store.shared.data.checkIns?.count == 2 && Store.shared.data.sessions.count == 2, "blank answers are dropped and focus sessions are untouched")
    Store.shared.data.checkIns = nil
    // Plan strength
    check(Store.planStrength(hasWhy: true, hasMetric: true, hasNext: true, planned: 5, target: 5) == 100, "full plan scores 100")
    check(Store.planStrength(hasWhy: false, hasMetric: false, hasNext: false, planned: 0, target: 5) == 0, "empty plan scores 0")
    check(Store.planStrength(hasWhy: true, hasMetric: false, hasNext: true, planned: 2.5, target: 5) == 60, "half the hours scores half the time points")
    // Streaming formats and JSON pulled from chatty models
    check(parseStreamToken(#"{"choices":[{"delta":{"content":"hi"}}]}"#) == "hi", "OpenAI-format chunk")
    check(parseStreamToken(#"{"type":"content_block_delta","delta":{"type":"text_delta","text":"yo"}}"#) == "yo", "Anthropic chunk")
    check(parseStreamToken(#"{"type":"message_start"}"#) == nil, "other events ignored")
    let plan = extractJSON(PlanDraft.self, from: "Sure!\n```json\n{\"changes\":[{\"action\":\"add\",\"title\":\"X\",\"day\":\"2026-12-01\",\"start\":\"09:00\",\"minutes\":30}]}\n```")
    check(plan?.changes.first?.minutes == 30 && plan?.changes.first?.keep == true, "plan parses out of prose")
    // Soundscapes stay in range and aren't silent
    let syn = NoiseSynth(rate: 48000), l = UnsafeMutablePointer<Float>.allocate(capacity: 48000), rr = UnsafeMutablePointer<Float>.allocate(capacity: 48000)
    for i in 0..<NoiseSynth.names.count {
        for k in 0..<6 { syn.target[k] = k == i ? 1 : 0 }
        syn.render(l, rr, 48000); syn.render(l, rr, 48000)
        var peak: Float = 0, sum: Float = 0
        for j in 0..<48000 { peak = max(peak, abs(l[j])); sum += l[j] * l[j] }
        let rms = (sum / 48000).squareRoot()
        print("     \(NoiseSynth.names[i]) rms \(rms) peak \(peak)")
        check(rms > 0.01 && peak <= 1, "\(NoiseSynth.names[i]) sounds and doesn't clip")
    }
    check(!Prompts.all.isEmpty && Prompts.today(Date()) == Prompts.today(Date()), "prompt is stable for the day")
    let tracks = Music.shared.tracks
    let playable = tracks.filter { t in
        guard let u = Bundle.main.url(forResource: t.file, withExtension: "m4a", subdirectory: "Music"), let f = try? AVAudioFile(forReading: u) else { print("     unplayable:", t.file); return false }
        return Double(f.length) / f.fileFormat.sampleRate > 60
    }
    check(tracks.count == 25 && playable.count == tracks.count, "all \(tracks.count) bundled tracks open and run over a minute")
    // Google Calendar, against stubbed responses
    check(GoogleCalendar.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "PKCE challenge matches RFC 7636")
    check(GoogleCalendar.split("g:a:b@x:e1")?.cal == "a:b@x" && GoogleCalendar.split("g:a:b@x:e1")?.id == "e1" && GoogleCalendar.split("x") == nil, "event key splits")
    let parsed = GoogleCalendar.parseEvents(Data(GStub.events.utf8), cal: "me@x")
    check(parsed.map(\.id) == ["e1", "e2"] && parsed[1].allDay && parsed[1].start.dayKey == "2030-01-02", "Google events parse, cancelled ones drop")
    func spin(_ cond: () -> Bool) { let t = Date() + 5; while !cond() && Date() < t { RunLoop.main.run(until: Date() + 0.01) } }
    URLProtocol.registerClass(GStub.self)
    let g = GoogleCalendar.shared; g.connected = true; g.access = "t"; g.expiry = .distantFuture
    let st = Store.shared
    let soon = Date().adding(days: 1)
    let moved = Block(title: "Old", start: soon, end: soon + 60, eventID: "g:me@x:e3")
    let gone = Block(title: "Gone", start: soon, end: soon + 60, eventID: "g:me@x:missing")
    let other = Block(title: "Other", start: soon, end: soon + 60, eventID: "g:unfetched:z")
    st.data.blocks = [moved, gone, other]
    var synced = false; Task { await g.sync(); synced = true }; spin { synced }
    check(g.calendars.count == 2 && g.calendars[0].writable && g.calendars[0].primary && !g.calendars[1].writable, "Google calendars parse")
    check(st.data.blocks.first { $0.id == moved.id }?.title == "Moved in Google", "Google edits flow into blocks")
    check(!st.data.blocks.contains { $0.id == gone.id }, "event deleted in Google removes its block")
    check(st.data.blocks.contains { $0.id == other.id }, "blocks on calendars not fetched are kept")
    let shown = CalendarService.shared.events(from: GStub.day, to: GStub.day + 86400 * 3).filter { $0.id.hasPrefix("g:") }.map(\.id)
    check(shown == ["g:me@x:e1", "g:me@x:e2"], "Google events show, linked ones don't")
    st.data.prefs.calendarID = "google:me@x"
    let made = st.addBlock(Block(title: "Plan", start: soon, end: soon + 60))
    spin { st.data.blocks.first { $0.id == made.id }?.eventID != nil }
    let saved = st.data.blocks.first { $0.id == made.id }
    check(saved?.eventID == "g:me@x:new", "a new block creates a Google event")
    var edited = saved!; edited.title = "Plan 2"; st.updateBlock(edited)
    spin { GStub.log.contains("PATCH /calendar/v3/calendars/me%40x/events/new") }
    check(GStub.log.contains("PATCH /calendar/v3/calendars/me%40x/events/new"), "an edited block patches its event")
    st.deleteBlock(edited)
    spin { GStub.log.contains("DELETE /calendar/v3/calendars/me%40x/events/new") }
    check(GStub.log.contains("DELETE /calendar/v3/calendars/me%40x/events/new"), "a deleted block deletes its event")
    g.connected = false; st.data.prefs.calendarID = nil
    if let srv = try? Loopback() {
        final class Box: @unchecked Sendable { var got: [String: String]? }
        let box = Box(); var fin = false
        Task {
            box.got = await srv.wait { p in Task { _ = try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(p)/?code=abc&state=s")!) } }
            fin = true
        }
        spin { fin }
        check(box.got?["code"] == "abc" && box.got?["state"] == "s", "sign-in redirect is received")
    } else { check(false, "loopback listener opens") }
    let qs = Store.shared, qt = qs.data.tasks.count, qc = qs.data.captures.count
    qs.quickAdd("  buy milk ", as: .task); qs.quickAdd("idea", as: .note); qs.quickAdd("   ", as: .note)
    qs.data.journal.removeAll { $0.id == Date().dayKey }
    qs.quickAdd("one", as: .journal); qs.quickAdd("two", as: .journal)
    check(qs.data.tasks.count == qt + 1 && qs.data.captures.count == qc + 1, "quick add makes one task and one note, ignores blanks")
    check(qs.data.journal.first { $0.id == Date().dayKey }?.text == "one\ntwo", "quick add appends to today's journal")
    let old = try? JSONDecoder().decode(Goal.self, from: Data(#"{"id":"\#(UUID())","title":"Old","why":"","metric":"","color":0,"weeklyHours":5,"notes":"","status":"\#(GoalStatus.none.rawValue)","coachNote":"","archived":false}"#.utf8))
    check(old?.tier == .core, "goals saved before tiers load as core")
    let keep = qs.data.goals
    qs.data.goals = [Goal(title: "S", level: .support), Goal(title: "B", level: .secondary), Goal(title: "A"), Goal(title: "X", archived: true)]
    check(qs.goals.map(\.title) == ["A", "B", "S"], "goals rank core, secondary, support and hide archived")
    qs.data.goals = keep
    let ob = try? JSONDecoder().decode(Block.self, from: JSONEncoder().encode(Block(title: "b")))
    check(ob?.energy == nil && Energy(rawValue: "draining") == .draining, "blocks without energy tags still load")
    let act = [AppTime(id: "a", name: "Code", seconds: 60), AppTime(id: "b", name: "Chat", seconds: 20), AppTime(id: "x|youtube", name: "Safari", seconds: 10, site: "youtube"), AppTime(id: "idle", name: "Away", seconds: 10)]
    let fb = Tracker.breakdown(act, intention: "Write code", distracting: ["b"])
    check(fb.score == 60 && fb.distraction == 30 && fb.idle == 10, "focus quality counts on-task, distraction and idle time")
    check(Tracker.breakdown(act, intention: "Watch the YouTube lecture", distracting: ["b"]).onTask == 70, "a site named in the intention stays on task")
    check(Tracker.site(in: "Funny cats - YouTube") == "youtube" && Tracker.site(in: "Pull request") == nil, "distracting sites are found in window titles")
    check(Account.call(spent: 10, planned: 20, pace: 10, weekly: 2, lowDays: 0).ok, "on pace is ok")
    check(Account.call(spent: 1, planned: 2, pace: 20, weekly: 2, lowDays: 0).verdict == String(localized: "You aren't putting it on the calendar. \("2h") planned against the \("20h") it needs."), "unplanned goal is called out")
    check(Account.call(spent: 2, planned: 20, pace: 20, weekly: 2, lowDays: 0).verdict == String(localized: "You plan it, then skip it. Only \("2h") of \("20h") planned happened."), "skipped plans are called out")
    check(Account.imbalance([("Book", .core, 2), ("Admin", .support, 9)])?.hasPrefix("Admin") == true && Account.imbalance([("Book", .core, 9), ("Admin", .support, 2)]) == nil, "support beating core is flagged")
    check(Coach.fallbackQuestions([Goal(title: "Run")]).allSatisfy { (2...4).contains($0.options.count) }, "fallback season questions have 2 to 4 options")
    do { // The coach looks things up without writing, sees the journal only if allowed, and its changes land and report back
        let s = Store.shared, keep = s.data; defer { s.data = keep }
        s.data.prefs.coachReadsJournal = false; s.data.journal.append(JournalEntry(id: "2020-01-01", text: "secret quokka")); s.data.captures.append(Capture(title: "Quokka", text: "stripes")); s.addTask("Quokka essay")
        let t = s.data.tasks.first { $0.title == "Quokka essay" }!, k = String(t.id.uuidString.prefix(8)), n = s.data.tasks.count
        let got = Agents.shared.look("<look>[{\"name\":\"search\",\"args\":{\"query\":\"quokka\"}},{\"name\":\"delete_task\",\"args\":{\"id\":\"\(k)\"}}]</look>") ?? ""
        check(got.contains("stripes") && got.contains("Quokka essay") && !got.contains("secret") && s.data.tasks.count == n && Agents.shared.look("Hi") == nil, "coach lookups")
        let m = ChatMsg(role: "assistant", text: "Ok <actions>{\"tasks\":[{\"title\":\"Quokka read\",\"due\":\"2027-01-05\"}],\"tools\":[{\"name\":\"update_task\",\"args\":{\"id\":\"\(k)\",\"priority\":4}},{\"name\":\"complete_task\",\"args\":{\"id\":\"FFFFFFFF\"}}]}</actions>")
        s.data.chat.append(m); let x = Coach.split(m.text).1!
        check(x.lines.contains { $0.contains("Update Task: Quokka essay") }, "coach changes name the task")
        Coach.perform(x, in: m.id)
        check(s.data.tasks.first { $0.id == t.id }?.priority == 4 && s.data.tasks.first { $0.title == "Quokka read" }?.due?.dayKey == "2027-01-05" && s.data.chat.last?.failed?.contains("complete task") == true && Coach.history.contains("but failed: complete task"), "coach changes apply and report back")
    }
    check(Coach.presets.allSatisfy { $0.options.count == 4 }, "coach preset questions have 4 options")
    let n0 = Store.shared.data.about?.count ?? 0; Coach.remember("Q", "A"); check(Store.shared.data.about?.count == n0 + 1, "coach remembers answers"); Store.shared.data.about?.removeLast()
    var ad = AppData(); let cl = Area(name: "Bio 101"); ad.areas = [cl, Area(name: "Website", isClass: false)]
    var lt = TaskItem(title: "Lab", areaID: cl.id, sub: "Lab report"); check(ad.labels(for: lt) == ["Bio 101", "Lab report"], "class task labels carry class and sub-project")
    lt.areaID = nil; ad.applyLabels(["Lab report", "Bio 101"], to: &lt); check(lt.areaID == cl.id && lt.sub == "Lab report", "labels map back to class and sub-project")
    ad.applyLabels(["Website", "x"], to: &lt); check(lt.areaID == ad.areas?[1].id && lt.sub == nil, "standalone projects have no sub-project")
    let gl = Goal(title: "Grades"); ad.areas![0].goal = gl.id
    var t1 = TaskItem(title: "a", areaID: cl.id); ad.link(&t1); var t2 = TaskItem(title: "b", goalID: gl.id); ad.link(&t2)
    check(t1.goalID == gl.id && t2.areaID == cl.id, "a class linked to a goal fills both sides of its tasks")
    #if os(macOS)
    check(Agents.tools.count == 29 && Set(Agents.tools.map(\.scope)) == Set(Agents.scopes.map(\.key)), "every agent tool has a permission scope")
    let code = Agents.shared.issue(GoogleCalendar.challenge("v")), reused = Agents.shared.issue(GoogleCalendar.challenge("v"))
    check(Agents.shared.redeem(code, verifier: "x") == nil && Agents.shared.redeem(code, verifier: "v") == nil, "a sign-in code gets one try")
    check(Agents.shared.redeem(reused, verifier: "v") != nil, "two sign-ins at once both work")
    let c2 = Agents.shared.issue(GoogleCalendar.challenge("v")); check(Agents.shared.redeem(c2, verifier: "x") == nil, "a sign-in code needs its verifier")
    let c3 = Agents.shared.issue(GoogleCalendar.challenge("v")); check(Agents.shared.redeem(c3, verifier: "v") != nil && Agents.shared.redeem(c3, verifier: "v") == nil, "a sign-in code works once")
    check(Agents.mayRedirect(URL(string: "raycast://oauth?package_name=Extension")) && !Agents.mayRedirect(URL(string: "https://evil.example/oauth")), "sign-in codes only go to Raycast")
    let ag = Agents.shared, focusing = Focus.shared.active
    let typed = ag.coachRun("add_task", ["title": "Zebra essay tomorrow", "typed": true])
    check(typed.contains("\"title\":\"Zebra essay\"") && typed.contains(Date().adding(days: 1).dayKey), "agents can add a typed task")
    let timed = ag.coachRun("add_task", ["title": "Zebra call", "typed": true, "due": "2027-01-05", "time": "17:00"])
    check(timed.contains("2027-01-05") && timed.contains("17:00"), "agents can add a task with a time")
    let rs = Store.shared, before = rs.data
    rs.setOneThing("Zebra one"); rs.setOneThing("Zebra one")
    check(rs.oneThing?.title == "Zebra one" && rs.data.tasks.filter { $0.title == "Zebra one" }.count == 1, "one thing adds its task once")
    rs.finishOneThing(); check(rs.task(rs.oneThing?.taskID)?.done == true, "finishing the one thing checks its task off")
    let nb0 = rs.data.blocks.count; rs.saveReview(wins: ["A", " "], improve: [], top: ["Zebra top"], schedule: true); rs.saveReview(wins: ["A"], improve: [], top: ["Zebra top"], schedule: true)
    check(rs.lastReview?.wins == ["A"] && rs.data.blocks.count == nb0 + 1 && !rs.reviewDue, "a review saves once and holds time")
    rs.saveLifeCheck(["Work": 3, "Joy": 12, "Nope": 1]); check(rs.lastLifeCheck?.scores == ["Work": 3, "Joy": 10] && rs.lastLifeCheck?.lowest == ["Work"], "life check scores are kept in range")
    rs.data = before
    let wf = Focus.shared; wf.begin(title: "Zebra", minutes: 5, warmUp: true); wf.tick(301)
    check(wf.active && wf.mode == .stopwatch && wf.worked == 301, "a five-minute start keeps counting"); wf.finish(); rs.data = before
    do {
        // Planning: hours, gaps, split, undo, auto-move, filters, reminders, importers.
        let pl = Store.shared, keepData = pl.data; defer { pl.data = keepData }
        pl.data = AppData(); pl.undos = []
        let mon = Calendar.current.date(from: DateComponents(year: 2031, month: 3, day: 3))!, at = { (h: Double) in mon.addingTimeInterval(h * 3600) }
        pl.data.prefs.hours = ["1": [9, 12], "2": [0, 0], "3": [9, 17]]; pl.data.prefs.buffer = 15
        pl.data.blocks = [Block(title: "Busy", start: at(10), end: at(11))]
        let gs = pl.gaps(from: at(8), days: 2)
        check(gs.count == 2 && gs[0].duration == 45 * 60 && gs[1].start == at(11.25), "free time keeps hours, days off and gaps")
        var big = TaskItem(title: "Write lab report"); big.estimate = 120; big.tags = ["bio"]; big.priority = 4; big.due = mon; pl.data.tasks = [big]
        check(pl.split(big, from: at(8)) == 3 && pl.data.blocks.filter { $0.taskID == big.id }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } == 7200 && pl.split(big, from: at(8)) == 0, "a long task splits across gaps once")
        pl.undoSchedule(); check(pl.data.blocks.count == 1 && pl.undos.isEmpty, "undo removes the whole split")
        pl.block(task: big, at: at(9), minutes: 60); let work = pl.data.blocks.last!; pl.data.prefs.buffer = nil
        pl.data.blocks.append(Block(title: "Clash", start: at(9.5), end: at(9.75))); pl.reflow(now: at(8))
        check(pl.data.blocks.first { $0.id == work.id }?.start == at(11), "a clashing block moves to the next free time")
        check(big.matches("#bio p1 lab", now: mon) && big.matches("today <150m", now: mon) && !big.matches("p2", now: mon) && !big.matches("nodate", now: mon) && big.quadrant == 1, "smart filters and matrix")
        var ring = big; ring.reminders = [mon]; ring.nag = true
        check(Reminders.due([ring], now: mon - 60).count == 15 && Reminders.due([ring], now: mon + 600).count == 4, "ringing repeats each minute for 15")
        var finished = TaskItem(title: "Lab report draft"); finished.done = true; finished.estimate = 43; pl.data.tasks.append(finished)
        check(pl.suggestMinutes("New lab report", area: nil) == 45, "estimates come from similar tasks")
        pl.data.sessions = [Session(title: "=SUM(A1), \"x\"", start: mon, seconds: 1500)]
        check(pl.timesheet.contains(",25,\"'=SUM(A1), \"\"x\"\"\","), "timesheet quotes text and defuses formulas")
        check(Habit(name: "", days: [mon.adding(days: -2), mon.adding(days: -1)].map(\.dayKey)).streak(mon) == 2, "habit streak")
        check(pl.bringIn([Outside(title: "Fix", url: "u1")]) == 1 && pl.bringIn([Outside(title: "Fix", url: "u1")]) == 0, "reminders come in once")
        // One round with a made-up GitLab: an issue comes in, its new title and a tick here cross over.
        var calls: [String] = [], issue = "Fix"
        Script.fetch = { r in calls.append("\(r["method"] ?? "") \(r["body"] ?? "")"); return .init(status: 200, text: (r["method"] as? String) == "GET" ? #"[{"title":"\#(issue)","web_url":"https://gl.example/a/b/-/issues/7","due_date":"2031-03-03","project_id":1,"iid":7,"state":"opened"}]"# : "{}") }
        let apps = Apps.shared, st = Store.shared; apps.keep("GitLab", ["host": "gl.example", "key": "k", "back": "on"])
        func round() -> Int { var n: Int?; Task { n = (try? await apps.round("GitLab")) ?? -1 }; spin { n != nil }; return n ?? -1 }
        let came = round(), again = round()
        let mine = st.data.tasks.first { $0.origin?.kind == "GitLab" }
        check(came == 1 && again == 0 && mine?.title == "Fix" && mine?.due?.dayKey == "2031-03-03" && mine?.resources?.count == 1, "a GitLab issue comes in once, with its date")
        issue = "Fix it"; _ = round()
        let renamed = st.data.tasks.first { $0.origin?.kind == "GitLab" }; check(renamed?.title == "Fix it", "a title changed there changes here")
        if let t = renamed { st.toggleDone(t) }; calls = []; _ = round()
        check(calls.contains { $0.contains("close") }, "a tick here closes the issue")
        st.data.tasks.removeAll { $0.origin?.kind == "GitLab" }; apps.keep("GitLab", nil)
        check(Theme.presets.count == 6 && Color(hex: Theme.presets[0].light.bg) != nil, "themes load")
        let dice = Plugins.library.first { $0.id == "dice" }; var left = 2
        let own = Plugins.header("/* bearing-plugin {\"id\":\"x\",\"name\":\"X\",\"access\":[\"tasks\",\"write\",\"all\"]} */ 1")
        check(Plugins.library.count == 7 && dice != nil && own?.access == ["tasks", "write"] && Plugins.header("alert(1)") == nil, "plugins load, with only known rights")
        let sees = (try? JSONSerialization.jsonObject(with: Data(Plugins.view(pl.data, ["tasks"]).utf8))) as? [String: Any]
        check(Set(sees?.keys.map { $0 } ?? []) == ["tasks", "areas"], "a plugin sees only what it lists")
        if let own {
            let n = pl.data.tasks.count
            check(Plugins.handle(own, #"{"id":1,"method":"addTask","arg":[{"title":"P1","due":"2031-03-03"},{"title":"P2"}]}"#, left: &left, in: pl) == nil && pl.data.tasks.count == n + 2 && pl.data.tasks.contains { $0.title == "P1" && $0.due != nil }
                && Plugins.handle(own, #"{"id":2,"method":"addTask","arg":{"title":"P3"}}"#, left: &left, in: pl) != nil && pl.data.tasks.count == n + 2, "a plugin adds tasks, up to its limit")
            var ro = own; ro.access = ["tasks"]; left = 9
            check(Plugins.handle(ro, #"{"id":3,"method":"addTask","arg":{"title":"P3"}}"#, left: &left, in: pl) != nil && pl.data.tasks.count == n + 2, "a read-only plugin changes nothing")
        }
    }
    Store.shared.data.tasks.removeAll { $0.title == "Zebra essay" || $0.title == "Zebra call" }
    check(!focusing && ag.coachRun("start_focus", ["title": "Zebra"]) == "Focusing on Zebra" && ag.coachRun("start_focus", [:]).contains("Already focusing")
          && ag.coachRun("stop_focus", [:]) == "Focus session ended" && !Focus.shared.active, "agents can start and stop focus")
    #endif
    check(TaskEditor.url("/tmp/a.pdf")?.isFileURL == true && TaskEditor.url("drive.google.com/x")?.scheme == "https", "resource links resolve")
    check(Profile(name: "Purv Taparia").initials == "PT" && Profile(email: "a@b.c").initials == "A", "profile initials")
    let ft = Coach.fresh([.init(title: "Email Sam"), .init(title: "email  sam!"), .init(title: "Book flight")], existing: ["Book Flight"])
    check(ft.map(\.title) == ["Email Sam"], "found tasks drop duplicates of existing and each other")
    check(Sync.parse(Data(#"{"fields":{"modified":{"doubleValue":2.5},"data":{"stringValue":"{}"}}}"#.utf8))! == (2.5, "{}") && Sync.parse(Data("{}".utf8)) == nil, "sync reads a Firestore document")
    check(Sync.field("idToken", Data(#"{"idToken":"x"}"#.utf8)) == "x" && Sync.field("idToken", Data(#"{"error":{"code":400}}"#.utf8)) == nil, "sync refuses a failed sign-in")
    // Typed tasks: dates, classes, priority, repeats (Wed 9 Dec 2026, 10:00)
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10))!
    func day(_ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date { Calendar.current.date(from: DateComponents(year: 2026 + (m < 12 ? 1 : 0), month: m, day: d, hour: h, minute: mi))! }
    let mw = Area(name: "MakerWorks Lab", subs: ["Lab 4"]), bio = Area(name: "Biology"), essay = Goal(title: "Finish thesis")
    func tp(_ s: String) -> TaskParse { TaskParse.parse(s, now: now, areas: [mw, bio], goals: [essay]) }
    let cases: [(String, String, Date?)] = [
        ("essay due Dec 12", "essay", day(12, 12)),
        ("submit lab eod", "submit lab", day(12, 9)),
        ("plan trip next week", "plan trip", day(12, 14)),
        ("clean room this weekend", "clean room", day(12, 12)),
        ("pay rent on the 1st", "pay rent", day(1, 1)),
        ("report by end of month", "report", day(12, 31)),
        ("Buy milk", "Buy milk", nil),
    ]
    for (s, title, due) in cases { let p = tp(s); check(p.title == title && p.due == due, "parses “\(s)” → \(p.title) / \(p.due.map(TaskParse.label) ?? "none")") }
    // These go through NSDataDetector, which always reads against the real clock, so check them against today.
    let today = Date().startOfDay
    for (s, title, due) in [("call mom tomorrow at 5pm", "call mom", Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: today.adding(days: 1))), ("read ch 3 in 3 days", "read ch 3", today.adding(days: 3)), ("buy tomorrow", "buy", today.adding(days: 1))] {
        let p = TaskParse.parse(s, areas: [], goals: []); check(p.title == title && p.due == due, "parses “\(s)” → \(p.title) / \(p.due.map(TaskParse.label) ?? "none")")
    }
    let nt = TaskParse.parse("completing task 2 draft 1. Buy next Tuesday", areas: [], goals: [])
    check(nt.title == "completing task 2 draft 1." && nt.due.map { Calendar.current.component(.weekday, from: $0) == 3 && $0 > today && $0 <= today.adding(days: 14) } == true, "“Buy next Tuesday” → a Tuesday in the next two weeks")
    let gf = TaskParse.parse("gym fri", areas: [], goals: [])
    check(gf.title == "gym" && gf.due.map { Calendar.current.component(.weekday, from: $0) == 6 && $0 >= today && $0 <= today.adding(days: 7) } == true, "“gym fri” → the coming Friday")
    let pm = tp("order parts buy for MakerWorks Lab p1")
    check(pm.title == "order parts" && pm.area == mw.id && pm.priority == 4 && pm.tokens.count == 2, "class and priority parse out of a typed task")
    check(tp("wire motor for makerworks").area == mw.id && tp("#biology quiz !!").area == bio.id && tp("#biology quiz !!").priority == 3, "class names match loosely")
    let ps = tp("writeup in MakerWorks Lab / Lab 4"); check(ps.area == mw.id && ps.sub == "Lab 4" && ps.title == "writeup", "sub-project parses")
    check(tp("outline for finish thesis").goal == essay.id && tp("finish in time").area == nil && tp("finish in time").goal == nil, "goals match; short common words don't")
    let pr = tp("standup every monday at 9am")
    check(pr.every == "every monday at 9am" && pr.due == day(12, 14, 9) && pr.title == "standup", "repeating task parses with its first date")
    check(tp("water plants daily").every == "every day" && tp("water plants daily").due == day(12, 9), "daily repeats from today")
    check(TaskParse.advance("every monday at 9am", from: day(12, 14, 9)) == day(12, 21, 9) && TaskParse.advance("every month", from: day(12, 31)) == day(1, 31)
          && TaskParse.advance("every weekday", from: day(12, 11)) == day(12, 14) && TaskParse.advance("every 2 days", from: day(12, 9)) == day(12, 11), "repeats advance")
    // Repeating calendar events: this, this and following, all
    let es = Store.shared, savedGoals = es.data.prefs.eventGoals
    es.data.prefs.eventGoals = [:]
    let (g1, g2) = (UUID(), UUID())
    let occ = (0..<4).map { CalEvent(id: "luna", title: "Luna", start: day(12, 9 + 7 * $0 % 28, 9), end: day(12, 9 + 7 * $0 % 28, 10), allDay: false, color: .blue, series: "luna") }
    es.setEventGoal(occ[0], g1, scope: .all)
    check(occ.allSatisfy { es.eventGoal($0) == g1 }, "all events of a series count toward the pick")
    es.setEventGoal(occ[1], nil, scope: .this)
    check(es.eventGoal(occ[1]) == nil && es.eventGoal(occ[2]) == g1, "one event can opt out alone")
    es.setEventGoal(occ[2], g2, scope: .following)
    check(es.eventGoal(occ[0]) == g1 && es.eventGoal(occ[1]) == nil && es.eventGoal(occ[2]) == g2 && es.eventGoal(occ[3]) == g2, "this and following splits the series")
    es.setEventGoal(occ[3], g1, scope: .all)
    check(occ.allSatisfy { es.eventGoal($0) == g1 } && es.data.prefs.eventGoals.count == 1, "all events clears earlier exceptions")
    es.data.prefs.eventGoals = savedGoals
    print(failed == 0 ? "ALL PASSED" : "\(failed) FAILED")
    exit(failed == 0 ? 0 : 1)
}

final class GStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var log: [String] = []
    static let day = ISO8601DateFormatter().date(from: "2030-01-01T00:00:00Z")!
    static let list = ##"{"items":[{"id":"me@x","summary":"Me","accessRole":"owner","primary":true,"selected":true,"backgroundColor":"#112233"},{"id":"ro@x","summary":"Read only","accessRole":"reader"}]}"##
    static let events = #"{"items":[{"id":"e1","summary":"Timed","start":{"dateTime":"2030-01-01T10:00:00-05:00"},"end":{"dateTime":"2030-01-01T11:00:00-05:00"}},{"id":"e2","summary":"All day","start":{"date":"2030-01-02"},"end":{"date":"2030-01-03"}},{"id":"x","status":"cancelled"}]}"#
    override class func canInit(with r: URLRequest) -> Bool { r.url?.host == "www.googleapis.com" }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func startLoading() {
        let u = request.url!, m = request.httpMethod ?? ""
        let path = URLComponents(url: u, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
        Self.log.append("\(m) \(path)")
        let moved = #"{"id":"e3","summary":"Moved in Google","start":{"dateTime":"\#(ISO8601DateFormatter().string(from: Date().adding(days: 2)))"},"end":{"dateTime":"\#(ISO8601DateFormatter().string(from: Date().adding(days: 2) + 60))"}}"#
        let body = path.hasSuffix("calendarList") ? Self.list : m == "POST" ? #"{"id":"new"}"# : m == "GET" ? Self.events.replacingOccurrences(of: #"{"id":"x","#, with: moved + #",{"id":"x","#) : "{}"
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: u, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

// MARK: - Floating timer

/// Stays above other apps during a session without taking focus from them.
#if os(macOS)
@MainActor enum FloatingTimer {
    private static var panel: NSPanel?
    static func show() {
        guard panel == nil else { return }
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 48), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.contentView = NSHostingView(rootView: FloatingTimerView())
        if let f = NSScreen.main?.visibleFrame { p.setFrameOrigin(NSPoint(x: f.midX - 160, y: f.maxY - 60)) }
        p.orderFrontRegardless()
        panel = p
    }
    static func hide() { panel?.orderOut(nil); panel = nil }
}

private struct FloatingTimerView: View {
    private let focus = Focus.shared
    private var tint: Color {
        focus.phase == .rest ? goalColor(4) : Store.shared.goal(focus.goalID).map { goalColor($0.color) } ?? .brand
    }
    private var label: String {
        if let n = focus.notice { return "Focus Mode Active · \(n) is on your blocklist" }
        if focus.exitAt != nil { return "Ending soon" }
        if focus.phase == .rest { return "Break" }
        return focus.title.isEmpty ? "Focus" : focus.title
    }
    var body: some View {
        let music = Music.shared, store = Store.shared
        HStack(spacing: 6) {
            ZStack {
                Circle().stroke(tint.wash, lineWidth: 3)
                Circle().trim(from: 0, to: focus.mode == .stopwatch ? 1 : focus.progress).stroke(tint, style: .init(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                Button { focus.togglePause() } label: { Image(systemName: focus.paused ? "play.fill" : "pause.fill").font(.system(size: 9, weight: .bold)).frame(width: 22, height: 22).contentShape(.circle) }
                    .buttonStyle(.plain).hint(focus.paused ? "Resume" : "Pause", does: focus.paused ? "Resume focus" : "Pause focus", important: true).accessibilityLabel(focus.paused ? "Resume" : "Pause")
            }.frame(width: 26, height: 26)
            Text(label).font(.app(.callout).weight(.medium)).lineLimit(1).padding(.leading, 4)
            Spacer(minLength: 4)
            Text(focus.display).font(.system(.callout).weight(.semibold)).monospacedDigit()
            Menu {
                ForEach(music.categories, id: \.self) { c in
                    Button { store.data.prefs.musicSource = .library; store.data.prefs.musicCategory = c; music.reload(); music.play() } label: {
                        if music.playing && store.data.prefs.musicSource == .library && store.data.prefs.musicCategory == c { Label(c, systemImage: "checkmark") } else { Text(c) }
                    }
                }
                Divider()
                Button(music.playing ? "Pause Music" : "Play Music") { music.playing ? music.pause() : music.play() }
            } label: { Image(systemName: "headphones") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24).hint("Music", does: "Pick focus music").accessibilityLabel("Music")
            if focus.exitAt != nil { control("arrow.uturn.backward", "Keep going") { focus.cancelExit() } }
            else { control("checkmark", "Finish session") { focus.requestStop() } }
            control("chevron.down", "Hide until the next session") { FloatingTimer.hide() }
        }
        .padding(.leading, 11).padding(.trailing, 10)
        .frame(width: 320, height: 48)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.separator))
    }
    private func control(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).hint(name, important: true).accessibilityLabel(name)
    }
}
#endif
