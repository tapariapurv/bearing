import SwiftUI
import EventKit

// Keeps tasks matched with other apps and sends focus time to them. The services themselves are in web/app/trackers.js, shared with the web app.
// Keys stay in this device's Keychain, never in the synced document.

struct Outside: Hashable { var title: String, url: String, due: Date? = nil, notes = "" }
struct Oops: LocalizedError { var errorDescription: String?; init(_ s: String) { errorDescription = s } }

struct Service: Decodable, Identifiable {
    var name: String, key: String?, fields: [[String?]], signIn: String?, twoWay: Bool, logs: Bool
    var id: String { name }
}

@Observable @MainActor final class Apps {
    static let shared = Apps()
    let services: [Service] = Script.now("services") ?? []
    private(set) var keys: [String: [String: String]] = [:]
    var status: [String: String] = [:]
    @ObservationIgnored private var running = false
    @ObservationIgnored private var last = Date.distantPast
    @ObservationIgnored private var tried = ""

    init() {
        guard !Store.isTesting else { return }
        for s in services {
            guard var v = try? JSONDecoder().decode([String: String].self, from: Data(Keychain.get("tracker." + s.name).utf8)), !v.isEmpty else { continue }
            if v["back"] == nil { v["back"] = "off" }   // saved when imports only came in, so changes stay here until switched on
            keys[s.name] = v
        }
    }
    func keep(_ kind: String, _ v: [String: String]?) {
        keys[kind] = v; status[kind] = nil
        if !Store.isTesting { Keychain.set("tracker." + kind, v.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) } ?? "") }
    }

    struct Round: Decodable {
        struct Add: Decodable { var id: UUID, title: String, due: String?, notes: String, url: String, origin: TaskOrigin }
        struct Change: Decodable {
            var id: UUID, title: String?, due: String??, done: Bool?, origin: TaskOrigin?
            enum K: CodingKey { case id, title, due, done, origin }
            init(from d: Decoder) throws {
                let c = try d.container(keyedBy: K.self)
                id = try c.decode(UUID.self, forKey: .id); title = try c.decodeIfPresent(String.self, forKey: .title); done = try c.decodeIfPresent(Bool.self, forKey: .done)
                due = c.contains(.due) ? .some(try c.decodeIfPresent(String.self, forKey: .due)) : .none; origin = try c.decodeIfPresent(TaskOrigin.self, forKey: .origin)
            }
        }
        var add: [Add], change: [Change], v: [String: String], problem: String?
    }
    private func seen(_ t: TaskItem) -> [String: Any] {
        var o: [String: Any] = ["id": t.id.uuidString, "title": t.title, "due": t.due?.dayKey ?? NSNull(), "done": t.done, "links": t.resources ?? []]
        if let g = t.origin { o["origin"] = ["kind": g.kind, "url": g.url, "ref": g.ref, "title": g.title, "due": g.due ?? NSNull(), "done": g.done] as [String: Any] }
        return o
    }
    /// One round with a service. Returns how many tasks came in.
    @discardableResult func round(_ kind: String) async throws -> Int {
        guard var v = keys[kind] else { return 0 }
        if kind == "Google Tasks" { v["key"] = try await GoogleCalendar.shared.bearer() }
        let d = Store.shared.data
        let r: Round = try await Script.run("sync", kind, v, d.tasks.map(seen), d.dropped ?? [])
        guard keys[kind] != nil else { return 0 }   // disconnected meanwhile
        if kind != "Google Tasks", let k = r.v["key"], k != v["key"] { keys[kind]!["key"] = k; keep(kind, keys[kind]) }
        Store.shared.apply(r); status[kind] = r.problem
        if let p = r.problem { throw Oops(p) }
        return r.add.count
    }
    /// Every 15 minutes while open, and within half a minute of changing an imported task here.
    func start() {
        Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in Task { @MainActor in await Apps.shared.tick() } }
    }
    private func tick() async {
        guard !keys.isEmpty, !running else { return }
        let waiting = Store.shared.data.tasks.filter { t in t.origin.map { o in keys[o.kind].map { $0["back"] != "off" } ?? false } == true && Script.now("dirty", seen(t)) == true }
            .map { "\($0.id)\($0.done)\($0.title)\($0.due?.dayKey ?? "")" }.joined()
        guard Date().timeIntervalSince(last) >= 900 || !waiting.isEmpty && waiting != tried else { return }
        running = true; last = Date(); tried = waiting
        for k in keys.keys.sorted() { do { try await round(k) } catch { status[k] = error.localizedDescription } }
        running = false
    }

    struct Target: Decodable { var kind: String, ref: String }
    /// Where this task's focus time would go, when there's at least a minute to send.
    func target(_ t: TaskItem) -> Target? {
        guard !keys.isEmpty, t.origin != nil || t.resources?.isEmpty == false, Store.shared.unlogged(t) >= 60 else { return nil }
        return Script.now("logTarget", seen(t), keys)
    }
    func log(_ t: TaskItem, _ x: Target, seconds: Int) async throws {
        guard var v = keys[x.kind] else { return }
        if x.kind == "Google Tasks" { v["key"] = try await GoogleCalendar.shared.bearer() }
        let _: Bool? = try await Script.run("sendTime", x.kind, v, x.ref, seconds, t.title)
    }
}

