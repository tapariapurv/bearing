import AppIntents
import Foundation

// Shortcuts and Siri. These run inside the app, so they use the same Store and focus timer as the buttons.

// MARK: - Things people can pick

struct TaskEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Task"
    static let defaultQuery = TaskQuery()
    let id: UUID
    @Property(title: "Title") var title: String
    @Property(title: "Due") var due: Date?
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: due.map { "\($0.formatted(date: .abbreviated, time: .omitted))" }) }
    init(_ t: TaskItem) { id = t.id; title = t.title; due = t.due }
}
struct TaskQuery: EntityStringQuery {
    @MainActor private var open: [TaskItem] { Store.shared.data.tasks.filter { !$0.done }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) } }
    @MainActor func entities(for ids: [UUID]) async throws -> [TaskEntity] { Store.shared.data.tasks.filter { ids.contains($0.id) }.map(TaskEntity.init) }
    @MainActor func entities(matching s: String) async throws -> [TaskEntity] { open.filter { $0.title.localizedCaseInsensitiveContains(s) }.map(TaskEntity.init) }
    @MainActor func suggestedEntities() async throws -> [TaskEntity] { open.prefix(30).map(TaskEntity.init) }
}
struct GoalEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Goal"
    static let defaultQuery = GoalQuery()
    let id: UUID
    let title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}
struct GoalQuery: EntityStringQuery {
    @MainActor private var all: [GoalEntity] { Store.shared.goals.map { GoalEntity(id: $0.id, title: $0.title) } }
    @MainActor func entities(for ids: [UUID]) async throws -> [GoalEntity] { all.filter { ids.contains($0.id) } }
    @MainActor func entities(matching s: String) async throws -> [GoalEntity] { all.filter { $0.title.localizedCaseInsensitiveContains(s) } }
    @MainActor func suggestedEntities() async throws -> [GoalEntity] { all }
}
enum GoalState: String, AppEnum {
    case onTrack, adjust, offTrack
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Goal Status"
    static let caseDisplayRepresentations: [GoalState: DisplayRepresentation] = [.onTrack: "On track", .adjust: "Adjust", .offTrack: "Off track"]
}
enum LifeArea: String, AppEnum {
    case Work, Money, Learning, Body, Mind, Rest, Partner, Family, Friends, Joy
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Life Area"
    static let caseDisplayRepresentations: [LifeArea: DisplayRepresentation] = [.Work: "Work", .Money: "Money", .Learning: "Learning", .Body: "Body", .Mind: "Mind", .Rest: "Rest", .Partner: "Partner", .Family: "Family", .Friends: "Friends", .Joy: "Joy"]
}
enum AppPage: String, AppEnum {
    case today, week, month, tasks, goals, focus, coach, journal, insights, projects, weeklyReview, lifeCheck, planDay, reflect
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Page"
    static let caseDisplayRepresentations: [AppPage: DisplayRepresentation] = [.today: "Today", .week: "Week", .month: "Month", .tasks: "Tasks", .goals: "Goals", .focus: "Focus", .coach: "Coach", .journal: "Journal", .insights: "Insights", .projects: "Projects", .weeklyReview: "Weekly Review", .lifeCheck: "Life Check", .planDay: "Plan My Day", .reflect: "Reflect"]
}
struct IntentFail: Error, CustomLocalizedStringResourceConvertible { let text: String; var localizedStringResource: LocalizedStringResource { "\(text)" } }
typealias Said = IntentResult & ProvidesDialog
typealias Told = IntentResult & ProvidesDialog & ReturnsValue<String>
@MainActor private func find(_ e: TaskEntity) throws -> TaskItem {
    guard let t = Store.shared.task(e.id) else { throw IntentFail(text: "That task is gone.") }; return t
}

// MARK: - Focus

