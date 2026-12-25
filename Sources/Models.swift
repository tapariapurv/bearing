import SwiftUI
import Observation

// MARK: - Data

struct Goal: Codable, Identifiable, Hashable {
    var id = UUID()
    var title = ""
    var why = ""
    var metric = ""            // how you'll know it's done
    var color = 0
    var weeklyHours = 5.0
    var notes = ""             // brief next actions
    var status = GoalStatus.none
    var coachNote = ""
    var archived = false
    var level: GoalTier?       // optional so older data files still load
    var tier: GoalTier { get { level ?? .core } set { level = newValue } }
}
enum GoalTier: String, Codable, CaseIterable { case core = "Core", secondary = "Secondary", support = "Support area" }
extension GoalTier { var rank: Int { Self.allCases.firstIndex(of: self)! } }
struct QA: Codable, Hashable { var q: String; var a: String }
enum GoalStatus: String, Codable { case none, onTrack, adjust, offTrack
    var label: String { switch self { case .none: "Not reviewed"; case .onTrack: "On track"; case .adjust: "Adjust"; case .offTrack: "Off track" } }
    var color: Color { switch self { case .none: .secondary; case .onTrack: goalPalette[4]; case .adjust: goalPalette[6]; case .offTrack: goalPalette[1] } }
}
struct TaskItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var todoistID: String?
    var title = ""
    var notes = ""
    var project = ""
    var goalID: UUID?
    var due: Date?
    var priority = 1           // Todoist scale: 4 is P1
    var done = false
    var areaID: UUID?          // class or project (custom system)
    var doneAt: Date?          // when it was checked off, for stats
    var sub: String?           // sub-project tag inside a class
    var resources: [String]?   // links, Drive links, file paths
    var every: String?         // repeats, as a Todoist phrase: "every monday"
    var subtasks: [Subtask]?, tags: [String]?, column: String?   // column: where it sits on a board
    var estimate: Int?         // planned minutes
    var starts: Date?          // first day on the timeline
    var reminders: [Date]?, nag: Bool?   // nag: ring every minute until it's opened or done
    var place: TaskPlace?      // remind on arrival
    var logged: Int?           // focus seconds already sent to Jira, GitLab and the like
    var origin: TaskOrigin?    // the item in another app this task is matched with
}
struct Subtask: Codable, Identifiable, Hashable { var id = UUID(), title = "", done = false }
/// How the other app's item looked at the last sync, so each side's changes can be told apart. Written by web/app/trackers.js.
struct TaskOrigin: Codable, Hashable { var kind = "", url = "", ref = "", title = "", due: String?, done = false }
struct TaskPlace: Codable, Hashable { var name = "", lat = 0.0, lon = 0.0 }
struct Habit: Codable, Identifiable, Hashable { var id = UUID(), name = "", days: [String] = [] }
struct Countdown: Codable, Identifiable, Hashable { var id = UUID(), title = "", date = Date() }
struct TaskBoard: Codable, Identifiable, Hashable { var id = UUID(), name = "", columns: [String] = [], filter: String? }   // the last column marks tasks done
struct Block: Codable, Identifiable, Hashable {
    var id = UUID()
    var title = ""
    var start = Date()
    var end = Date()
    var goalID: UUID?
    var taskID: UUID?
    var eventID: String?       // macOS Calendar event
    var energy: Energy?        // tagged during reflection
    var done: Bool?            // marked during reflection
}
enum Energy: String, Codable { case energizing, draining }
/// One goal's rating in a daily reflection.
struct GoalRating: Codable, Hashable { var goal: UUID; var rating: String; var note = "" }
struct Reflection: Codable, Identifiable, Hashable { var id: String; var ratings: [GoalRating]; var missed: [String]? = nil }   // id = day key reflected on
struct Session: Codable, Identifiable, Hashable {
    var id = UUID()
    var title = ""
    var goalID: UUID?
    var taskID: UUID?
    var start = Date()
    var seconds = 0.0
    var pausedSeconds = 0.0
    var distractions = 0
    var activity: [AppTime]?   // on-device app tracking
    var quality: Int { Self.quality(seconds: seconds, paused: pausedSeconds, distractions: distractions) }
    static func quality(seconds: Double, paused: Double, distractions: Int) -> Int {
        guard seconds > 0 else { return 0 }
        return max(0, Int((seconds / (seconds + paused) * 100).rounded()) - distractions * 5)
    }
}
struct JournalEntry: Codable, Identifiable, Hashable {
    var id: String             // yyyy-MM-dd
    var prompt = ""
    var text = ""
}
/// The coach's brief for one day.
struct MorningBrief: Codable {
    var id: String             // day key
    var text: String
    var hidden: Bool?
}
struct ChatMsg: Codable, Identifiable, Hashable {
    var id = UUID()
    var role: String           // user | assistant
    var text: String
    var applied: Bool?         // AI actions in this reply were applied
    var failed: String?        // the ones that couldn't be
}
struct Capture: Codable, Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var title = ""
    var source = "Voice"       // Voice | Notes
    var audioFile: String?
    var text = ""
    var followUps = ""
}
struct TodoistCommand: Codable, Hashable {
    var uuid = UUID().uuidString
    var type: String
    var tempID: String?
    var taskID: UUID?
    var args: [String: JSONValue]
}
enum JSONValue: Codable, Hashable {
    case string(String), int(Int), object([String: String]), list([String]), null
    func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        switch self { case .string(let s): try c.encode(s); case .int(let i): try c.encode(i); case .object(let o): try c.encode(o); case .list(let l): try c.encode(l); case .null: try c.encodeNil() }
    }
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .null } else if let i = try? c.decode(Int.self) { self = .int(i) }
        else if let s = try? c.decode(String.self) { self = .string(s) } else if let l = try? c.decode([String].self) { self = .list(l) } else { self = .object(try c.decode([String: String].self)) }
    }
}
enum TimerMode: String, Codable, CaseIterable { case stopwatch = "Stopwatch", countdown = "Timer", pomodoro = "Pomodoro" }
enum MusicSource: String, Codable, CaseIterable { case library = "Library", folder = "My folder", spotify = "Spotify", appleMusic = "Apple Music", none = "Silence" }

