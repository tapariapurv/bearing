import SwiftUI
import EventKit
import Security
import Observation

// MARK: - Keychain

enum Keychain {
    private static func q(_ k: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Bearing", kSecAttrAccount as String: k] }
    static func get(_ k: String) -> String {
        var q = q(k); q[kSecReturnData as String] = true
        var r: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
    static func set(_ k: String, _ v: String) {
        SecItemDelete(q(k) as CFDictionary)
        guard !v.isEmpty else { return }
        var a = q(k); a[kSecValueData as String] = Data(v.utf8)
        SecItemAdd(a as CFDictionary, nil)
    }
}

// MARK: - Todoist two-way sync

struct TDItem: Decodable {
    struct Due: Decodable { var date: String; var string: String?; var is_recurring: Bool? }
    var id: String, content: String
    var description: String?
    var project_id: String?
    var priority: Int?
    var checked: Bool?
    var is_deleted: Bool?
    var due: Due?
    var labels: [String]?
}
struct TDProject: Decodable { var id: String, name: String; var is_deleted: Bool? }
struct TDResponse: Decodable {
    var sync_token: String?
    var items: [TDItem]?
    var projects: [TDProject]?
    var temp_id_mapping: [String: String]?
    var sync_status: [String: TDStatus]?
}
enum TDStatus: Decodable {
    case ok, failed(String, Int)
    private struct E: Decodable { var error: String?; var http_code: Int? }
    init(from d: Decoder) throws {
        if let e = try? d.singleValueContainer().decode(E.self) { self = .failed(e.error ?? "Todoist rejected a change", e.http_code ?? 400) } else { self = .ok }
    }
}
func parseTodoistDate(_ s: String) -> Date? {
    if let d = ISO8601DateFormatter().date(from: s) { return d }
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
    for p in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] { f.dateFormat = p; if let d = f.date(from: s) { return d } }
    return nil
}
/// Applies a sync response to local state. Pure so it can be self-tested.
func applyTodoist(_ r: TDResponse, to d: inout AppData) -> String? {
    var failure: String?
    for (temp, real) in r.temp_id_mapping ?? [:] {
        if let i = d.tasks.firstIndex(where: { $0.todoistID == temp }) { d.tasks[i].todoistID = real }
    }
    let status = r.sync_status ?? [:]
    d.outbox.removeAll { c in
        switch status[c.uuid] {
        case .ok: return true
        case .failed(let m, let code): if code == 429 || code >= 500 { return false }; failure = m; return true // retries only when transient
        case nil: return false
        }
    }
    for p in r.projects ?? [] { d.projects[p.id] = p.is_deleted == true ? nil : p.name }
    let pending = Set(d.outbox.compactMap { c -> String? in if case .string(let s)? = c.args["id"] { return s }; return nil })
    for it in r.items ?? [] where !pending.contains(it.id) {
        let i = d.tasks.firstIndex { $0.todoistID == it.id }
        if it.is_deleted == true {
            if let i { let id = d.tasks[i].id; d.tasks.remove(at: i); for b in d.blocks.indices where d.blocks[b].taskID == id { d.blocks[b].taskID = nil } }
            continue
        }
        var t = i.map { d.tasks[$0] } ?? TaskItem()
        t.todoistID = it.id; t.title = it.content; t.notes = it.description ?? ""
        t.project = it.project_id.flatMap { d.projects[$0] } ?? ""
        t.priority = it.priority ?? 1; t.done = it.checked ?? false
        t.due = it.due.flatMap { parseTodoistDate($0.date) }
        t.every = it.due?.is_recurring == true ? it.due?.string : nil
        if let l = it.labels { d.applyLabels(l, to: &t) }
        if let i { d.tasks[i] = t } else { d.tasks.insert(t, at: 0) }
        // Titles follow the task onto its time blocks
        for b in d.blocks.indices where d.blocks[b].taskID == t.id { d.blocks[b].title = t.title }
    }
    if let s = r.sync_token { d.syncToken = s }
    return failure
}

@Observable @MainActor final class Todoist {
    static let shared = Todoist()
    var status = "Not connected"
    var lastSync: Date?
    var syncing = false
    @ObservationIgnored private var nudged = false
    @ObservationIgnored private var loop: Task<Void, Never>?