struct StartFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Focus"
    static let description = IntentDescription("Starts a focus session, on a task or anything you name.", categoryName: "Focus")
    static let openAppWhenRun = true   // the timer lives in the app
    @Parameter(title: "What are you working on?") var what: String?
    @Parameter(title: "Task") var task: TaskEntity?
    @Parameter(title: "Minutes", inclusiveRange: (1, 600)) var minutes: Int?
    @MainActor func perform() async throws -> some Said {
        guard !Focus.shared.active else { throw IntentFail(text: "A focus session is already running.") }
        let t = try task.map(find), name = t?.title ?? what
        Focus.shared.begin(title: name ?? "", goal: t?.goalID, task: t?.id, minutes: minutes)
        return .result(dialog: "Focusing\(name.map { " on \($0)" } ?? "").")
    }
}
struct FiveMinuteIntent: AppIntent {
    static let title: LocalizedStringResource = "Just Five Minutes"
    static let description = IntentDescription("Starts five minutes on a task, or on today's one thing. The timer keeps counting if you carry on.", categoryName: "Focus")
    static let openAppWhenRun = true
    @Parameter(title: "Task") var task: TaskEntity?
    @MainActor func perform() async throws -> some Said {
        guard !Focus.shared.active else { throw IntentFail(text: "A focus session is already running.") }
        let one = Store.shared.oneThing, t = try task.map(find) ?? Store.shared.task(one?.taskID), name = t?.title ?? one?.title ?? ""
        Focus.shared.begin(title: name, goal: t?.goalID, task: t?.id, minutes: 5, warmUp: true)
        return .result(dialog: "Just five minutes\(name.isEmpty ? "" : " on \(name)"). Go.")
    }
}
struct PauseFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause or Resume Focus"
    static let description = IntentDescription("Pauses the running session, or resumes a paused one.", categoryName: "Focus")
    @MainActor func perform() async throws -> some Said {
        guard Focus.shared.active else { return .result(dialog: "No focus session is running.") }
        Focus.shared.togglePause(); return .result(dialog: Focus.shared.paused ? "Paused." : "Back to it.")
    }
}
struct StopFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Focus"
    static let description = IntentDescription("Ends the session, after the wait if strict blocking is on.", categoryName: "Focus")
    @MainActor func perform() async throws -> some Said {
        guard Focus.shared.active else { return .result(dialog: "No focus session is running.") }
        Focus.shared.requestStop()
        return .result(dialog: Focus.shared.active ? "Strict blocking is on, so the session ends after the wait." : "Focus session saved.")
    }
}
struct FocusStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Focus Status"
    static let description = IntentDescription("What you're focusing on and what the timer says.", categoryName: "Focus")
    @MainActor func perform() async throws -> some Told {
        let f = Focus.shared
        let s = !f.active ? "Not focusing." : "\(f.title.isEmpty ? "Focus" : f.title), \(f.display) \(f.mode == .stopwatch ? "so far" : "left")\(f.paused ? ", paused" : "")."
        return .result(value: s, dialog: "\(s)")
    }
}
struct FocusTimeIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Focus Time"
    static let description = IntentDescription("Minutes focused over the last days, 1 being today.", categoryName: "Focus")
    @Parameter(title: "Days", default: 1, inclusiveRange: (1, 365)) var days: Int
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Int> {
        let since = Date().startOfDay.adding(days: 1 - days), m = Int(Store.shared.data.sessions.filter { $0.start >= since }.reduce(0) { $0 + $1.seconds } / 60)
        return .result(value: m, dialog: "\(hm(Double(m) * 60)) focused.")
    }
}

// MARK: - Tasks

struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Task"
    static let description = IntentDescription("Adds a task. Dates, times and #projects in the text are understood, like \"call mom tomorrow at 5pm\".", categoryName: "Tasks")
    @Parameter(title: "Task", requestValueDialog: "What's the task?") var text: String
    @MainActor func perform() async throws -> some Said { Store.shared.quickAdd(text, as: .task); await Sync.push(); return .result(dialog: "Added \(text).") }
}
struct CompleteTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete Task"
    static let description = IntentDescription("Checks off a task.", categoryName: "Tasks")
    @Parameter(title: "Task") var task: TaskEntity
    @MainActor func perform() async throws -> some Said { let t = try find(task); if !t.done { Store.shared.toggleDone(t) }; await Sync.push(); return .result(dialog: "Done: \(t.title).") }
}
struct RescheduleTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Change Due Date"
    static let description = IntentDescription("Moves a task to another date and time.", categoryName: "Tasks")
    @Parameter(title: "Task") var task: TaskEntity
    @Parameter(title: "Due") var due: Date
    @MainActor func perform() async throws -> some Said { var t = try find(task); t.due = due; Store.shared.updateTask(t); await Sync.push(); return .result(dialog: "\(t.title) is due \(TaskParse.label(due)).") }
}
struct SetPriorityIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Task Priority"
    static let description = IntentDescription("1 is the most urgent, 4 is normal.", categoryName: "Tasks")
    @Parameter(title: "Task") var task: TaskEntity
    @Parameter(title: "Priority", inclusiveRange: (1, 4)) var level: Int
    @MainActor func perform() async throws -> some Said { var t = try find(task); t.priority = 5 - level; Store.shared.updateTask(t); await Sync.push(); return .result(dialog: "\(t.title) is priority \(level).") }
}
struct FindTasksIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Tasks"
    static let description = IntentDescription("Open tasks that contain some text, or all of them.", categoryName: "Tasks")
    @Parameter(title: "Contains") var text: String?
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[TaskEntity]> {
        .result(value: Store.shared.data.tasks.filter { !$0.done && (text ?? "").isEmpty || !$0.done && $0.title.localizedCaseInsensitiveContains(text ?? "") }.map(TaskEntity.init))
    }
}
struct TasksDueIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Tasks Due"
    static let description = IntentDescription("Open tasks due within some days, overdue ones included. 1 is today.", categoryName: "Tasks")
    @Parameter(title: "Days", default: 1, inclusiveRange: (1, 90)) var days: Int
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<[TaskEntity]> {
        let end = Date().startOfDay.adding(days: days), l = Store.shared.data.tasks.filter { !$0.done && ($0.due ?? .distantFuture) < end }.sorted { $0.priority > $1.priority }
        return .result(value: l.map(TaskEntity.init), dialog: l.isEmpty ? "Nothing due." : "\(l.count) due: \(l.prefix(5).map(\.title).joined(separator: ", ")).")
    }
}

// MARK: - Calendar and planning