struct Prefs: Codable {
    var provider = AIProvider.bearing
    var aiDefaulted: Bool?     // moved off the old Ollama default once
    var models: [String: String] = [:]
    var customURL = "http://localhost:8080/v1"
    var coachReadsJournal = true
    var calendarID: String?
    var eventGoals: [String: UUID] = [:]
    var blockSites = ["x.com", "twitter.com", "reddit.com", "youtube.com", "instagram.com", "facebook.com", "tiktok.com"]
    var blockApps: [String] = []
    var distractingApps: [String]?
    var blockDuringFocus = false
    var exitDelay = 60
    var timerMode = TimerMode.pomodoro
    var countdownMinutes = 50
    var workMinutes = 25, breakMinutes = 5, longBreakMinutes = 15, cycles = 4
    var musicSource = MusicSource.library
    var musicCategory = "Lo-fi"
    var musicVolume = 0.6
    var musicFolder: String?
    var externalURI = ""
    var soundLevels: [String: Double] = [:]
    var playOnFocus = true
    var lastScan: Date?        // last time Coach.findTasks read mail and notes
    var profile: Profile?      // signed-in Google account; nil shows the welcome screen
    var system: AppSystem?     // nil is GPS
    var labelSync: Bool?, blockMinutes: Int?, dayStart: Int?, dayEnd: Int?, defaultGroup: TaskGrouping?, defaultSort: TaskSort?
    var coachNotes: String?    // the person's own instructions for the coach
    var morningBrief: Bool?    // nil = on
    var onboarded: Bool?       // false while onboarding runs; nil for people from before it existed
    var emailTasks: Bool?, emailGoals: Bool?, emailNews: Bool?   // email opt-ins read by the server: tasks and goals default off, news on
    var agentAccess: [String: String]?, agentKey: String?, webKey: String?   // agent permissions per scope, the hosted MCP server's secret, the web app's secret
    var hoverHints: Bool?, hintScope: HintScope?, hintStyle: HintStyle?   // hover previews: nil is on, everything, just the name
    var hours: [String: [Int]]?   // working hours by weekday, "0" is Sunday; [0, 0] is a day off
    var buffer: Int?, capacity: Int?, breakEvery: Int?, autoMove: Bool?   // minutes between blocks, minutes in a full day, break reminder
    var appearance: String?, accent: String?, zone: String?   // "light" or "dark", hex color, second time zone
    var lang: String?, homeZone: String?, plugins: [PluginItem]?, theme: Theme?   // homeZone is used by the web, Windows and Linux apps
    var blockLength: Int { blockMinutes ?? 60 }
}
/// Page, card and text colors for light and dark. The presets are in web/app/themes.js.
struct Theme: Codable, Hashable {
    struct Side: Codable, Hashable { var bg = "", card = "", ink = "" }
    var name = "Custom", accent: String?, light = Side(), dark = Side()
    static let presets: [Theme] = { let s = Script.source("themes"); return s.firstIndex(of: "[").flatMap { try? JSONDecoder().decode([Theme].self, from: Data(s[$0...].utf8)) } ?? [] }()
}
struct PluginItem: Codable, Hashable { var id: String; var code: String?, store: String? }
struct Profile: Codable, Hashable {
    var name = "", email = ""
    var symbol: String?        // chosen avatar icon (SF Symbol); nil shows initials
    var color: Int?            // goalPalette index behind the icon or initials
    var photo: Data?           // small JPEG, wins over symbol and initials
    var initials: String { let w = (name.isEmpty ? email : name).split(separator: " ").prefix(2); return w.compactMap { $0.first.map(String.init) }.joined().uppercased() }
}
struct AppData: Codable {
    var compass = ""
    var seasonName = "This season"
    var seasonStart = Calendar.current.startOfDay(for: Date())
    var seasonWeeks = 12
    var goals: [Goal] = []
    var tasks: [TaskItem] = []
    var blocks: [Block] = []
    var sessions: [Session] = []
    var checkIns: [CheckIn]?   // answers to "what did you just do?" pings
    var journal: [JournalEntry] = []
    var chat: [ChatMsg] = []
    var captures: [Capture] = []
    var todoistToken = false
    var syncToken = "*"
    var outbox: [TodoistCommand] = []
    var projects: [String: String] = [:]
    var prefs = Prefs()
    var seasonQA: [QA]?        // answers from season setup
    var areas: [Area]?         // classes and standalone projects
    var views: [TaskView]?     // saved task views
    var about: [QA]?           // answers to the coach's get-to-know-you questions (recent)
    var aboutSummary: String?  // older answers, compacted by the model
    var reflections: [Reflection]?
    var plannedDay: String?    // day key of the last daily sync
    var oneThing: OneThing?    // today's pick; ignored once the day passes
    var weekReviews: [WeekReview]?
    var lifeChecks: [LifeCheck]?
    var memory: [String]?      // facts the coach chose to remember, newest last
    var habits: [Habit]?, countdowns: [Countdown]?, boards: [TaskBoard]?
    var brief: MorningBrief?
    var dropped: [String]?     // links of imported tasks deleted here, so they don't come back
}