extension Store {
    /// Puts one round's result into the plan.
    func apply(_ r: Apps.Round) {
        func day(_ s: String?) -> Date? { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return s.flatMap(f.date(from:)) }
        for c in r.change {
            guard var t = data.tasks.first(where: { $0.id == c.id }) else { continue }
            let was = t
            if let s = c.title { t.title = s }
            if let d = c.due { t.due = day(d) }
            t.origin = c.origin
            if let u = c.origin?.url, t.resources?.contains(u) != true { t.resources = (t.resources ?? []) + [u] }
            if t != was { updateTask(t) }
            if let d = c.done, d != t.done, let now = data.tasks.first(where: { $0.id == c.id }) { toggleDone(now) }
        }
        for a in r.add where !data.tasks.contains(where: { $0.id == a.id }) && data.dropped?.contains(a.url) != true {
            addTask(a.title, due: day(a.due))
            data.tasks[0].id = a.id; data.tasks[0].notes = a.notes; data.tasks[0].resources = [a.url]; data.tasks[0].origin = a.origin
            if let i = data.outbox.indices.last, data.outbox[i].taskID != nil, data.outbox[i].tempID == data.tasks[0].todoistID { data.outbox[i].taskID = a.id }
        }
    }
    /// Adds what isn't here yet; an item is known by its link. Returns how many were new.
    func bringIn(_ items: [Outside]) -> Int {
        var have = Set(data.tasks.flatMap { $0.resources ?? [] }), n = 0
        for i in items where !i.url.isEmpty && have.insert(i.url).inserted {
            var t = TaskItem(title: i.title); t.notes = i.notes; t.due = i.due; t.resources = [i.url]; data.link(&t); data.tasks.append(t); n += 1
        }
        return n
    }
    /// Focus time on a task that hasn't been sent to its tracker yet.
    func unlogged(_ t: TaskItem) -> Int { Int(data.sessions.filter { $0.taskID == t.id }.reduce(0) { $0 + $1.seconds }) - (t.logged ?? 0) }
}

// MARK: - Slack status

@MainActor enum Slack {
    /// Shows "Focusing" with an end time while a session runs, and clears it after. Needs a user token with users.profile:write.
    static func focus(_ f: Focus?) {
        let k = Keychain.get("slack"); guard !Store.isTesting, !k.isEmpty else { return }
        let end = f.map { $0.mode == .stopwatch ? 0 : Int(Date().timeIntervalSince1970 + $0.phaseLeft * ($0.mode == .pomodoro ? Double(Store.shared.data.prefs.cycles) * 1.2 : 1)) } ?? 0
        Task { try? await send(k, ["status_text": f == nil ? "" : "Focusing", "status_emoji": f == nil ? "" : ":dart:", "status_expiration": end]) }
    }
    static func send(_ key: String, _ profile: [String: Any]) async throws {
        var r = URLRequest(url: URL(string: "https://slack.com/api/users.profile.set")!, timeoutInterval: 15); r.httpMethod = "POST"
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization"); r.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["profile": profile])
        let j = try JSONSerialization.jsonObject(with: try await URLSession.shared.data(for: r).0) as? [String: Any]
        if j?["ok"] as? Bool != true { throw Oops(String(localized: "Slack said: \(j?["error"] as? String ?? "no answer")")) }
    }
}

// MARK: - Settings