struct WhatsNextIntent: AppIntent {
    static let title: LocalizedStringResource = "What's Next"
    static let description = IntentDescription("Your next time block and what's due today.", categoryName: "Planning")
    @MainActor func perform() async throws -> some Told {
        let st = Store.shared, now = Date(), tomorrow = now.startOfDay.adding(days: 1)
        let block = st.data.blocks.filter { $0.end > now && $0.start < tomorrow }.min { $0.start < $1.start }
        let due = st.data.tasks.filter { !$0.done && ($0.due ?? .distantFuture) < tomorrow }.sorted { $0.priority > $1.priority }
        var s = block.map { $0.start <= now ? "Now: \($0.title), until \($0.end.clock)." : "Next: \($0.title) at \($0.start.clock)." } ?? "Nothing else on your calendar today."
        s += due.isEmpty ? " Nothing due today." : " \(due.count) due today, starting with \(due[0].title)."
        return .result(value: s, dialog: "\(s)")
    }
}
struct ScheduleIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Schedule"
    static let description = IntentDescription("A day's time blocks and events.", categoryName: "Planning")
    @Parameter(title: "Date") var date: Date?
    @MainActor func perform() async throws -> some Told {
        let d = (date ?? Date()).startOfDay, st = Store.shared, ids = Set(st.data.blocks.compactMap(\.eventID))
        let ev = CalendarService.shared.events(from: d, to: d.adding(days: 1)).filter { !ids.contains($0.id) }.map { ($0.start, $0.title) }
        let l = (st.blocks(on: d).map { ($0.start, $0.title) } + ev).sorted { $0.0 < $1.0 }
        let s = l.isEmpty ? "Nothing scheduled." : l.map { "\($0.0.clock) \($0.1)" }.joined(separator: "\n")
        return .result(value: s, dialog: "\(s)")
    }
}
struct ScheduleTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Schedule Task"
    static let description = IntentDescription("Holds time for a task, at a time you choose or in the next free slot.", categoryName: "Planning")
    @Parameter(title: "Task") var task: TaskEntity
    @Parameter(title: "Start") var start: Date?
    @Parameter(title: "Minutes", inclusiveRange: (5, 600)) var minutes: Int?
    @MainActor func perform() async throws -> some Said {
        let st = Store.shared, t = try find(task), m = minutes ?? st.data.prefs.blockLength, s = start ?? st.nextFreeSlot(minutes: m)
        st.addBlock(Block(title: t.title, start: s, end: s.addingTimeInterval(Double(m) * 60), goalID: t.goalID, taskID: t.id)); await Sync.push()
        return .result(dialog: "\(t.title) is on your calendar, \(TaskParse.label(s)).")
    }
}
struct AddBlockIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Time Block"
    static let description = IntentDescription("Blocks time for anything.", categoryName: "Planning")
    @Parameter(title: "Title") var name: String
    @Parameter(title: "Start") var start: Date
    @Parameter(title: "Minutes", default: 60, inclusiveRange: (5, 600)) var minutes: Int
    @Parameter(title: "Goal") var goal: GoalEntity?
    @MainActor func perform() async throws -> some Said {
        Store.shared.addBlock(Block(title: name, start: start, end: start.addingTimeInterval(Double(minutes) * 60), goalID: goal?.id)); await Sync.push()
        return .result(dialog: "Blocked \(name), \(TaskParse.label(start)).")
    }
}
struct FreeSlotIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Free Time"
    static let description = IntentDescription("The next gap long enough for what you need.", categoryName: "Planning")
    @Parameter(title: "Minutes", default: 60, inclusiveRange: (5, 600)) var minutes: Int
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Date> {
        let s = Store.shared.nextFreeSlot(minutes: minutes); return .result(value: s, dialog: "You're free \(TaskParse.label(s)).")
    }
}
struct SetOneThingIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Today's One Thing"
    static let description = IntentDescription("Picks the most important thing for today and holds time for it.", categoryName: "Planning")
    @Parameter(title: "One Thing", requestValueDialog: "What one thing would make today count?") var text: String
    @MainActor func perform() async throws -> some Said {
        let st = Store.shared; guard let o = st.setOneThing(text) else { throw IntentFail(text: "Say what it is first.") }
        await Sync.push(); let b = st.data.blocks.first { $0.id == o.blockID }
        return .result(dialog: "\(o.title)\(b.map { ", at \($0.start.clock)" } ?? ""). Go get it.")
    }
}
struct GetOneThingIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Today's One Thing"
    static let description = IntentDescription("The thing you picked for today.", categoryName: "Planning")
    @MainActor func perform() async throws -> some Told { let s = Store.shared.oneThing?.title ?? "You haven't picked one yet."; return .result(value: s, dialog: "\(s)") }
}
struct FinishOneThingIntent: AppIntent {
    static let title: LocalizedStringResource = "Finish Today's One Thing"
    static let description = IntentDescription("Marks it done and checks off its task.", categoryName: "Planning")
    @MainActor func perform() async throws -> some Said {
        guard Store.shared.oneThing != nil else { throw IntentFail(text: "You haven't picked one yet.") }
        Store.shared.finishOneThing(); await Sync.push(); return .result(dialog: "Done. That's the day made.")
    }
}

// MARK: - Coach

struct AskCoachIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Coach"
    static let description = IntentDescription("Asks your coach anything. It knows your goals, calendar, tasks and focus history.", categoryName: "Coach")
    @Parameter(title: "Question", requestValueDialog: "What do you want to ask?") var question: String
    @MainActor func perform() async throws -> some Told {
        let r = try await AI.complete(system: Coach.system, prompt: question + "\n\nAnswer in at most three short spoken sentences. No markdown, no visuals, no actions.")
        let s = Coach.split(r).0; return .result(value: s, dialog: "\(s)")
    }
}
struct PlanDayIntent: AppIntent {
    static let title: LocalizedStringResource = "Plan My Day"
    static let description = IntentDescription("Your coach drafts today's blocks, reads them to you, and adds them once you confirm.", categoryName: "Coach")
    @MainActor func perform() async throws -> some Said {
        let d = try await Coach.draftDay()
        guard !d.changes.isEmpty else { return .result(dialog: "Your day already looks full. \(d.summary ?? "")") }
        let l = d.changes.map { "\($0.action == "add" ? "" : $0.action + " ")\($0.title)\($0.start.map { " at \($0)" } ?? "")" }.joined(separator: ", ")
        try await requestConfirmation(result: .result(dialog: "Here's the plan: \(l). Add it?"))
        Coach.apply(d.changes); Store.shared.data.plannedDay = Date().dayKey; await Sync.push()
        return .result(dialog: "Your day is planned.")
    }
}