extension Date {
    var dayKey: String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f.string(from: self) }
    var startOfDay: Date { Calendar.current.startOfDay(for: self) }
    var startOfWeek: Date { Calendar.current.dateInterval(of: .weekOfYear, for: self)?.start ?? startOfDay }
    func adding(days: Int) -> Date { Calendar.current.date(byAdding: .day, value: days, to: self)! }
    var clock: String { formatted(date: .omitted, time: .shortened) }
}
func hm(_ seconds: Double) -> String {
    let m = Int(seconds / 60); return m < 60 ? "\(m)m" : "\(m / 60)h \(m % 60)m"
}
func dyn(_ l: UInt32, _ d: UInt32) -> Color {
    #if os(iOS)
    func c(_ v: UInt32) -> UIColor { UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? c(d) : c(l) })
    #else
    func c(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? c(d) : c(l) })
    #endif
}
let goalPalette = [dyn(0x38BDF8, 0x7DD3FC), dyn(0xEF4444, 0xF87171), dyn(0x14B8A6, 0x2DD4BF), dyn(0xE5409F, 0xF472B6),
                   dyn(0x3FAE86, 0x4ADE9F), dyn(0x84CC16, 0xA3E635), dyn(0xF59E0B, 0xFBBF24), dyn(0x64748B, 0x94A3B8)]