    func start() {
        guard loop == nil else { return }
        loop = Task {
            while !Task.isCancelled {
                await sync()
                // ponytail: 8s polling stays under Todoist's 1000 partial syncs per 15 min; webhooks would need a server
                for _ in 0..<80 where !nudged { try? await Task.sleep(for: .milliseconds(100)) }
                nudged = false
            }
        }
    }
    func nudge() { nudged = true }
    func connect(_ token: String) async {
        Keychain.set("todoist", token.trimmingCharacters(in: .whitespacesAndNewlines))
        Store.shared.data.todoistToken = !token.isEmpty
        Store.shared.data.syncToken = "*"
        await sync()
        // Tasks made before connecting go up to Todoist as well
        for t in Store.shared.data.tasks where t.todoistID == nil {
            let temp = UUID().uuidString
            if let i = Store.shared.data.tasks.firstIndex(where: { $0.id == t.id }) { Store.shared.data.tasks[i].todoistID = temp }
            Store.shared.data.outbox.append(TodoistCommand(type: "item_add", tempID: temp, taskID: t.id, args: ["content": .string(t.title)]))
        }
        nudge()
    }
    func disconnect() {
        Keychain.set("todoist", ""); let s = Store.shared
        s.data.todoistToken = false; s.data.syncToken = "*"; s.data.outbox = []; status = "Not connected"
    }
    func sync() async {
        let s = Store.shared
        guard s.data.todoistToken, !syncing else { return }
        let token = Keychain.get("todoist"); guard !token.isEmpty else { status = "Token missing"; return }
        syncing = true; defer { syncing = false }
        var req = URLRequest(url: URL(string: "https://api.todoist.com/api/v1/sync")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let sent = s.data.outbox
        var parts = ["sync_token=" + Self.enc(s.data.syncToken), "resource_types=" + Self.enc("[\"projects\",\"items\"]")]
        if !sent.isEmpty { parts.append("commands=" + Self.enc(Self.commandsJSON(sent))) }
        req.httpBody = parts.joined(separator: "&").data(using: .utf8)
        do {
            let (d, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 || code == 403 { status = "Todoist rejected this token"; return }
            if code == 429 { status = "Todoist rate limit, retrying shortly"; return }
            guard code == 200 else { status = "Todoist error \(code)"; return }
            let r = try JSONDecoder().decode(TDResponse.self, from: d)
            let failure = applyTodoist(r, to: &s.data)
            lastSync = Date(); status = failure ?? "Synced"
        } catch { status = "Offline. Changes will sync when you reconnect" }
    }
    nonisolated static func enc(_ s: String) -> String {
        var c = CharacterSet.alphanumerics; c.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: c) ?? s
    }
    nonisolated static func commandsJSON(_ cmds: [TodoistCommand]) -> String {
        struct W: Encodable { var type: String, uuid: String, temp_id: String?, args: [String: JSONValue] }
        let d = try? JSONEncoder().encode(cmds.map { W(type: $0.type, uuid: $0.uuid, temp_id: $0.tempID, args: $0.args) })
        return String(decoding: d ?? Data(), as: UTF8.self)
    }
}

// MARK: - Calendar (every account already added to macOS)

struct CalEvent: Identifiable, Hashable {
    var id: String, title: String, start: Date, end: Date, allDay: Bool, color: Color, notes: String? = nil, info: EventInfo? = nil
    var series: String? = nil   // shared by every occurrence of a repeating event
    var free = false            // marked "free": doesn't block planning
}
/// What an event's detail popover shows beyond its time.
struct EventInfo: Hashable {
    struct File: Hashable { var title: String, url: String }
    var location: String?, join: String?, link: String?, files: [File] = [], people: Int?
    /// A video link from the join field, else the first meeting link in the location or notes.
    static func meeting(in text: String?) -> String? {
        guard let t = text, let r = t.range(of: #"https://[^\s"<>]*(zoom\.us|meet\.google|teams\.microsoft|webex|whereby)[^\s"<>]*"#, options: .regularExpression) else { return nil }
        return String(t[r])
    }
}

@Observable @MainActor final class CalendarService {
    static let shared = CalendarService()
    let ek = EKEventStore()
    var granted = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    var revision = 0 { didSet { ekCache = [:] } }
    /// EventKit queries are slow and the grid asks once per column per redraw; reuse until the store changes.
    @ObservationIgnored private var ekCache: [ClosedRange<Date>: [CalEvent]] = [:]