// MARK: - Goals and reviews

struct GoalProgressIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Goal Progress"
    static let description = IntentDescription("Hours focused on a goal in the last 7 days, against its weekly target.", categoryName: "Goals")
    @Parameter(title: "Goal") var goal: GoalEntity
    @MainActor func perform() async throws -> some Told {
        guard let g = Store.shared.goal(goal.id) else { throw IntentFail(text: "That goal is gone.") }
        let h = Store.shared.data.sessions.filter { $0.goalID == g.id && $0.start > Date().adding(days: -7) }.reduce(0) { $0 + $1.seconds }
        let s = "\(g.title): \(hm(h)) of \(hm(g.weeklyHours * 3600)) this week. \(g.status.label)."; return .result(value: s, dialog: "\(s)")
    }
}
struct SetGoalStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Goal Status"
    static let description = IntentDescription("Marks a goal on track, adjust or off track.", categoryName: "Goals")
    @Parameter(title: "Goal") var goal: GoalEntity
    @Parameter(title: "Status") var status: GoalState
    @MainActor func perform() async throws -> some Said {
        guard let i = Store.shared.data.goals.firstIndex(where: { $0.id == goal.id }) else { throw IntentFail(text: "That goal is gone.") }
        let v = GoalStatus(rawValue: status.rawValue)!; Store.shared.data.goals[i].status = v; await Sync.push(); return .result(dialog: "\(goal.title): \(v.label).")
    }
}
struct SaveReviewIntent: AppIntent {
    static let title: LocalizedStringResource = "Save Weekly Review"
    static let description = IntentDescription("Saves wins, what to improve and your top three, and holds time for each.", categoryName: "Reviews")
    @Parameter(title: "Wins", requestValueDialog: "What went well this week?") var wins: [String]
    @Parameter(title: "To Improve") var improve: [String]?
    @Parameter(title: "Top Three", requestValueDialog: "What are your top three for next week?") var top: [String]
    @MainActor func perform() async throws -> some Said { Store.shared.saveReview(wins: wins, improve: improve ?? [], top: top, schedule: true); await Sync.push(); return .result(dialog: "Review saved, with time held for your priorities.") }
}
struct GetReviewIntent: AppIntent {
    static let title: LocalizedStringResource = "Get This Week's Priorities"
    static let description = IntentDescription("The top three from your last weekly review.", categoryName: "Reviews")
    @MainActor func perform() async throws -> some Told { let s = Store.shared.lastReview.map { $0.top.joined(separator: ", ") } ?? "No weekly review yet."; return .result(value: s, dialog: "\(s)") }
}
struct RateLifeIntent: AppIntent {
    static let title: LocalizedStringResource = "Rate a Life Area"
    static let description = IntentDescription("Scores how satisfied you are with one area, 0 to 10.", categoryName: "Reviews")
    @Parameter(title: "Area") var area: LifeArea
    @Parameter(title: "Score", inclusiveRange: (0, 10)) var score: Int
    @MainActor func perform() async throws -> some Said { Store.shared.saveLifeCheck([area.rawValue: score]); await Sync.push(); return .result(dialog: "\(area.rawValue) is \(score) out of 10.") }
}
struct GetLifeIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Life Check"
    static let description = IntentDescription("Your latest scores and the areas that need attention.", categoryName: "Reviews")
    @MainActor func perform() async throws -> some Told {
        let s = Store.shared.lastLifeCheck.map { c in LifeCheck.areas.compactMap { a in c.scores[a].map { "\(a) \($0)" } }.joined(separator: ", ") + "." } ?? "No life check yet."; return .result(value: s, dialog: "\(s)")
    }
}
struct DayScoreIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Day Score"
    static let description = IntentDescription("Today's score, 0 to 100.", categoryName: "Reviews")
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Int> { let n = Store.shared.dayScore; return .result(value: n, dialog: "\(n) percent.") }
}