struct AppsSettings: View {
    @State private var apps = Apps.shared
    @State private var kind = "GitHub"
    @State private var v: [String: String] = [:]
    @State private var busy = false
    @State private var note: String?
    @State private var code: Code?
    @State private var slack = Keychain.get("slack")
    private struct Code: Decodable { var code: String, url: String, device: String, wait: Double }
    private var service: Service? { apps.services.first { $0.name == kind } }
    private let hints: [String: LocalizedStringKey] = [
        "Slack": "React to a message with this emoji and it becomes a task. Finishing the task takes the emoji off. The token needs reactions:read and reactions:write.",
        "Google Tasks": "Uses the Google account connected under Calendar. If you connected it before Google Tasks was added, connect it once more.",
        "Microsoft To Do": "Needs a free app registration, which Microsoft only offers to work, school and Azure accounts: entra.microsoft.com › App registrations › New, any account type, then Authentication › Allow public client flows. Paste its Application ID.",
        "Microsoft Planner": "Needs a free app registration, which Microsoft only offers to work, school and Azure accounts: entra.microsoft.com › App registrations › New, any account type, then Authentication › Allow public client flows. Paste its Application ID."]
    var body: some View {
        if !apps.keys.isEmpty {
            Section("Connected") {
                ForEach(apps.keys.keys.sorted(), id: \.self) { n in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(verbatim: n); Spacer()
                            Button("Sync now") { run(n) { try await apps.round(n) } }.disabled(busy)
                            Button("Disconnect") { apps.keep(n, nil) }
                        }
                        if let s = apps.status[n] { Text(verbatim: s).font(.app(.caption)).foregroundStyle(.secondary) }
                        if apps.services.first(where: { $0.name == n })?.twoWay == true {
                            Toggle("Send changes back", isOn: Binding(get: { apps.keys[n]?["back"] != "off" }, set: { on in if var k = apps.keys[n] { k["back"] = on ? "on" : "off"; apps.keep(n, k) } }))
                        }
                    }
                }
            }
        }
        Section {
            Dropdown("Service", selection: $kind, options: apps.services.map { s in Opt(s.name, s.name) })
            ForEach(service?.fields ?? [], id: \.self) { f in TextField(L(f[1] ?? ""), text: bind(f[0] ?? "")).autocorrectionDisabled() }
            if let s = service, s.signIn == nil { SecureField(L(s.key ?? "Key"), text: bind("key")) }
            if let h = hints[kind] { Text(h).font(.app(.caption)).foregroundStyle(.secondary) }
            if let code { HStack { Text("Type this code: \(code.code)").textSelection(.enabled); if let u = URL(string: code.url) { Link(code.url, destination: u) } } }
            Button(busy ? "Working…" : "Connect") { connect() }.disabled(busy || !ready)
            if let note { Text(verbatim: note).font(.app(.caption)).foregroundStyle(.secondary) }
        } header: { Text("Connect an app") } footer: {
            Text("Open tasks come in by themselves every 15 minutes while Bearing is open. A new title, due date or tick in either app shows up in the other. Keys stay in this device's Keychain.").font(.app(.caption)).foregroundStyle(.secondary)
        }.onChange(of: kind, initial: true) { fill() }
        Section { Button("Import from Apple Reminders") { run("Apple Reminders") { Store.shared.bringIn(try await Self.reminders()) } }.disabled(busy) }
        Section {
            SecureField("Slack user token", text: $slack)
            Button("Save") {
                let k = slack.trimmingCharacters(in: .whitespaces); Keychain.set("slack", k); if k.isEmpty { note = L("Slack is off."); return }
                Task { do { try await Slack.send(k, ["status_text": "", "status_emoji": ""]); note = L("Slack is connected.") } catch { note = error.localizedDescription } }
            }
        } header: { Text("Slack status") } footer: { Text("Shows “Focusing” as your status during a session. Needs a token with users.profile:write from an app in your own workspace. Saving clears your current status once, as a test.").font(.app(.caption)).foregroundStyle(.secondary) }
    }
    private func fill() {
        note = nil; code = nil
        v = apps.keys[kind] ?? Dictionary(uniqueKeysWithValues: (service?.fields ?? []).compactMap { f in f.count > 2 ? f[2].map { (f[0] ?? "", $0) } : nil })
        if kind == "Slack", v["key"] == nil { v["key"] = slack }
    }
    private var ready: Bool { (service?.fields ?? []).allSatisfy { !(v[$0[0] ?? ""] ?? "").isEmpty } && (service?.signIn != nil || !(v["key"] ?? "").isEmpty) }
    private func bind(_ k: String) -> Binding<String> { Binding(get: { v[k] ?? "" }, set: { v[k] = $0.trimmingCharacters(in: .whitespaces) }) }
    private func connect() {
        let k = kind, s = service; var keep = v; keep["back"] = "on"
        run(k) {
            if s?.signIn == "google" { guard GoogleCalendar.shared.connected else { throw Oops(L("Connect Google under Calendar first.")) }; keep["key"] = "google" }
            if s?.signIn == "microsoft" {
                let id = keep["user"] ?? "", c: Code = try await Script.run("microsoftStart", id); code = c
                let end = Date() + 900; var key: String?
                while key == nil {
                    guard Date() < end else { throw Oops(L("That code ran out. Try again.")) }
                    try await Task.sleep(for: .seconds(c.wait)); key = try await Script.run("microsoftDone", id, c.device)
                }
                keep["key"] = key
            }
            apps.keep(k, keep)
            do { return try await apps.round(k) } catch { if s?.signIn == nil, error.localizedDescription.contains("refused") { apps.keep(k, nil) }; throw error }
        }
    }
    private func run(_ name: String, _ go: @escaping () async throws -> Int) {
        busy = true; note = nil
        Task {
            do { let n = try await go(); note = n > 0 ? String(localized: "\(n) tasks from \(name)") : String(localized: "\(name) is up to date") } catch { note = error.localizedDescription }
            busy = false; code = nil
        }
    }
    static func reminders() async throws -> [Outside] {
        let ek = EKEventStore(); guard try await ek.requestFullAccessToReminders() else { throw Oops(L("Allow Bearing under Reminders in the system's privacy settings.")) }
        let p = ek.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { c in
            ek.fetchReminders(matching: p) { rs in
                c.resume(returning: (rs ?? []).map { Outside(title: $0.title ?? "", url: "x-apple-reminderkit://REMCDReminder/\($0.calendarItemIdentifier)", due: $0.dueDateComponents.flatMap(Calendar.current.date(from:)), notes: $0.notes ?? "") })
            }
        }
    }
}