    func request() async {
        granted = (try? await ek.requestFullAccessToEvents()) ?? false
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: ek, queue: .main) { _ in
            MainActor.assumeIsolated { CalendarService.shared.reconcile() }
        }
        reconcile()
    }
    var calendars: [EKCalendar] { granted ? ek.calendars(for: .event).filter(\.allowsContentModifications) : [] }
    private var target: EKCalendar? {
        Store.shared.data.prefs.calendarID.flatMap { ek.calendar(withIdentifier: $0) } ?? ek.defaultCalendarForNewEvents
    }
    func events(from: Date, to: Date) -> [CalEvent] {
        let blocks = Store.shared.data.blocks.filter { $0.eventID != nil }
        let linked = Set(blocks.compactMap(\.eventID))
        // A Google account can also be added to Apple Calendar, so one event may arrive twice.
        var seen = Set(blocks.map { "\($0.title)|\($0.start.timeIntervalSince1970)" })
        var out: [CalEvent] = []
        func add(_ e: CalEvent) { if !linked.contains(e.id), seen.insert("\(e.title)|\(e.start.timeIntervalSince1970)").inserted { out.append(e) } }
        if granted {
            let k = from...max(from, to)
            let local = ekCache[k] ?? ek.events(matching: ek.predicateForEvents(withStart: from, end: to, calendars: nil)).map {
                CalEvent(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "Busy", start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay, color: Color(cgColor: $0.calendar.cgColor), notes: $0.notes,
                         info: EventInfo(location: $0.location, join: EventInfo.meeting(in: ($0.location ?? "") + " " + ($0.notes ?? "")) ?? $0.url?.absoluteString, link: nil, people: $0.attendees?.count),
                         series: $0.hasRecurrenceRules ? $0.eventIdentifier : nil, free: $0.availability == .free)
            }
            ekCache[k] = local; local.forEach(add)
        }
        let g = GoogleCalendar.shared
        let colors = Dictionary(g.calendars.map { ($0.id, $0.color) }, uniquingKeysWith: { a, _ in a })
        for e in g.events where e.start < to && e.end > from {
            add(CalEvent(id: e.key, title: e.title, start: e.start, end: e.end, allDay: e.allDay, color: colors[e.cal] ?? .brand, notes: e.notes, info: e.info, series: e.series.map { "g:\(e.cal):\($0)" }, free: e.free))
        }
        return out
    }
    func save(_ b: Block) -> String? {
        let g = GoogleCalendar.shared
        if b.eventID?.hasPrefix("g:") == true || (b.eventID == nil && g.isTarget) { g.push(b); return b.eventID }
        guard !Store.isTesting, granted, let cal = target else { return b.eventID }   // tests never touch real calendars
        let e = b.eventID.flatMap { ek.event(withIdentifier: $0) } ?? {
            let n = EKEvent(eventStore: ek); n.calendar = cal; return n
        }()
        e.title = b.title; e.startDate = b.start; e.endDate = b.end
        try? ek.save(e, span: .thisEvent)
        return e.eventIdentifier
    }
    func remove(_ b: Block) {
        if let id = b.eventID, id.hasPrefix("g:") { GoogleCalendar.shared.remove(id); return }
        if let id = b.eventID, let e = ek.event(withIdentifier: id) { try? ek.remove(e, span: .thisEvent) }
    }
    /// Changes made in Calendar.app flow back into blocks.
    func reconcile() {
        guard granted else { return }
        let s = Store.shared
        for b in s.data.blocks {
            guard let id = b.eventID, !id.hasPrefix("g:"), let i = s.data.blocks.firstIndex(of: b) else { continue }
            if let e = ek.event(withIdentifier: id) {
                if e.startDate != b.start || e.endDate != b.end || e.title != b.title {
                    s.data.blocks[i].start = e.startDate; s.data.blocks[i].end = e.endDate; s.data.blocks[i].title = e.title ?? b.title
                }
            } else { s.data.blocks.remove(at: i) }
        }
        revision += 1
    }
}

// MARK: - AI (any major provider, or a local server)

enum AIProvider: String, Codable, CaseIterable, Identifiable {
    case bearing, ollama, lmstudio, custom, anthropic, openai, google, xai, meta, mistral, deepseek, groq, openrouter
    var id: String { rawValue }
    var name: String { switch self {
        case .bearing: "Bearing AI (Claude, no key needed)"; case .ollama: "Ollama (free, on this Mac)"; case .lmstudio: "LM Studio (free, on this Mac)"; case .custom: "Custom server"
        case .anthropic: "Anthropic (Claude)"; case .openai: "OpenAI (ChatGPT)"; case .google: "Google (Gemini)"; case .xai: "xAI (Grok)"
        case .meta: "Meta (Llama)"; case .mistral: "Mistral"; case .deepseek: "DeepSeek"; case .groq: "Groq"; case .openrouter: "OpenRouter" } }
    @MainActor var baseURL: String { switch self {
        case .bearing: Web.url + "/api/ai"; case .ollama: "http://localhost:11434/v1"; case .lmstudio: "http://localhost:1234/v1"; case .custom: Store.shared.data.prefs.customURL
        case .anthropic: "https://api.anthropic.com/v1"; case .openai: "https://api.openai.com/v1"
        case .google: "https://generativelanguage.googleapis.com/v1beta/openai"; case .xai: "https://api.x.ai/v1"; case .meta: "https://api.llama.com/v1"
        case .mistral: "https://api.mistral.ai/v1"; case .deepseek: "https://api.deepseek.com/v1"; case .groq: "https://api.groq.com/openai/v1"; case .openrouter: "https://openrouter.ai/api/v1" } }
    var isLocal: Bool { self == .ollama || self == .lmstudio || self == .custom }
}
/// The hosted web app and its sign-in token, shared by the Mac and iPhone apps.
@MainActor enum Web {
    static let url = "https://bearing-planner.vercel.app"
    static func bearer(_ key: String?) -> String? {
        guard let k = key, let e = Store.shared.data.prefs.profile?.email else { return nil }
        let b = Data(e.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return "bk_\(b)_\(k)"
    }
    nonisolated static func newKey() -> String { (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased() }
}
struct AIError: LocalizedError {
    var errorDescription: String?
    init(errorDescription: String?) { self.errorDescription = errorDescription.map(L) }
}

@MainActor enum AI {
    static var provider: AIProvider { Store.shared.data.prefs.provider }
    static var model: String { Store.shared.data.prefs.models[provider.rawValue] ?? (provider == .ollama ? "llama3.2" : provider == .bearing ? "anthropic/claude-sonnet-5.5" : "") }

    private static func request(_ path: String, _ p: AIProvider) -> URLRequest? {
        guard let u = URL(string: p.baseURL + (p == .bearing ? "" : path)) else { return nil }
        var r = URLRequest(url: u); r.timeoutInterval = 300
        let key = p == .bearing ? Web.bearer(Store.shared.data.prefs.webKey) ?? "" : Keychain.get("ai." + p.rawValue)
        if p == .anthropic { r.setValue(key, forHTTPHeaderField: "x-api-key"); r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version") }
        else if !key.isEmpty { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return r
    }
    static func listModels(_ p: AIProvider) async -> [String] {
        guard let r = request("/models", p), let (d, _) = try? await URLSession.shared.data(for: r),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let a = o["data"] as? [[String: Any]] else { return [] }
        return a.compactMap { $0["id"] as? String }.sorted()
    }
    /// Streams a reply. onToken runs on the main actor for every chunk.
    static func stream(system: String, messages: [ChatMsg], onToken: (String) -> Void) async throws {
        let p = provider, anth = p == .anthropic
        guard !model.isEmpty else { throw AIError(errorDescription: "Choose a model in Settings → AI first.") }
        if p == .bearing {
            guard Store.shared.data.prefs.profile?.email != nil else { throw AIError(errorDescription: "Sign in with Google in Settings → Accounts to use Bearing AI.") }
            if Store.shared.data.prefs.webKey == nil { Store.shared.data.prefs.webKey = Web.newKey(); await Sync.push() }
        } else if !p.isLocal && Keychain.get("ai." + p.rawValue).isEmpty { throw AIError(errorDescription: String(localized: "Add your \(p.name) API key in Settings → AI, or switch to free local Ollama.")) }
        guard var r = request(anth ? "/messages" : "/chat/completions", p) else { throw AIError(errorDescription: "That server address isn't valid.") }
        r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var msgs: [[String: String]] = messages.map { ["role": $0.role, "content": $0.text] }
        // Anthropic and Gemini require the first message to come from the user; the coach can open a chat.
        if messages.first?.role == "assistant" { msgs.insert(["role": "user", "content": "Let's begin."], at: 0) }
        var body: [String: Any] = ["model": model, "stream": true]
        if anth { body["system"] = system; body["max_tokens"] = 4096 } else { msgs.insert(["role": "system", "content": system], at: 0) }
        body["messages"] = msgs
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let bytes: URLSession.AsyncBytes, resp: URLResponse
        do { (bytes, resp) = try await URLSession.shared.bytes(for: r) }
        catch {
            throw AIError(errorDescription: p.isLocal ? "Couldn't reach \(p.name). Check that it's running, then try again." : error.localizedDescription)
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            var t = ""; for try await l in bytes.lines { t += l; if t.count > 500 { break } }
            throw AIError(errorDescription: "\(p.name) returned \(code). \(t.prefix(300))")
        }
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if json == "[DONE]" { break }
            if let t = parseStreamToken(json) { onToken(t) }
        }
    }
    static func complete(system: String, prompt: String) async throws -> String {
        var s = ""
        try await stream(system: system, messages: [ChatMsg(role: "user", text: prompt)]) { s += $0 }
        return s
    }
}
/// Reads one SSE chunk from either wire format (OpenAI-compatible or Anthropic).
func parseStreamToken(_ json: String) -> String? {
    guard let o = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return nil }
    if let c = (o["choices"] as? [[String: Any]])?.first, let d = c["delta"] as? [String: Any] { return d["content"] as? String }
    if o["type"] as? String == "content_block_delta", let d = o["delta"] as? [String: Any] { return d["text"] as? String }
    return nil
}
/// Pulls the JSON object out of a model reply that may include prose or code fences.
func extractJSON<T: Decodable>(_ type: T.Type, from s: String) -> T? {
    guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b else { return nil }
    return try? JSONDecoder().decode(T.self, from: Data(s[a...b].utf8))
}

// MARK: - Coach

/// By id, or by the first 8 characters of one, which is all the coach sees.
func byId<T: Identifiable>(_ l: [T], _ id: String?) -> T? where T.ID == UUID {
    guard let k = id?.uppercased(), k.count >= 8 else { return nil }
    let m = l.filter { $0.id.uuidString.hasPrefix(k) }; return m.count == 1 ? m[0] : nil
}

struct PlanDraft: Decodable { var summary: String?; var changes: [PlanChange] }
struct PlanChange: Decodable, Identifiable {
    var id = UUID()
    var action: String         // add | move | remove
    var title: String
    var goal: String?
    var blockId: String?
    var day: String?           // yyyy-MM-dd
    var start: String?         // HH:mm
    var minutes: Int?
    var reason: String?
    var keep = true
    enum CodingKeys: String, CodingKey { case action, title, goal, blockId, day, start, minutes, reason }
}
struct GoalReview: Decodable { struct R: Decodable { var goal: String; var status: String; var assessment: String; var fix: String }; var reviews: [R] }
struct Extracted: Decodable {
    struct G: Decodable { var title: String; var why: String?; var metric: String?; var weeklyHours: Double? }
    struct T: Decodable { var title: String; var goal: String?; var due: String?; var area: String? }
    var compass: String?; var goals: [G]?; var tasks: [T]?
}

/// What the AI may do from chat. Sent back only when asked, so plain answers cost nothing extra.
struct AIActions: Decodable {
    struct Note: Decodable { var title: String; var body: String }
    var changes: [PlanChange]?; var tasks: [Extracted.T]?; var notes: [Note]?
    var raw: String?   // the JSON, for "tools" calls whose args are free-form
    enum CodingKeys: CodingKey { case changes, tasks, notes }
    var tools: [(name: String, args: [String: Any])] {
        guard let r = raw, let a = r.firstIndex(of: "{"), let b = r.lastIndex(of: "}"), a < b,
              let o = try? JSONSerialization.jsonObject(with: Data(r[a...b].utf8)) as? [String: Any] else { return [] }
        return (o["tools"] as? [[String: Any]] ?? []).compactMap { t in (t["name"] as? String).map { ($0, t["args"] as? [String: Any] ?? [:]) } }
    }
    @MainActor var lines: [String] {
        let d = Store.shared.data
        return (changes ?? []).map { "\($0.action.capitalized) \($0.title)\($0.day.map { " · \($0)" } ?? "")\($0.start.map { " \($0)" } ?? "")" }
            + (tasks ?? []).map { "New task: \($0.title)\($0.due.map { " · \($0)" } ?? "")" } + (notes ?? []).map { "New note: \($0.title)" }
            + tools.map { t in "\(t.name.replacingOccurrences(of: "_", with: " ").capitalized): " + t.args.sorted { $0.key < $1.key }.map { $0.key == "id" ? byId(d.tasks, "\($0.value)")?.title ?? byId(d.blocks, "\($0.value)")?.title ?? "\($0.value)" : "\($0.key) \($0.value)" }.joined(separator: ", ") }
    }
}

@MainActor enum Coach {
    static var toolGuide: String {
        Agents.shared.coachGuide
    }
    static var actionGuide: String { """
    You can act on the person's schedule. Only when they ask you to change, plan, reschedule, add or create something, end your reply with one block:
    <actions>{"changes":[{"action":"add|move|remove","title":"...","goal":"exact goal title or null","blockId":"id for move/remove","day":"yyyy-MM-dd","start":"HH:mm","minutes":60}],"tasks":[{"title":"...","goal":"...","area":"class or project name or null","due":"yyyy-MM-dd or null"}],"notes":[{"title":"...","body":"markdown"}]}</actions>
    "tasks" are to-do items; "changes" are calendar blocks; "notes" are documents. Use only what was asked for.
    For anything else (edit, complete or delete tasks; rename, recolor, re-icon, link, finish or archive classes and projects; edit goals; journal), add "tools":[{"name":"tool","args":{...}}] using these tools. Ids are in brackets above.
    \(toolGuide)
    Use null, not "null". Omit empty keys. Start times on the hour. Never overlap events. Keep the prose before it to one or two sentences; they will review and apply it.
    \(Agents.shared.lookGuide)
    """ }
    static let memoryGuide = """
    Memory: when you learn something lasting about me (a preference, constraint, routine, recurring struggle, deadline, what works for me),     add it on its own line as <remember>one short fact</remember>. Skip anything already in Memory. Most replies need none.
    """
    /// Saves <remember> facts from a finished reply. Newest last, at most 80.
    static func learn(from text: String) {
        var m = Store.shared.data.memory ?? []
        for part in text.components(separatedBy: "<remember>").dropFirst() {
            let f = (part.components(separatedBy: "</remember>").first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !f.isEmpty, f.count < 300, !m.contains(where: { $0.caseInsensitiveCompare(f) == .orderedSame }) { m.append(f) }
        }
        Store.shared.data.memory = Array(m.suffix(80))
    }
    /// Splits a reply into what to show and the actions it carries.
    static func split(_ text: String) -> (String, AIActions?) {
        let text = text.replacingOccurrences(of: "<(remember|look)>[^<]*(</\\1>)?", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let a = text.range(of: "<actions>") else {
            // Small local models often skip the tags and send bare JSON.
            guard !text.contains("<visual>"), let i = text.firstIndex(of: "{"), var x = extractJSON(AIActions.self, from: String(text[i...])) else { return (text, nil) }
            x.raw = String(text[i...]); guard !x.lines.isEmpty else { return (text, nil) }
            return (text[..<i].replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "").trimmingCharacters(in: .whitespacesAndNewlines), x)
        }
        let rest = text[a.upperBound...], b = rest.range(of: "</actions>")
        let json = String(b.map { rest[..<$0.lowerBound] } ?? rest)
        var x = b == nil ? nil : extractJSON(AIActions.self, from: json); x?.raw = json
        return (String(text[..<a.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines), x)
    }
    /// Makes the changes and marks the message, with what couldn't be done, so the coach knows too.
    static func perform(_ x: AIActions, in id: UUID) {
        let s = Store.shared
        var bad = (x.changes ?? []).filter { $0.action != "add" && byId(s.data.blocks, $0.blockId) == nil }.map { "\($0.title): that block is gone" }
        apply(x.changes ?? [])
        for t in x.tasks ?? [] {
            s.addTask(t.title, goal: s.goals.first { $0.title == t.goal }?.id, area: s.data.areas?.first { $0.name.caseInsensitiveCompare(t.area ?? "") == .orderedSame }?.id, due: t.due.flatMap { parseTodoistDate($0) })
        }
        for n in x.notes ?? [] { s.data.captures.insert(Capture(title: n.title, source: "AI", text: n.body), at: 0) }
        for t in x.tools { do { _ = try Agents.shared.coachTry(t.name, t.args) } catch { bad.append("\(t.name.replacingOccurrences(of: "_", with: " ")): \(error)") } }
        if let i = s.data.chat.firstIndex(where: { $0.id == id }) { s.data.chat[i].applied = true; s.data.chat[i].failed = bad.isEmpty ? nil : bad.joined(separator: "; ") }
    }
    /// Reads mail, calendar notes and meeting notes new since the last scan and adds the person's action items as tasks.
    /// One compact call with no coach context, to keep tokens low. Returns how many tasks were added.
    /// A manual run looks back a week so nothing slips through; the automatic one only reads what's new.
    static func findTasks(manual: Bool = false) async throws -> [String] {
        let s = Store.shared, now = Date(), last = s.data.prefs.lastScan ?? now.adding(days: -2)
        let since = manual ? min(last, now.adding(days: -7)) : last
        var src = ""
        if GoogleCalendar.shared.connected {
            do { let m = try await GoogleCalendar.shared.mail(since: since); if !m.isEmpty { src += "EMAIL:\n\(m)" } }
            catch let e as GoogleError where e.code == 403 { throw AIError(errorDescription: "Sign in to Google again in Settings so Bearing can read email.") }
        }
        await MeetingLink.refresh()
        for l in MeetingLink.all where !l.recent.isEmpty { src += "MEETINGS (\(l.name)):\n\(l.recent)\n" }
        for e in CalendarService.shared.events(from: since, to: now.adding(days: 2)) {
            if let n = e.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { src += "EVENT \(e.start.dayKey) \(e.title): \(n.replacingOccurrences(of: "\n", with: " ").prefix(400))\n" }
        }
        if src.isEmpty, manual, !GoogleCalendar.shared.connected, MeetingLink.all.isEmpty {
            throw AIError(errorDescription: "Nothing to read yet. Connect Google or a meeting-notes app in Settings › Accounts.")
        }
        guard !src.isEmpty else { s.data.prefs.lastScan = now; return [] }
        let areas = (s.data.areas ?? []).filter(\.active)
        let p = """
        List action items the person must do themselves. Skip FYIs, newsletters, receipts, things others own, and anything in EXISTING. \
        Reply with JSON only: {"tasks":[{"title":"verb first, under 10 words","goal":"exact goal title or null","area":"exact class or project name or null","due":"yyyy-MM-dd or null"}]}. \
        Turn relative deadlines ("by Friday", "next week") into dates. At most 10; none is fine.
        GOALS: \(s.goals.map(\.title).joined(separator: "; "))
        CLASSES AND PROJECTS: \(areas.map(\.name).joined(separator: "; "))
        EXISTING: \(s.data.tasks.suffix(80).map(\.title).joined(separator: "; "))
        \(src.prefix(12000))
        """
        let r = try await AI.complete(system: "You extract to-dos. Today is \(now.dayKey).", prompt: p)
        guard let x = extractJSON(Extracted.self, from: r) else { throw AIError(errorDescription: "The model didn't return usable tasks. Try again.") }
        s.data.prefs.lastScan = now
        let new = fresh(x.tasks ?? [], existing: s.data.tasks.map(\.title))
        for t in new {
            let a = areas.first { $0.name.caseInsensitiveCompare(t.area ?? "") == .orderedSame }
            s.addTask(t.title, goal: s.goals.first { $0.title == t.goal }?.id ?? a?.goal, area: a?.id, due: t.due.flatMap { parseTodoistDate($0 + "T09:00:00") })
        }
        return new.map(\.title)
    }
    /// Drops tasks whose title (ignoring case and spaces) already exists or repeats.
    nonisolated static func fresh(_ ts: [Extracted.T], existing: [String]) -> [Extracted.T] {
        var seen = Set(existing.map { $0.lowercased().filter(\.isLetter) })
        return ts.filter { !$0.title.isEmpty && seen.insert($0.title.lowercased().filter(\.isLetter)).inserted }
    }
    /// Who the coach is, how it draws visuals and what a morning brief holds: shared with the web app.
    private static let shared: [String] = Script.now("coachText") ?? ["You are the Bearing coach: warm, honest and specific.", "", "Write my morning brief for today, under 110 words."]
    static var persona: String { shared[0] }
    static var visuals: String { shared[1] }
    /// What the person has done and the patterns in it.
    static var history: String {
        guard let d = try? Store.encoder.encode(Store.shared.data) else { return "" }
        return Script.now("coachHistory", String(decoding: d, as: UTF8.self), -TimeZone.current.secondsFromGMT() / 60) ?? ""
    }
    /// Sends a message, or continues the chat, and streams the reply into it.
    static func ask(_ text: String) async throws -> ChatMsg {
        let store = Store.shared
        store.data.chat.append(ChatMsg(role: "user", text: text))
        var history = Array(store.data.chat.suffix(20))   // recent turns only; the context carries the rest
        let reply = ChatMsg(role: "assistant", text: "")
        store.data.chat.append(reply)
        await MeetingLink.refresh()
        do {
            let sys = system + "\n\n" + visuals + "\n\n" + actionGuide + "\n" + memoryGuide
            for n in 1...3 {   // up to two rounds of lookups before the answer
                var text = ""
                try await AI.stream(system: sys, messages: history) { tok in
                    text += tok
                    if let i = store.data.chat.firstIndex(where: { $0.id == reply.id }) { store.data.chat[i].text = text }
                }
                guard n < 3, let got = Agents.shared.look(text) else { break }
                history += [ChatMsg(role: "assistant", text: text), ChatMsg(role: "user", text: got + (n == 2 ? "\nAnswer now, with no more lookups." : ""))]
            }
        } catch { store.data.chat.removeAll { $0.id == reply.id && $0.text.isEmpty }; throw error }
        let done = store.data.chat.first { $0.id == reply.id } ?? reply
        learn(from: done.text); return done
    }
    /// Today's morning brief, written once and kept.
    static func brief() async throws -> String {
        let key = Date().dayKey
        if let b = Store.shared.data.brief, b.id == key { return b.text }
        await MeetingLink.refresh()
        let l = Lang.all.first { $0.1 == Lang.shown }.map { $0.1 == "en" ? "" : "\nWrite it in \($0.0)." } ?? ""
        let text = try await AI.complete(system: system + "\n\n" + visuals, prompt: shared[2] + l)
        guard !text.isEmpty else { throw AIError(errorDescription: "The coach sent an empty reply. Try again.") }
        Store.shared.data.brief = MorningBrief(id: key, text: text)
        return text
    }
    static var context: String {
        let s = Store.shared, d = s.data, now = Date()
        var o = "Today is \(now.formatted(date: .complete, time: .shortened)).\nCompass (what matters most): \(d.compass.isEmpty ? "not set" : d.compass)\n"
        o += "Season \"\(d.seasonName)\": day \(s.seasonDay) of \(d.seasonWeeks * 7).\nGoals:\n"
        for g in s.goals {
            o += "- [\(g.tier.rawValue)] \(g.title) | why: \(g.why) | done when: \(g.metric) | target \(g.weeklyHours)h/week | planned this week \(String(format: "%.1f", s.plannedHours(goal: g.id)))h | focused this week \(hm(s.focused(goal: g.id, since: now.startOfWeek))) | plan strength \(s.planStrength(g)) | notes: \(g.notes.prefix(200))\n"
        }
        if let qa = d.seasonQA, !qa.isEmpty { o += "Season setup answers:\n"; for x in qa { o += "- \(x.q) \(x.a)\n" } }
        if let a = d.aboutSummary, !a.isEmpty { o += "What you know about me: \(a)\n" }
        if let m = d.memory, !m.isEmpty { o += "Memory (what you've learned about me):\n"; for f in m { o += "- \(f)\n" } }
        if let qa = d.about, !qa.isEmpty { o += "My recent answers to your questions:\n"; for x in qa { o += "- \(x.q) \(x.a)\n" } }
        o += loopContext + Store.shared.ritualContext
        o += accountContext
        let ar = d.areas ?? []
        if !ar.isEmpty {
            o += "Classes and projects (name | kind | status | goal | sub-projects | open tasks):\n"
            for a in ar {
                let st = a.archived == true ? "archived" : a.done == true ? "done" : a.priority == true ? "priority" : "active"
                o += "- \(a.name) | \(a.isClass ? "class" : "project") | \(st) | \(s.goal(a.goal)?.title ?? "none") | \((a.subs ?? []).joined(separator: ", ")) | \(d.tasks.filter { $0.areaID == a.id && !$0.done }.count)\n"
            }
        }
        o += "Open tasks:\n"
        for t in d.tasks.filter({ !$0.done }).sorted(by: { $0.priority > $1.priority }).prefix(40) {
            o += "- [\(t.id.uuidString.prefix(8))] \(t.title)\(t.priority > 2 ? " (important)" : "")\(s.goal(t.goalID).map { " [goal: \($0.title)]" } ?? "")\(d.labels(for: t).map { " #\($0)" }.joined())\(t.due.map { " due \($0.dayKey)" } ?? "")\(t.estimate.map { " \($0) min" } ?? "")\((t.subtasks ?? []).isEmpty ? "" : " \(t.subtasks!.filter(\.done).count)/\(t.subtasks!.count) steps")\n"
        }
        o += "Blocks this week (id | start | minutes | title):\n"
        let st = now.startOfWeek, en = st.adding(days: 7)
        for b in d.blocks.filter({ $0.start >= st && $0.start < en }).sorted(by: { $0.start < $1.start }) {
            o += "- [\(b.id.uuidString.prefix(8))] | \(b.start.formatted(.iso8601)) | \(Int(b.end.timeIntervalSince(b.start) / 60)) | \(b.title)\(s.goal(b.goalID).map { " [goal: \($0.title)]" } ?? "")\n"
        }
        o += "Today's productivity idea: \(Idea.of(Date()).0). \(Idea.of(Date()).1)\n"
        for l in MeetingLink.all where !l.recent.isEmpty { o += "Recent meetings from \(l.name):\n\(l.recent)\n" }
        o += "Other calendar events:\n"
        for e in CalendarService.shared.events(from: st, to: en).filter({ !$0.allDay }).prefix(40) {
            o += "- \(e.start.formatted(.iso8601)) to \(e.end.clock): \(e.title)\n"
            if let n = e.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { o += "  meeting notes: \(n.replacingOccurrences(of: "\n", with: " ").prefix(400))\n" }
        }
        if d.prefs.coachReadsJournal {
            let j = d.journal.sorted { $0.id > $1.id }.prefix(5).filter { !$0.text.isEmpty }
            if !j.isEmpty { o += "Recent journal:\n"; for e in j { o += "\(e.id): \(e.text.prefix(500))\n" } }
        }
        let c = d.captures.sorted { $0.date > $1.date }.prefix(5)
        if !c.isEmpty { o += "Recent notes and brain dumps:\n"; for e in c { o += "\(e.date.dayKey) \(e.title): \(e.text.prefix(800))\n" } }
        return o + history
    }
    static var system: String {
        let n = Store.shared.data.prefs.coachNotes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return persona + (n.isEmpty ? "" : "\n\nThe person's instructions for you (follow them):\n" + n) + "\n\n" + context
    }
    /// Picks the single best thing to focus on right now.
    static func suggestFocus() async throws -> Extracted.T {
        let p = "It's \(Date().formatted(date: .omitted, time: .shortened)). What one thing should I focus on right now? Weigh deadlines, my current block, and my core goals. Reply with JSON only: {\"title\":\"verb first, under 8 words\",\"goal\":\"exact goal title or null\"}"
        guard let t = extractJSON(Extracted.T.self, from: try await AI.complete(system: system, prompt: p)) else { throw AIError(errorDescription: "No suggestion came back. Try again.") }
        return t
    }
    /// After a reflection, keeps any lasting pattern it shows. One small call, silent on failure.
    static func distill(_ r: Reflection) async {
        let s = Store.shared
        let txt = r.ratings.compactMap { g in s.goal(g.goal).map { "\($0.title): \(g.rating) \(g.note)" } }.joined(separator: "; ") + ((r.missed ?? []).isEmpty ? "" : " | not done: " + r.missed!.joined(separator: ", "))
        let p = "My reflection for \(r.id): \(txt)\nIf this, together with my recent reflections, shows a lasting pattern (what drains me, what works, what keeps slipping), write up to 2 facts as <remember>fact</remember> lines. Otherwise reply with nothing."
        if let out = try? await AI.complete(system: system + "\n\n" + memoryGuide, prompt: p) { learn(from: out) }
    }

    static func draftWeek() async throws -> PlanDraft {
        let p = """
        Draft my week. Reply with JSON only: {"summary":"one sentence","changes":[{"action":"add|move|remove","title":"...","goal":"exact goal title or null","blockId":"block id for move or remove","day":"yyyy-MM-dd","start":"HH:mm","minutes":60,"reason":"short"}]}. \
        Plan from now until the end of this week. Give each goal its weekly target, most important goal first, in the morning where possible. Never overlap existing events or blocks. Use open tasks as block titles where they fit.
        """
        let r = try await AI.complete(system: system, prompt: p)
        guard let d = extractJSON(PlanDraft.self, from: r) else { throw AIError(errorDescription: "The model didn't return a usable plan. Try again, or choose a stronger model.") }
        return d
    }
    static func apply(_ changes: [PlanChange]) {
        let s = Store.shared
        for c in changes where c.keep {
            let old = byId(s.data.blocks, c.blockId)
            if c.action == "remove" { if let old { s.deleteBlock(old) }; continue }
            guard let day = c.day, let st = c.start, let start = parseTodoistDate(day + "T" + st + ":00") else { continue }
            let mins = Double(c.minutes ?? 60) * 60
            if c.action == "move", var b = old { b.start = start; b.end = start.addingTimeInterval(mins); s.updateBlock(b) }
            else if c.action == "add" {
                let task = s.data.tasks.first { !$0.done && $0.title == c.title }
                let goal = s.goals.first { $0.title == c.goal }?.id ?? task?.goalID
                s.addBlock(Block(title: c.title, start: start, end: start.addingTimeInterval(mins), goalID: goal, taskID: task?.id))
            }
        }
    }
    static func reviewGoals() async throws {
        let p = """
        Review each goal against the season timeline and this week's time. Reply with JSON only: {"reviews":[{"goal":"exact title","status":"onTrack|adjust|offTrack","assessment":"one sentence","fix":"one specific change"}]}
        """
        let r = try await AI.complete(system: system, prompt: p)
        guard let d = extractJSON(GoalReview.self, from: r) else { throw AIError(errorDescription: "The model didn't return a usable review. Try again.") }
        let s = Store.shared
        for v in d.reviews { if let i = s.data.goals.firstIndex(where: { $0.title == v.goal }) {
            s.data.goals[i].status = GoalStatus(rawValue: v.status) ?? .adjust
            s.data.goals[i].coachNote = v.assessment + " " + v.fix
        } }
    }
    /// Turns a conversation or brain dump into goals and tasks.
    static func extract(from text: String) async throws -> Extracted {
        let p = """
        From the text below, extract only what the person clearly stated. Reply with JSON only: {"compass":"one sentence or null","goals":[{"title":"","why":"","metric":"","weeklyHours":5}],"tasks":[{"title":"","goal":"goal title or null"}]}. Maximum 3 goals.\n\nTEXT:\n\(text)
        """
        let r = try await AI.complete(system: persona, prompt: p)
        guard let e = extractJSON(Extracted.self, from: r) else { throw AIError(errorDescription: "The model didn't return usable goals. Try again.") }
        return e
    }
    static func adopt(_ e: Extracted) {
        let s = Store.shared
        if let c = e.compass, !c.isEmpty, s.data.compass.isEmpty { s.data.compass = c }
        for g in e.goals ?? [] where !s.data.goals.contains(where: { $0.title == g.title }) {
            s.data.goals.append(Goal(title: g.title, why: g.why ?? "", metric: g.metric ?? "", color: s.data.goals.count, weeklyHours: g.weeklyHours ?? 5))
        }
        for t in e.tasks ?? [] where !s.data.tasks.contains(where: { $0.title == t.title }) {
            s.addTask(t.title, goal: s.data.goals.first { $0.title == t.goal }?.id)
        }
    }
}