// MARK: - Notes and navigation

struct CaptureNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture Note"
    static let description = IntentDescription("Gets a thought out of your head so you can keep working.", categoryName: "Notes")
    @Parameter(title: "Note", requestValueDialog: "What's on your mind?") var text: String
    @MainActor func perform() async throws -> some Said { Store.shared.quickAdd(text, as: .note); await Sync.push(); return .result(dialog: "Saved. Back to it.") }
}
struct AddJournalIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Journal"
    static let description = IntentDescription("Adds to today's journal entry.", categoryName: "Notes")
    @Parameter(title: "Text", requestValueDialog: "What do you want to write?") var text: String
    @MainActor func perform() async throws -> some Said { Store.shared.quickAdd(text, as: .journal); await Sync.push(); return .result(dialog: "Added to your journal.") }
}
struct GetJournalIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Journal Entry"
    static let description = IntentDescription("The journal entry for a day.", categoryName: "Notes")
    @Parameter(title: "Date") var date: Date?
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> { let k = (date ?? Date()).dayKey; return .result(value: Store.shared.data.journal.first { $0.id == k }?.text ?? "") }
}
struct OpenPageIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Page"
    static let description = IntentDescription("Opens Bearing on a page, or on your weekly review, life check or plan.", categoryName: "Navigation")
    static let openAppWhenRun = true
    @Parameter(title: "Page") var page: AppPage
    @MainActor func perform() async throws -> some IntentResult {
        let n = Nav.shared
        switch page {
        case .weeklyReview: n.weekReview = true
        case .lifeCheck: n.lifeCheck = true
        case .planDay: n.dailySync = true
        case .reflect: n.reflect = true
        default: if let p = Page.allCases.first(where: { $0.rawValue.lowercased() == page.rawValue }) { n.page = p }
        }
        return .result()
    }
}

/// Apple allows ten of these. Every intent above is in the Shortcuts app; these also work by voice with no setup.
struct BearingShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartFocusIntent(), phrases: ["Start focus in \(.applicationName)", "Focus with \(.applicationName)", "Focus on \(\.$task) in \(.applicationName)"], shortTitle: "Start Focus", systemImageName: "timer")
        AppShortcut(intent: FiveMinuteIntent(), phrases: ["Just five minutes in \(.applicationName)", "Five minute start in \(.applicationName)"], shortTitle: "Just 5 Minutes", systemImageName: "5.circle")
        AppShortcut(intent: StopFocusIntent(), phrases: ["Stop focus in \(.applicationName)"], shortTitle: "Stop Focus", systemImageName: "stop.circle")
        AppShortcut(intent: AddTaskIntent(), phrases: ["Add a task in \(.applicationName)", "Add to \(.applicationName)"], shortTitle: "Add Task", systemImageName: "plus.circle")
        AppShortcut(intent: CompleteTaskIntent(), phrases: ["Complete a task in \(.applicationName)", "Complete \(\.$task) in \(.applicationName)"], shortTitle: "Complete Task", systemImageName: "checkmark.circle")
        AppShortcut(intent: WhatsNextIntent(), phrases: ["What's next in \(.applicationName)", "What's my plan in \(.applicationName)"], shortTitle: "What's Next", systemImageName: "calendar")
        AppShortcut(intent: SetOneThingIntent(), phrases: ["Set my one thing in \(.applicationName)", "Set today's one thing in \(.applicationName)"], shortTitle: "Today's One Thing", systemImageName: "star")
        AppShortcut(intent: AskCoachIntent(), phrases: ["Ask \(.applicationName)", "Ask my \(.applicationName) coach"], shortTitle: "Ask Coach", systemImageName: "bubble.left")
        AppShortcut(intent: PlanDayIntent(), phrases: ["Plan my day with \(.applicationName)", "Plan my day in \(.applicationName)"], shortTitle: "Plan My Day", systemImageName: "wand.and.stars")
        AppShortcut(intent: OpenPageIntent(), phrases: ["Open \(\.$page) in \(.applicationName)"], shortTitle: "Open Page", systemImageName: "square.grid.2x2")
    }
}