let goalColorNames = ["Sky", "Coral", "Teal", "Pink", "Green", "Lime", "Amber", "Slate"]
func goalColor(_ i: Int) -> Color { goalPalette[abs(i) % 8] }
extension Color {
    /// Bearing green: primary actions and selection. Projects and goals bring their own colors.
    static var brand: Color { accentHex.flatMap(Color.init(hex:)) ?? dyn(0x2E9E74, 0x5FD3A5) }
    nonisolated(unsafe) static var accentHex: String?   // the chosen accent, copied from Prefs
    /// Pastel green (#E3F2EC) for selected rows, chips and soft fills.
    static var brandSoft: Color { accentHex.flatMap(Color.init(hex:))?.opacity(0.16) ?? dyn(0xE3F2EC, 0x1A3329) }
    static var page: Color { themed(\.card) ?? dyn(0xFFFFFF, 0x161618) }
    static var chrome: Color { themed(\.bg) ?? dyn(0xF3F6F4, 0x0C0F0E) }   // window background behind the floating panels
    static var surface: Color { themed(\.card) ?? dyn(0xFFFFFF, 0x1B1C22) }
    static var text: Color? { themed(\.ink) }
    nonisolated(unsafe) static var theme: Theme?   // the chosen theme, copied from Prefs
    private static func themed(_ k: KeyPath<Theme.Side, String>) -> Color? {
        func v(_ s: String) -> UInt32? { let h = s.replacingOccurrences(of: "#", with: ""); return h.count == 6 ? UInt32(h, radix: 16) : nil }
        guard let t = theme, let l = v(t.light[keyPath: k]), let d = v(t.dark[keyPath: k]) else { return nil }
        return dyn(l, d)
    }
    /// Soft fill behind colored content, and readable text to put on it.
    var wash: Color { opacity(0.16) }
    init?(hex: String) {
        let h = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
    var hexString: String {
        let r = resolve(in: EnvironmentValues()); func c(_ x: Float) -> Int { Int((max(0, min(1, x)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r.red), c(r.green), c(r.blue))
    }
    var ink: Color { if #available(macOS 15, iOS 18, *) { mix(with: .primary, by: 0.4) } else { opacity(0.85) } }
}

// MARK: - Store

@Observable @MainActor final class Store {
    static let shared = Store()
    static let dir: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(isDemo ? "BearingDemo" : "Bearing")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    nonisolated static var isDemo: Bool { isTesting }
    nonisolated static var isTesting: Bool { CommandLine.arguments.contains("--snapshot") || CommandLine.arguments.contains("--selftest") || CommandLine.arguments.contains("--coachtest") }
    var data = AppData() { didSet { Color.accentHex = data.prefs.accent; Color.theme = data.prefs.theme; Lang.use(data.prefs.lang); scheduleSave(); Sync.changed() } }
    var undos: [[(id: UUID, was: Block?)]] = []   // schedule changes, newest last
    @ObservationIgnored var changing = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    private var file: URL { Self.dir.appendingPathComponent("data.json") }

    init() {
        guard !Self.isTesting, let raw = try? Data(contentsOf: file) else { return }
        do {
            data = try Self.decoder.decode(AppData.self, from: raw)
            // Older installs defaulted to Ollama; move them to Bearing AI unless they picked an Ollama model.
            if data.prefs.aiDefaulted == nil {
                if data.prefs.provider == .ollama, data.prefs.models["ollama"] == nil { data.prefs.provider = .bearing }
                data.prefs.aiDefaulted = true
            }
        }
        catch { // Never overwrite data we couldn't read
            try? raw.write(to: Self.dir.appendingPathComponent("data-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
        }
    }
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { try? await Task.sleep(for: .milliseconds(300)); if !Task.isCancelled { saveNow(); publishWidgets(); Reminders.sync() } }
    }
    private func publishWidgets() {
        if !Store.isTesting { WidgetBridge.publish() }
    }
    // ponytail: whole-file JSON save; move to SQLite if data ever reaches tens of MB
    func saveNow() { guard !Self.isTesting else { return }; if let d = try? Self.encoder.encode(data) { try? d.write(to: file, options: .atomic) } }

    // MARK: Queries
    /// Active goals in priority order: core, then secondary, then support areas, each in the order you ranked them.
    var goals: [Goal] { data.goals.filter { !$0.archived }.enumerated().sorted { ($0.element.tier.rank, $0.offset) < ($1.element.tier.rank, $1.offset) }.map(\.element) }
    func goal(_ id: UUID?) -> Goal? { data.goals.first { $0.id == id } }
    func task(_ id: UUID?) -> TaskItem? { data.tasks.first { $0.id == id } }
    var seasonEnd: Date { data.seasonStart.adding(days: data.seasonWeeks * 7) }
    var seasonDay: Int { min(data.seasonWeeks * 7, max(1, (Calendar.current.dateComponents([.day], from: data.seasonStart, to: Date()).day ?? 0) + 1)) }
    func blocks(on day: Date) -> [Block] { data.blocks.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start } }
    /// Hours toward a goal: focus sessions plus check-ins that count to it.
    func focused(goal: UUID?, since: Date) -> Double {
        data.sessions.filter { $0.goalID == goal && $0.start >= since }.reduce(0) { $0 + $1.seconds }
            + (data.checkIns ?? []).filter { goal != nil && $0.goalID == goal && $0.start >= since }.reduce(0) { $0 + $1.seconds }
    }
    func plannedHours(goal: UUID, weekOf d: Date = Date()) -> Double {
        let s = d.startOfWeek, e = s.adding(days: 7)
        return data.blocks.filter { $0.goalID == goal && $0.start >= s && $0.start < e }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / 3600
    }
    /// Plan strength: is this goal clear, has a next step, and does it have time on the calendar?
    func planStrength(_ g: Goal) -> Int {
        let open = data.tasks.contains { $0.goalID == g.id && !$0.done }
        return Self.planStrength(hasWhy: !g.why.isEmpty, hasMetric: !g.metric.isEmpty, hasNext: open || !g.notes.isEmpty, planned: plannedHours(goal: g.id), target: g.weeklyHours)
    }
    nonisolated static func planStrength(hasWhy: Bool, hasMetric: Bool, hasNext: Bool, planned: Double, target: Double) -> Int {
        let time = target > 0 ? min(1, planned / target) : 1
        return (hasWhy ? 15 : 0) + (hasMetric ? 15 : 0) + (hasNext ? 20 : 0) + Int((time * 50).rounded())
    }

    // MARK: Task mutations (each one queues a Todoist command)
    func addTask(_ title: String, goal: UUID? = nil, area: UUID? = nil, sub: String? = nil, due: Date? = nil, every: String? = nil, priority: Int? = nil) {
        var t = TaskItem(title: title, goalID: goal, due: due, priority: priority ?? 1, areaID: area, sub: sub); t.every = every; data.link(&t)
        if data.todoistToken {
            let temp = UUID().uuidString
            t.todoistID = temp
            var a: [String: JSONValue] = ["content": .string(title)]
            let l = data.labels(for: t); if !l.isEmpty { a["labels"] = .list(l) }
            if let priority { a["priority"] = .int(priority) }
            if let every { a["due"] = .object(["string": every]) } else if let due { a["due"] = Self.dueArg(due) }
            data.outbox.append(TodoistCommand(type: "item_add", tempID: temp, taskID: t.id, args: a))
        }
        data.tasks.insert(t, at: 0)
        Todoist.shared.nudge()
    }
    func updateTask(_ t: TaskItem) {
        var t = t; data.link(&t)
        guard let i = data.tasks.firstIndex(where: { $0.id == t.id }) else { return }
        let old = data.tasks[i]; data.tasks[i] = t
        guard let tid = t.todoistID else { return }
        var a: [String: JSONValue] = ["id": .string(tid)]
        if old.title != t.title { a["content"] = .string(t.title) }
        if old.notes != t.notes { a["description"] = .string(t.notes) }
        if old.priority != t.priority { a["priority"] = .int(t.priority) }
        if data.labels(for: old) != data.labels(for: t) { a["labels"] = .list(data.labels(for: t)) }
        if old.due != t.due { a["due"] = t.due.map(Self.dueArg) ?? .null }
        if a.count > 1 { data.outbox.append(TodoistCommand(type: "item_update", args: a)); Todoist.shared.nudge() }
    }
    func toggleDone(_ t: TaskItem) {
        guard let i = data.tasks.firstIndex(where: { $0.id == t.id }) else { return }
        // A repeating task moves to its next date instead of closing; Todoist does the same on item_close.
        if let e = t.every, !t.done { 
            let from = t.due ?? Date(), to = TaskParse.advance(e, from: from); data.tasks[i].due = to
            data.tasks[i].reminders = t.reminders?.map { $0 + to.timeIntervalSince(from) }
        } else { data.tasks[i].done.toggle(); data.tasks[i].doneAt = data.tasks[i].done ? Date() : nil }
        if !t.done, data.prefs.autoMove == true { finishEarly(t) }
        if let tid = t.todoistID {
            data.outbox.append(TodoistCommand(type: t.every != nil || data.tasks[i].done ? "item_close" : "item_uncomplete", args: ["id": .string(tid)]))
            Todoist.shared.nudge()
        }
    }
    /// A due date for Todoist, with its time when it has one.
    nonisolated static func dueArg(_ d: Date) -> JSONValue {
        guard d != d.startOfDay else { return .object(["date": d.dayKey]) }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return .object(["date": f.string(from: d)])
    }
    func deleteTask(_ t: TaskItem) {
        if let o = t.origin { data.dropped = ((data.dropped ?? []) + [o.url]).suffix(1000) }
        data.tasks.removeAll { $0.id == t.id }
        if let tid = t.todoistID { data.outbox.append(TodoistCommand(type: "item_delete", args: ["id": .string(tid)])); Todoist.shared.nudge() }
    }

    // MARK: Blocks
    @discardableResult func addBlock(_ b: Block) -> Block {
        change { var b = b; b.eventID = CalendarService.shared.save(b); data.blocks.append(b) }
        return data.blocks.first { $0.id == b.id } ?? b
    }
    func updateBlock(_ b: Block) {
        guard let i = data.blocks.firstIndex(where: { $0.id == b.id }) else { return }
        change { var b = b; b.eventID = CalendarService.shared.save(b); data.blocks[i] = b }
    }
    func deleteBlock(_ b: Block) { change { CalendarService.shared.remove(b); data.blocks.removeAll { $0.id == b.id } } }
    /// Links a class or project to a goal (or unlinks with nil) and fills in both sides on existing tasks.
    func link(area id: UUID, goal: UUID?) {
        guard let i = data.areas?.firstIndex(where: { $0.id == id }) else { return }
        data.areas![i].goal = goal
        for t in data.tasks { var n = t; data.link(&n); if n != t { updateTask(n) } }
    }
    func editArea(_ id: UUID, _ f: (inout Area) -> Void) {
        guard let i = data.areas?.firstIndex(where: { $0.id == id }) else { return }
        f(&data.areas![i])
    }
    func deleteArea(_ id: UUID) {
        let ts = data.tasks.filter { $0.areaID == id }
        data.areas?.removeAll { $0.id == id }
        for t in ts { var n = t; n.areaID = nil; n.sub = nil; updateTask(n) }
        relabel(ts.map(\.id))
    }
    /// Renames a class or project and its Todoist label on every task, so the next pull keeps them linked.
    func renameArea(_ id: UUID, to name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        editArea(id) { $0.name = n }
        relabel(data.tasks.filter { $0.areaID == id }.map(\.id))
    }
    /// Pushes the current labels of these tasks to Todoist.
    func relabel(_ ids: [UUID]) {
        for t in data.tasks where ids.contains(t.id) {
            guard let tid = t.todoistID else { continue }
            data.outbox.append(TodoistCommand(type: "item_update", args: ["id": .string(tid), "labels": .list(data.labels(for: t))]))
        }
        if !ids.isEmpty { Todoist.shared.nudge() }
    }
    /// The color of a goal or a class/project an event is linked to.
    // MARK: What calendar events count toward
    // Keys in prefs.eventGoals: event id, series (all), series@time (one), series>time (that one and later).
    enum SeriesScope { case this, following, all }
    nonisolated static let noGoal = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!   // "Nothing" for one occurrence
    private func stamp(_ k: String, in s: String) -> (Character, Double)? {
        guard k.count > s.count + 1, k.hasPrefix(s) else { return nil }
        let rest = k.dropFirst(s.count); guard let c = rest.first, c == "@" || c == ">", let t = Double(rest.dropFirst()) else { return nil }
        return (c, t)
    }
    func eventGoal(_ e: CalEvent) -> UUID? {
        let g = data.prefs.eventGoals, v: UUID?
        if let s = e.series {
            let t = e.start.timeIntervalSince1970
            let following = g.compactMap { k, u in stamp(k, in: s).flatMap { $0.0 == ">" && $0.1 <= t ? ($0.1, u) : nil } }.max { $0.0 < $1.0 }?.1
            v = g["\(s)@\(Int(t))"] ?? (e.id != s ? g[e.id] : nil) ?? following ?? g[s]
        } else { v = g[e.id] }
        return v == Self.noGoal ? nil : v
    }
    func setEventGoal(_ e: CalEvent, _ v: UUID?, scope: SeriesScope) {
        guard let s = e.series else { data.prefs.eventGoals[e.id] = v; return }
        let t = e.start.timeIntervalSince1970
        switch scope {
        case .this:
            data.prefs.eventGoals["\(s)@\(Int(t))"] = v ?? Self.noGoal
        case .following:
            for k in data.prefs.eventGoals.keys where (stamp(k, in: s)?.1 ?? -1) >= Double(Int(t)) { data.prefs.eventGoals[k] = nil }
            data.prefs.eventGoals["\(s)>\(Int(t))"] = v ?? Self.noGoal
        case .all:
            for k in data.prefs.eventGoals.keys where stamp(k, in: s) != nil || k.hasPrefix(s + "_") { data.prefs.eventGoals[k] = nil }
            data.prefs.eventGoals[s] = v
        }
    }
    func linkTint(_ id: UUID?) -> Color? {
        guard let id else { return nil }
        return goal(id).map { goalColor($0.color) } ?? data.areas?.first { $0.id == id }?.tint
    }
    /// Goal color first, then the task's class or project color, else gray.
    func tint(goal: UUID?, task: UUID?) -> Color {
        if let g = self.goal(goal) { return goalColor(g.color) }
        let a = data.tasks.first { $0.id == task }?.areaID
        return data.areas?.first { $0.id == a }?.tint ?? .gray
    }
    func block(task t: TaskItem, at start: Date, minutes: Int? = nil) {
        let minutes = minutes ?? t.estimate ?? data.prefs.blockLength
        addBlock(Block(title: t.title, start: start, end: start.addingTimeInterval(Double(minutes) * 60), goalID: t.goalID, taskID: t.id))
    }
    /// Next free slot today (or tomorrow morning) for one-click time blocking.
    func nextFreeSlot(minutes: Int? = nil, from base: Date = Date(), area: UUID? = nil) -> Date {
        let need = Double(minutes ?? data.prefs.blockLength) * 60, cal = Calendar.current
        let t = cal.dateInterval(of: .hour, for: base)?.end ?? base
        return gaps(from: t, area: area).first { $0.end.timeIntervalSince($0.start) >= need }?.start ?? t
    }
}
